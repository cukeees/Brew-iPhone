import SwiftUI
import Security

// Discord Rich Presence straight from the iPhone (0.9), through Discord's Social SDK (BrewDiscord.mm).
// You connect your Discord once ("Connect Discord" opens the Discord app to approve). After that, while Brew
// plays, your profile shows "Listening to Brew": the song, the artist, the cover, a time bar and a
// "listen along on cukees.com" button, like Brew for Windows. Pausing clears it. Your PC isn't needed.
// The cover is the same public picture Brew for Windows uses (cukees.com/cv/…), which cukees.com only shows
// while you're actually playing that song and never for songs marked "Hide cover on Discord".
@MainActor final class DiscordLink:ObservableObject {
    static let shared = DiscordLink()
    @Published private(set) var status = "Off"
    @Published private(set) var linked = false
    @Published private(set) var ready = false
    @Published var enabled = UserDefaults.standard.object(forKey:"discordOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled,forKey:"discordOn"); shownKey = "" }
    }
    @Published var showCover = UserDefaults.standard.object(forKey:"discordCover") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showCover,forKey:"discordCover"); shownKey = "" }
    }
    @Published var showButton = UserDefaults.standard.object(forKey:"discordButton") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showButton,forKey:"discordButton"); shownKey = "" }
    }
    let appID = (Bundle.main.object(forInfoDictionaryKey:"BrewDiscordAppID") as? String ?? "").filter(\.isNumber)
    var inBuild:Bool { BrewDiscord.shared.available && (15...22).contains(appID.count) }
    private var shownKey = ""
    private var shownStart = 0.0
    private var showing = false
    private var retryAt = Date.distantPast
    private var pump:Timer?
    private weak var player:Player?

    private init() {
        guard inBuild else { status = "Not in this build"; return }
        let sdk = BrewDiscord.shared
        sdk.onStatus = { [weak self] text, ready in
            Task { @MainActor in
                guard let self else { return }
                self.status = text
                let was = self.ready
                self.ready = ready
                if ready && !was { self.shownKey = ""; self.showing = false; self.show(self.player) }
            }
        }
        sdk.onToken = { [weak self] token in
            Task { @MainActor in
                BrewKeychain.set(token,for:"discordRefresh")
                self?.linked = token != nil
            }
        }
        let token = BrewKeychain.get("discordRefresh")
        linked = token != nil
        status = linked ? "Connecting…" : "Not connected"
        sdk.start(app:appID,refreshToken:token)
        // The SDK answers through callbacks that run when we ask it to (5 times a second, also in the background while music plays).
        pump = Timer.scheduledTimer(withTimeInterval:0.2,repeats:true) { _ in BrewDiscord.shared.tick() }
    }

    func connect() {
        guard inBuild else { return }
        Haptics.tap(0.5)
        BrewDiscord.shared.linkAccount()
    }
    func disconnect() {
        BrewDiscord.shared.unlinkAccount()
        BrewKeychain.set(nil,for:"discordRefresh")
        linked = false; ready = false; showing = false; shownKey = ""
        status = "Not connected"
    }

    // What's playing → Discord. Only sends when something Discord shows changed (song, pause, a jump, settings).
    func show(_ p:Player?) {
        if let p { forBear(p) }
        guard inBuild else { return }
        if let p { player = p }
        guard linked else { return }
        if !ready {
            if Date() > retryAt { retryAt = Date().addingTimeInterval(60); BrewDiscord.shared.retry() }
            return
        }
        guard enabled, let p, p.playing, let t = p.current, p.duration > 0 else {
            if showing { showing = false; shownKey = ""; BrewDiscord.shared.clear() }
            return
        }
        let rate = Double(max(p.rate,0.01))
        let start = Date().timeIntervalSince1970 - p.seconds / rate
        // (build 48) an account with its own music: the cover is on this iPhone (or private to the account), so a small
        // copy goes to cukees.com while the song plays; Discord can only show a picture it can fetch
        let cover = !showCover ? nil : p.own && t.shared != true ? t.cover.flatMap { ownCover($0,t) } : t.cover.map { API.root.absoluteString + "/cv/" + $0 }
        let key = t.id + "|" + t.title + "|" + t.artist + "|\(rate)|" + (cover ?? "")
        guard key != shownKey || abs(start - shownStart) > 2 else { return }
        shownKey = key; shownStart = start; showing = true
        BrewDiscord.shared.show(title:Self.clip(t.title),artist:Self.clip(t.artist),album:Self.clip(t.m.album ?? "Brew"),cover:cover,
                                start:start * 1000,end:(start + p.duration / rate) * 1000,
                                button:showButton ? API.root.absoluteString + "/#room" : nil)
    }
    private var coverKey = "", coverSong = "", coverLink = "", coverAt = Date.distantPast, coverBusy = false, coverFailed = Date.distantPast
    /// The public address of the copy for this cover; nil until it is there (the status shows without a picture meanwhile).
    /// (1.2) it says which song it belongs to, so bear shows it for exactly that song; "Hide cover on Discord" is kept.
    private func ownCover(_ art:String,_ t:Song) -> String? {
        guard let fp = MyMusic.shared.fp(of:t.id) else { return nil }
        if MyMusic.shared.coverHidden(t.id) {
            if coverSong == fp { coverSong = ""; coverKey = ""; coverLink = ""; Task { _ = try? await API.call("/api/np-cover",method:"DELETE") } }   // hidden just now: taken away at once
            return nil
        }
        let key = art + "|" + fp
        if coverKey == key, Date().timeIntervalSince(coverAt) < 480 { return coverLink }
        let known = coverKey == key ? coverLink : nil
        guard !coverBusy, Date().timeIntervalSince(coverFailed) > 60 else { return known }
        coverBusy = true
        Task { @MainActor in
            defer { coverBusy = false }
            var raw = BrewFiles.coverURL(art,large:true).flatMap { try? Data(contentsOf:$0) } ?? BrewFiles.coverURL(art,large:false).flatMap { try? Data(contentsOf:$0) }
            if raw == nil { raw = try? await API.call("/m/c/" + art + ".t") }
            guard let raw, let small = Self.small(raw), let link = try? await Self.send(small,fp) else { coverFailed = Date(); return }
            coverKey = key; coverSong = fp; coverLink = link; coverAt = Date()
            shownKey = ""; show(nil)
        }
        return known
    }
    func coverChanged() { shownKey = ""; if let player { show(player) } }
    /// (1.2) Whoever linked bear with their Brew account sends the cover of what they play too, without a Discord status on the
    /// iPhone, so /np shows the cover the song has here.
    private var bear = false, bearAsked = Date.distantPast
    private func forBear(_ p:Player) {
        guard p.own, p.signedIn, !p.preview, p.playing, let t = p.current, t.shared != true, let art = t.cover else { return }
        if Date().timeIntervalSince(bearAsked) > 600 {
            bearAsked = Date()
            Task { @MainActor in
                struct Me:Decodable { let bear:Bool? }
                if let d = try? await API.call("/api/me"), let me = try? JSONDecoder().decode(Me.self,from:d) { bear = me.bear == true }
            }
        }
        if bear { _ = ownCover(art,t) }
    }
    private static func small(_ data:Data) -> Data? {
        guard let image = UIImage(data:data), image.size.width > 0, image.size.height > 0 else { return nil }
        let k = min(1,320 / max(image.size.width,image.size.height))
        let size = CGSize(width:max(1,(image.size.width * k).rounded()),height:max(1,(image.size.height * k).rounded()))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let out = UIGraphicsImageRenderer(size:size,format:format).image { _ in image.draw(in:CGRect(origin:.zero,size:size)) }
        return out.jpegData(compressionQuality:0.85)
    }
    private static func send(_ picture:Data,_ song:String) async throws -> String {
        var req = URLRequest(url:API.root.appendingPathComponent("api/np-cover"))
        req.httpMethod = "POST"
        req.setValue("1",forHTTPHeaderField:"X-Brew")
        req.setValue("image/jpeg",forHTTPHeaderField:"Content-Type"); req.setValue(song,forHTTPHeaderField:"X-Brew-Song")
        let (data,response) = try await URLSession.shared.upload(for:req,from:picture)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let link = (try? JSONSerialization.jsonObject(with:data) as? [String:Any])?["url"] as? String,
              link.hasPrefix(API.root.absoluteString + "/cv/") else { throw URLError(.badServerResponse) }
        return link
    }
    // Discord wants 2 to 128 characters.
    static func clip(_ text:String) -> String {
        var s = text.trimmingCharacters(in:.whitespacesAndNewlines)
        while s.utf8.count > 125 { s.removeLast() }
        return s.count < 2 ? s + "\u{200B}\u{200B}" : s
    }
}

// The Discord sign-in is kept in the iPhone's Keychain (this device only), never on cukees.com.
enum BrewKeychain {
    private static func query(_ key:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"com.cukees.brew", kSecAttrAccount as String:key]
    }
    static func get(_ key:String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out:AnyObject?
        guard SecItemCopyMatching(q as CFDictionary,&out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func set(_ value:String?,for key:String) {
        SecItemDelete(query(key) as CFDictionary)
        guard let value, !value.isEmpty, let data = value.data(using:.utf8) else { return }
        var q = query(key)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary,nil)
    }
}

struct DiscordSettings:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var d = DiscordLink.shared
    var body:some View {
        Text("Discord").font(.brew(20,"ExtraBold"))
        VStack(alignment:.leading,spacing:14) {
            if !d.inBuild {
                Text("Discord isn't in this build of Brew yet.").font(.brew(14)).foregroundStyle(Color.latte)
            } else if !d.linked {
                Text("Show the song you're playing on your Discord profile, with the cover and a time bar. Works anywhere, no computer needed.")
                    .font(.brew(14)).foregroundStyle(Color.latte)
                Button { d.connect() } label: {
                    Label("Connect Discord",systemImage:"link").font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,13)
                        .background(Color(brew:0x5865F2),in:Capsule()).foregroundStyle(.white)
                }
                if d.status != "Not connected" { Text(d.status).font(.brew(13)).foregroundStyle(Color.faded) }
            } else {
                HStack(spacing:8) {
                    Circle().fill(d.ready ? Color.green : Color.orange).frame(width:8,height:8)
                    Text(d.ready ? "Connected" : d.status).font(.brew(14,"Bold"))
                }
                Toggle("Show what I'm playing",isOn:$d.enabled)
                Toggle("Show the cover",isOn:$d.showCover).disabled(!d.enabled)
                Toggle("\u{201C}Listen along\u{201D} button",isOn:$d.showButton).disabled(!d.enabled)
                Text("Pausing clears your status. Songs marked \u{201C}Hide cover on Discord\u{201D} never show their cover. The button opens the bear's room on cukees.com. Discord hides your own button from you, but your friends see it.")
                    .font(.brew(13)).foregroundStyle(Color.latte)
                Button("Disconnect Discord") { p.ask = Ask(title:"Disconnect Discord?",button:"Disconnect") { DiscordLink.shared.disconnect() } }.foregroundStyle(Color.latte)
            }
        }.padding().frame(maxWidth:.infinity,alignment:.leading).background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
    }
}
