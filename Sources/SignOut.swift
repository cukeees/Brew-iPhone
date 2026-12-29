import SwiftUI
import AVFoundation

/// (1.2) Signing out, made new. The old button only opened a question in a pop-up, and it depended on iOS showing that pop-up;
/// and a refresh that was still on its way could sign you in again a second later. Now the button asks in its own place (no
/// pop-up), and pressing "Sign out" there signs out in the same instant: see Player.signOut().
struct SignOutButton:View {
    @EnvironmentObject private var p:Player
    @State private var asking = false
    var body:some View {
        VStack(spacing:12) {
            if asking {
                Text(p.visitor ? "Leave the samples?" : "Sign out of Brew?").font(.brew(16,"ExtraBold")).foregroundStyle(Color.cream)
                if !p.visitor { Text("Your music stays on this iPhone. Likes, playlists and lyrics are kept in your account.").font(.brew(13)).foregroundStyle(Color.latte).multilineTextAlignment(.center) }
                HStack(spacing:10) {
                    Button { asking = false } label: { Self.face(Text("Cancel"),fill:Color.cream.opacity(0.12),ink:Color.cream) }.accessibilityIdentifier("SignOutNo")
                    Button { Haptics.success(); p.signOut() } label: { Self.face(Text(p.visitor ? "Leave" : "Sign out"),fill:Color.rose,ink:Color.ink) }.accessibilityIdentifier("SignOutYes")
                }
            } else {
                Button { asking = true; Haptics.tap(0.5) } label: {
                    Self.face(Label(p.visitor ? "Leave the samples" : "Sign out",systemImage:"rectangle.portrait.and.arrow.right"),fill:Color.rose.opacity(0.16),ink:Color.rose)
                }.accessibilityIdentifier("SignOut")
            }
        }
        .buttonStyle(BrewPress())
        .padding(asking ? 14 : 0)
        .background(asking ? Color.mocha : .clear,in:RoundedRectangle(cornerRadius:18,style:.continuous))
    }
    private static func face<V:View>(_ v:V,fill:Color,ink:Color) -> some View {
        v.font(.brew(16,"ExtraBold")).foregroundStyle(ink).frame(maxWidth:.infinity,minHeight:50).background(fill,in:Capsule()).contentShape(Capsule())
    }
}

/// The devices signed in to your account, like Settings on the computer: sign out one, or all others.
struct DevicesCard:View {
    struct Device:Decodable,Identifiable { let id:String; let label:String; let seen:Double; let current:Bool }
    @State private var list = [Device]()
    @State private var open = false
    @State private var note = ""
    @State private var busy = false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Button { withAnimation(.snappy) { open.toggle() }; if open { Task { await load() } } } label: {
                HStack { Label("Where you're signed in",systemImage:"laptopcomputer.and.iphone"); Spacer(); Image(systemName:open ? "chevron.up" : "chevron.down").font(.system(size:12,weight:.bold)).foregroundStyle(Color.latte) }.contentShape(Rectangle())
            }
            if open {
                ForEach(list) { d in
                    HStack(spacing:10) {
                        VStack(alignment:.leading,spacing:2) {
                            Text(verbatim:Self.name(d.label)).font(.brew(15,"Bold")).foregroundStyle(Color.cream)
                            if d.current { Text("This iPhone").font(.brew(12.5)).foregroundStyle(Color.rose) }
                            else { Text(Date(timeIntervalSince1970:d.seen / 1000),format:.relative(presentation:.named)).font(.brew(12.5)).foregroundStyle(Color.latte) }
                        }
                        Spacer()
                        if !d.current { Button("Sign out") { Task { await end(["id":d.id]) } }.font(.brew(13,"Bold")).foregroundStyle(Color.rose) }
                    }
                }
                if list.contains(where:{ !$0.current }) { Button("Sign out everywhere else") { Task { await end(["all":true]) } }.font(.brew(14,"Bold")).foregroundStyle(Color.rose) }
                if !note.isEmpty { Text(verbatim:note).font(.brew(13)).foregroundStyle(Color.latte) }
            }
        }.disabled(busy)
    }
    static func name(_ label:String) -> String { ["web":"cukees.com","presence":"bear / Discord"][label] ?? label }
    @MainActor private func load() async {
        do { list = try JSONDecoder().decode([Device].self,from:try await API.call("/api/me/sessions")); note = "" } catch { note = error.localizedDescription }
    }
    @MainActor private func end(_ body:[String:Any]) async {
        busy = true; defer { busy = false }
        do { _ = try await API.call("/api/me/sessions",body); Haptics.success(); await load() } catch { note = error.localizedDescription }
    }
}

#if DEBUG
/// Only for the button tests: a pretend cukees.com inside the app, so signing in and out is tried for real, with a slow answer on
/// its way at the moment of signing out. Never in a release.
final class FakeBrew:URLProtocol {
    static var on:Bool { ProcessInfo.processInfo.arguments.contains("-fakeAccount") }
    static func start() {
        guard on else { return }
        URLProtocol.registerClass(FakeBrew.self)
        if ProcessInfo.processInfo.arguments.contains("-fakeSignedIn") { signIn() }
    }
    private static func signIn() {
        if let c = HTTPCookie(properties:[.name:"brew_s",.value:"faketoken",.domain:"cukees.com",.path:"/",.secure:"TRUE",.expires:Date().addingTimeInterval(86400)]) { HTTPCookieStorage.shared.setCookie(c) }
    }
    override class func canInit(with request:URLRequest) -> Bool { request.url?.host == API.root.host }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let path = request.url?.path ?? "", known = (HTTPCookieStorage.shared.cookies ?? []).contains { $0.name == "brew_s" }
        var status = 200, body = "{}", wait = 0.05
        switch path {
        case "/api/library":
            wait = 2.5   // slow on purpose
            if known { body = #"{"me":{"name":"Tester","kind":"listener","id":7,"username":"tester","own":true},"tracks":[],"playlists":[],"state":[]}"# } else { status = 401 }
        case "/api/login": FakeBrew.signIn()
        case "/api/local": body = #"{"items":[],"more":false}"#
        case "/api/social": body = #"{"room":null,"me":{"id":7,"username":"tester","animal":"bear","vis":"friends","bio":"Coffee and loud music","live":true,"quiet":0,"streak":4,"best":9,"hidden":{"songs":0,"artists":[]},"badges":["alpha"]},"friends":[{"id":8,"username":"milo","name":"Milo","animal":"fox","bio":"","streak":2,"live":{"title":"Leave the light on","artist":"Brew"},"room":null},{"id":9,"username":"june","name":"June","animal":"frog","bio":"","streak":0,"live":null,"room":null}],"incoming":[],"outgoing":[],"reacts":[]}"#
        case "/api/me/sessions": body = "[]"
        default: if !known && path != "/api/logout" { status = 401 }
        }
        DispatchQueue.global().asyncAfter(deadline:.now() + wait) { [weak self] in
            guard let self, let url = self.request.url, let r = HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:["Content-Type":"application/json"]) else { return }
            self.client?.urlProtocol(self,didReceive:r,cacheStoragePolicy:.notAllowed)
            self.client?.urlProtocol(self,didLoad:Data(body.utf8)); self.client?.urlProtocolDidFinishLoading(self)
        }
    }
}
/// "-editProfile" and "-badges": pages that need an account, with made-up content, for the pictures.
struct DemoSheets:ViewModifier {
    @State private var on = false
    private static let args = ProcessInfo.processInfo.arguments
    private static let me = ##"{"id":0,"av":0,"bn":0,"username":"tester","animal":"bear","vis":"friends","bio":"Coffee and music","live":true,"quiet":0,"streak":4,"best":9,"hidden":{"songs":0,"artists":[]},"tint":"#ff8fbb","look":{"banner":"hearts","tint2":null,"frame":"ears","font":"normal","mood":"on repeat","hide":[]},"plus":false,"maxPins":1,"offer":false,"pins":[{"title":"A song","artist":"An artist"}]}"##
    func body(content:Content) -> some View {
        content.onAppear { on = ["-editProfile","-badges","-selfTest"].contains(where:Self.args.contains) }
            .sheet(isPresented:$on) {
                if Self.args.contains("-selfTest") { SelfTest() }
                else if Self.args.contains("-badges") {
                    ScrollView { VStack(alignment:.leading,spacing:14) {
                        ProfileTop(name:"tester",animal:"bear",bio:"Coffee and music",tint:"#ff8fbb",look:BrewLookData(),badges:["staff","plus","bestie","helper"])
                        ForEach(BadgeRow.all.keys.sorted(),id:\.self) { BadgeRow(ids:[$0]) }
                    }.padding(18) }.background(Color.roast)
                } else if let me = try? JSONDecoder().decode(SocialData.Me.self,from:Data(Self.me.utf8)) { ProfileEditor(me:me) { } }
            }
    }
}
/// "-selfTest": tries the parts no button shows, for real: finding silence, playing two songs over it, and fixing lyrics.
struct SelfTest:View {
    @State private var said = "running"
    var body:some View { Text(verbatim:said).font(.system(size:15)).padding().accessibilityIdentifier("SelfTest").frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.roast).task { said = await run() } }
    /// 1.5 s of silence, 3 s of sound, 1.5 s of silence
    private func song(_ name:String) -> URL {
        let rate = 44100, n = rate * 6, url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".wav")
        var d = Data(); func u32(_ v:Int) { withUnsafeBytes(of:UInt32(v).littleEndian) { d.append(contentsOf:$0) } }; func u16(_ v:Int) { withUnsafeBytes(of:UInt16(v).littleEndian) { d.append(contentsOf:$0) } }
        d.append(Data("RIFF".utf8)); u32(36 + n * 2); d.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16); d.append(Data("data".utf8)); u32(n * 2)
        var pcm = [Int16](repeating:0,count:n); for i in Int(1.5 * 44100)..<Int(4.5 * 44100) { pcm[i] = Int16(9000 * sin(Double(i) * 0.06)) }
        pcm.withUnsafeBytes { d.append(contentsOf:$0) }; try? d.write(to:url); return url
    }
    @MainActor private func run() async -> String {
        let a = song("self-a"), b = song("self-b")
        guard let e = await Edges.measure(a) else { return "FAIL measure" }
        guard abs(e[0] - 1.5) < 0.05, abs(e[1] - 4.5) < 0.05, abs(e[2] - 6) < 0.05 else { return "FAIL edges \(e)" }
        // known already: both are set before they play
        UserDefaults.standard.removeObject(forKey:"brewEdges")
        let one = AVPlayerItem(url:a), two = AVPlayerItem(url:b)
        Edges.shared.fit(AVPlayerItem(url:a),"self-a",a,next:false); Edges.shared.fit(AVPlayerItem(url:b),"self-b",b,next:true)
        for _ in 0..<50 where Edges.shared.start(of:"self-a") == 0 || Edges.shared.start(of:"self-b") == 0 { try? await Task.sleep(for:.milliseconds(100)) }
        Edges.shared.fit(one,"self-a",a,next:false); Edges.shared.fit(two,"self-b",b,next:true)
        let q = AVQueuePlayer(items:[one,two]); q.isMuted = true; q.play()
        let t0 = Date(); var changed = 0.0, at = 0.0
        while Date().timeIntervalSince(t0) < 15 {
            if q.currentItem === two, two.currentTime().seconds > 0 { changed = Date().timeIntervalSince(t0); at = two.currentTime().seconds; break }
            try? await Task.sleep(for:.milliseconds(20))
        }
        q.pause()
        guard changed > 3.5, changed < 5.8, at > 1.3, at < 2.2 else { return "FAIL play changed \(changed) at \(at)" }
        let raw = Data(#"{"model":{"synced":true,"kind":"word","lines":[{"start":1,"end":2,"text":"Hello big world","section":"Verse","words":[{"text":"Hello","start":1,"end":1.3,"space":true},{"text":"big","start":1.3,"end":1.6,"space":true},{"text":"world","start":1.6,"end":2,"space":true}]},{"start":3,"end":4,"text":"Second line","section":null,"words":null}]}}"#.utf8)
        guard let m = LyricFix.model(raw), let n = LyricFix.line(m,0,"Hello small world"), let file = LyricFix.file(n,from:raw), LyricFix.lines(file) == ["Hello small world","Second line"] else { return "FAIL line" }
        guard let ly = try? JSONDecoder().decode(Lyrics.self,from:file).model, ly.lines[0].words?[2].start == 1.6 else { return "FAIL times" }
        guard let s1 = LyricFix.sig(raw), let s2 = LyricFix.sig(file), s1 != s2, s1 == "1m4tcyj.23" else { return "FAIL sig" }
        guard LyricFix.text(m) == "[Verse]\nHello big world\nSecond line", LyricFix.file(LyricFix.untimed(m),from:raw) != nil, LyricFix.move(m,1,-0.2) != nil else { return "FAIL text" }
        let pic = UIGraphicsImageRenderer(size:CGSize(width:900,height:900)).image { c in UIColor.systemPink.setFill(); c.fill(CGRect(x:0,y:0,width:900,height:450)); UIColor.systemTeal.setFill(); c.fill(CGRect(x:0,y:450,width:900,height:450)) }
        guard let cut = LyricFix.filled(pic.pngData()!,CGSize(width:1600,height:520),most:420_000), let back = UIImage(data:cut), back.size == CGSize(width:1600,height:520) else { return "FAIL banner" }
        guard let c = GameColours.from(pic), c.count == 4, Set(c).count == 4 else { return "FAIL colours" }
        // (1.2) a song goes to Recently deleted and comes back with its file; the car's pages are filled and start music
        let mine = MyMusic.shared, was = mine.account
        mine.open(987_654); mine.removeAll()
        let r = await mine.add([a]); guard r.added == 1, let i = mine.saved.items.first else { return "FAIL add \(r.added) \(r.failed)" }
        mine.remove([i.id]); guard mine.saved.items.isEmpty, mine.trash.count == 1, let g = mine.trash.first, g.left == 30 else { return "FAIL trash \(mine.trash.count)" }
        guard case .back = mine.bring(g), mine.trash.isEmpty, let f = mine.file(i.id), (try? Data(contentsOf:f)) == (try? Data(contentsOf:a)) else { return "FAIL back" }
        mine.remove([i.id]); mine.burnAll(); guard mine.trash.isEmpty, mine.file(i.id) == nil else { return "FAIL burn" }
        let l = mine.newList("Test",ids:[]); mine.bringList(MyMusic.PlaylistEntry(id:l.id,name:"Test",fps:["t:1"],at:1,made:1)); mine.deleteList(mine.saved.lists.last!.id)
        guard mine.trash.first?.list?.name == "Test" else { return "FAIL list" }
        mine.removeAll(); if was >= 0 { mine.open(was) } else { mine.close() }
        let car = CarMenu(nil,Player.main); car.fill()
        guard car.home.sections.count >= 2, car.lists.sections.first?.items.count ?? 0 >= 1, !car.albums.sections.isEmpty, !car.artists.sections.isEmpty else { return "FAIL car \(car.home.sections.count) \(car.lists.sections.count)" }
        car.play(Player.main.songs,2,"Car"); guard Player.main.current?.id == Player.main.songs[2].id else { return "FAIL car play" }
        Player.main.pauseForHandoff()
        // the Beat corner: 100 beats a minute over an A minor chord
        var beat = [Float](repeating:0,count:11025 * 40), seed:UInt32 = 7
        for i in beat.indices { let t = Double(i) / 11025; for f in [110,220,261.63,329.63] { beat[i] += Float(0.05 * sin(2 * .pi * f * t)) } }
        for k in 0..<60 { let s = Int(Double(k) * 0.6 * 11025); for i in 0..<1500 where s + i < beat.count { seed = seed &* 1_664_525 &+ 1_013_904_223; let noise = Double(seed >> 16) / 32768 - 1, e = exp(-Double(i) / 250); beat[s + i] += Float(k % 2 == 0 ? sin(2 * .pi * 60 * Double(i) / 11025) * e : noise * 0.5 * e) } }
        let speed = BeatLab.tempo(beat) ?? 0, tone = BeatLab.key(beat)
        guard speed == 100, tone?.0 == "A minor", tone?.1 == "8A" else { return "FAIL beat \(speed) \(tone?.0 ?? "-")" }
        return "ok, second song after \(String(format:"%.2f",changed)) s at \(String(format:"%.2f",at))"
    }
}
#endif
