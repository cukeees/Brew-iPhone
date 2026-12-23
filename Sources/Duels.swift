import SwiftUI

// (1.1) Duels, the same as on the computer: two friends play the rhythm game of the same song at the same time and see each other's
// points. 10,000 is every syllable hit perfectly, so a phone with fewer arrows is a fair opponent. The points only pass through
// cukees.com; the iPhone sends its own about once a second and never waits for an answer while you play.
struct GameOpen:Identifiable { let id = UUID(); let song:Song; var duel = false }

@MainActor final class DuelRoom:ObservableObject {
    static let shared = DuelRoom()
    struct Invite:Identifiable { let id:String; let who:String; let title:String; let artist:String; let song:Song? }
    struct Duel { let id:String; let who:String; let song:Song; var state = State.asked; var me = 0; var them = 0; var themDone = false; var themLeft = false; var startAt = 0.0 }
    enum State { case asked, play, done }
    struct Row:Decodable { let id:String; let mine:Bool; let with:String; let title:String; let artist:String; let state:Int; let me:Int?; let them:Int? }
    private struct Rows:Decodable { let duels:[Row] }
    @Published var invite:Invite?
    @Published private(set) var duel:Duel?
    weak var player:Player?
    private var watcher:Task<Void,Never>?
    private var sent = -1, doneAt = 0.0

    /// a message from the live connection: news from friends, or something about a duel
    static func heard(_ text:String) {
        guard let d = text.data(using:.utf8), let m = (try? JSONSerialization.jsonObject(with:d)) as? [String:Any] else { return }
        if m["k"] as? String == "note" { BrewNotes.shared.said(m) } else if m["k"] as? String == "duel" { shared.on(m) }
    }
    private static func plain(_ s:String) -> String { String(s.lowercased().folding(options:.diacriticInsensitive,locale:Locale(identifier:"en_US_POSIX")).filter { $0.isLetter || $0.isNumber }) }
    private func find(_ title:String,_ artist:String) -> Song? {
        player?.songs.first { $0.hasLyrics == true && DuelRoom.plain($0.title) == DuelRoom.plain(title) && DuelRoom.plain($0.artist) == DuelRoom.plain(artist) }
    }
    private func on(_ m:[String:Any]) {
        guard let a = m["a"] as? String, let id = m["id"] as? String else { return }
        if a == "ask" {
            guard duel == nil, player?.game == nil else { return }
            invite = Invite(id:id,who:m["who"] as? String ?? "",title:m["ti"] as? String ?? "",artist:m["ar"] as? String ?? "",song:find(m["ti"] as? String ?? "",m["ar"] as? String ?? ""))
            return
        }
        if a == "no" || a == "go", invite?.id == id { invite = nil } // taken back, or answered on another device
        guard duel?.id == id else { return }
        switch a {
        case "go": go(id,Double(m["in"] as? Int ?? 4000) / 1000)
        case "no": over(m["why"] as? String ?? "later")
        case "score": duel?.them = m["s"] as? Int ?? 0
        case "done": duel?.them = m["s"] as? Int ?? 0; duel?.themDone = true
        default: break
        }
    }
    /// invitations nobody answered yet
    static func waiting() async -> [Row] {
        guard let d = try? await API.call("/api/duel") else { return [] }
        return ((try? JSONDecoder().decode(Rows.self,from:d))?.duels ?? []).filter { !$0.mine && $0.state == 0 }
    }
    /// opened from a notification; when Brew was closed, its library has to be there first
    func look() async {
        for _ in 0..<60 where player?.signedIn != true || player?.songs.isEmpty != false { try? await Task.sleep(for:.milliseconds(250)) }
        guard duel == nil, let r = await DuelRoom.waiting().first else { player?.note(L("That duel is over")); return }
        invite = Invite(id:r.id,who:r.with,title:r.title,artist:r.artist,song:find(r.title,r.artist))
    }
    func ask(_ friend:Int,_ who:String,_ song:Song) async -> String? {
        guard duel == nil else { return L("One duel at a time") }
        do {
            let d = try await API.call("/api/duel",["to":friend,"title":song.title,"artist":song.artist])
            guard let id = ((try? JSONSerialization.jsonObject(with:d)) as? [String:Any])?["id"] as? String else { return L("Something went wrong") }
            sent = -1; duel = Duel(id:id,who:who,song:song); watch(); return nil
        } catch { return error.localizedDescription }
    }
    func answer(_ i:Invite,yes:Bool) {
        invite = nil
        guard yes, let song = i.song ?? find(i.title,i.artist), let p = player else { tell(i.id,"no",["why":i.song == nil ? "song" : "later"]); return }
        if Together.shared.id != nil { tell(i.id,"no",["why":"later"]); p.note(L("Leave the listening session first.")); return }
        sent = -1; duel = Duel(id:i.id,who:i.who,song:song)
        Task {
            do { _ = try await API.call("/api/duel/\(i.id)/accept",[:]); go(i.id,4); watch() } catch { duel = nil; p.note(error.localizedDescription) }
        }
    }
    private func tell(_ id:String,_ act:String,_ body:[String:Any]) { Task { _ = try? await API.call("/api/duel/\(id)/\(act)",body) } }
    private func go(_ id:String,_ wait:Double) {
        guard duel?.id == id, duel?.state == .asked, let song = duel?.song, let p = player else { return }
        duel?.startAt = CACurrentMediaTime() + wait; duel?.state = .play
        if p.game == nil { p.game = GameOpen(song:song,duel:true) }
    }
    // the live connection can miss a word: every few seconds cukees.com is asked how it stands
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(4)) } catch { return }
                guard let self, let d = self.duel else { return }
                if d.state == .play || (d.state == .done && (d.themDone || d.themLeft)) { continue }
                guard let raw = try? await API.call("/api/duel/" + d.id), let r = try? JSONDecoder().decode(Row.self,from:raw), self.duel?.id == d.id else { continue }
                if d.state == .asked && r.state == 1 { self.go(d.id,1.5) }
                else if d.state == .asked && r.state == 3 { self.over("later") }
                else if d.state == .done, let s = r.them { self.duel?.them = s; self.duel?.themDone = true }
                else if d.state == .done && CACurrentMediaTime() - self.doneAt > 90 { self.duel?.themLeft = true }
            }
        }
    }
    private func over(_ why:String) {
        guard let d = duel else { return }
        if d.state != .asked { if !d.themDone { duel?.themLeft = true }; return }
        duel = nil; watcher?.cancel()
        player?.note(String(format:L(why == "song" ? "@%@ doesn't have that song" : why == "left" ? "@%@ left the duel" : "@%@ can't right now"),d.who))
    }
    // ---- called by the game ----
    func points(_ s:Int,combo:Int,part:Int) {
        guard let d = duel, d.state == .play else { return }
        duel?.me = s; guard s != sent else { return }
        sent = s; tell(d.id,"score",["s":s,"c":combo,"p":part])
    }
    func finished(_ s:Int) {
        guard let d = duel, d.state == .play else { return }
        duel?.me = s; duel?.state = .done; doneAt = CACurrentMediaTime()
        Task {
            guard let raw = try? await API.call("/api/duel/\(d.id)/done",["s":s]), let r = try? JSONDecoder().decode(Row.self,from:raw), duel?.id == d.id, let t = r.them else { return }
            duel?.them = t; duel?.themDone = true
        }
    }
    func left(_ why:String = "left") {
        guard let d = duel else { return }
        watcher?.cancel(); duel = nil
        if d.state != .done { tell(d.id,"no",["why":d.state == .play ? "left" : why]) }
    }
}

/// the invitation and the game itself: shown by whichever screen is on top (see AskHost)
struct DuelHost:ViewModifier {
    @EnvironmentObject private var p:Player
    @ObservedObject private var room = DuelRoom.shared
    var active:Bool
    func body(content:Content) -> some View {
        content.alert(String(format:L("@%@ wants a duel"),room.invite?.who ?? ""),isPresented:Binding(get:{ active && room.invite != nil },set:{ _ in }),presenting:room.invite) { i in
            if i.song != nil {
                Button("Play") { room.answer(i,yes:true) }
                Button("Not now",role:.cancel) { room.answer(i,yes:false) }
            } else { Button("OK",role:.cancel) { room.answer(i,yes:false) } }
        } message: { i in
            Text(verbatim:i.title + " · " + i.artist + "\n" + L(i.song == nil ? "You don't have this song with word timing, so you can't play this one." : "The rhythm game of this song, both at the same moment."))
        }
        .fullScreenCover(item:Binding(get:{ active ? p.game : nil },set:{ if $0 == nil { p.game = nil } })) { TapGameScreen(open:$0).environmentObject(p) }
    }
}

struct DuelPicker:View {
    @Environment(\.dismiss) private var dismiss
    let song:Song
    @State private var friends:[SocialData.Friend]?
    @State private var problem = ""
    @State private var asking = false
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text("You both play the same song at the same moment. Whoever hits more of it wins.").font(.brew(14)).foregroundStyle(Color.latte)
                    if let friends {
                        if friends.isEmpty { Text("Add a friend first: the duel needs two.").font(.brew(15)) }
                        ForEach(friends) { f in
                            Button { Task { asking = true; if let e = await DuelRoom.shared.ask(f.id,f.username,song) { problem = e } else { dismiss() }; asking = false } } label: {
                                HStack(spacing:12) {
                                    Face(name:f.username,animal:f.animal,size:42,id:f.id,av:f.av)
                                    Text(verbatim:"@" + f.username).font(.brew(16,"Bold")); Spacer()
                                    if f.live != nil { Text("Playing now").font(.brew(12.5)).foregroundStyle(Color.rose) }
                                }.padding(12).background(Color.mocha,in:RoundedRectangle(cornerRadius:16)).contentShape(Rectangle())
                            }.buttonStyle(BrewPress()).disabled(asking)
                        }
                    } else if problem.isEmpty { ProgressView().frame(maxWidth:.infinity).padding(30) }
                    if !problem.isEmpty { Text(problem).font(.brew(14)).foregroundStyle(Color.rose) }
                }.padding()
            }.background(Color.roast).navigationTitle("Duel a friend").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close") { dismiss() } } }
        }.foregroundStyle(Color.cream).presentationDetents([.medium,.large])
            .task { do { friends = try JSONDecoder().decode(SocialData.self,from:try await API.call("/api/social")).friends } catch { problem = error.localizedDescription } }
    }
}
