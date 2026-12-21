import Foundation

// What the iPhone tells the rest of the world while you listen (0.9):
// • cukees.com "now playing" (/api/now): the live page, the listening room, Brew on your PC and the cover
//   picture Discord shows all see the phone's song. Sent when something changes and every 15 s while playing.
// • Last.fm (owner only): "now playing" when a song starts and a scrobble after half the song or 4 minutes
//   (Last.fm's rule), sent through cukees.com, which keeps the Last.fm login your PC handed over. Scrobbles
//   made with no internet wait on the phone (up to 500) and go out the next time Brew is online.
// • Discord (DiscordLink): the song on your Discord profile, straight from the iPhone.
@MainActor final class BrewSocial {
    static let shared = BrewSocial()
    let client:String = {
        let key = "brewNowClient"
        if let saved = UserDefaults.standard.string(forKey:key) { return saved }
        let made = "ios" + String(UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(12)).lowercased()
        UserDefaults.standard.set(made,forKey:key)
        return made
    }()
    private var listen = ""            // song id of the current listen
    private var lastHeard = 0.0
    private var started = 0.0          // when this listen began (Unix seconds): the scrobble's time stamp
    private var nowPlayingSent = false
    private var scrobbled = false
    private var nowKey = ""
    private var nowAt = Date.distantPast
    private var nowPos = 0.0
    private var sending = false
    private let queueKey = "brewLastfmQueue"

    // Called by the player on every clock tick (heard = seconds listened in this listen) and on every change.
    func observe(_ p:Player, heard:Double?) {
        BrewPractice.shared.check(p)
        guard !p.preview, p.signedIn, let t = p.current else { DiscordLink.shared.show(nil); return }
        // A new listen: another song, or the same song again from the start (repeat one).
        if t.id != listen || (heard.map { $0 + 1 < lastHeard } ?? false) {
            listen = t.id; lastHeard = 0
            nowPlayingSent = false; scrobbled = false
            started = Date().timeIntervalSince1970 - p.seconds
        }
        if let heard { lastHeard = heard }
        let account = !p.visitor && !p.sample && !p.own   // own files aren't on cukees.com: no server now-playing/Last.fm by id
        if account && p.owner { lastfm(p,t,heard:heard) }
        if account { reportNow(p,t) }
        DiscordLink.shared.show(p.visitor ? nil : p)
    }

    func signedOut() {
        listen = ""; nowKey = ""; nowAt = .distantPast
        DiscordLink.shared.show(nil)
    }

    // ---- cukees.com "now playing" ----
    private func reportNow(_ p:Player,_ t:Song) {
        let key = t.id + (p.playing ? "|play" : "|pause")
        let since = Date().timeIntervalSince(nowAt)
        let expected = nowPos + (p.playing ? since * Double(max(p.rate,0.01)) : 0)
        let jumped = key == nowKey && abs(p.seconds - expected) > 3
        let due = p.playing && since > 15
        guard key != nowKey || jumped || due else { return }
        let newSong = !nowKey.hasPrefix(t.id + "|")
        nowKey = key; nowAt = Date(); nowPos = p.seconds
        var body:[String:Any] = ["id":t.id,"pos":max(0,p.seconds),"paused":!p.playing,"c":client,"d":"phone"]
        // what comes next, for handoff to the PC (sent with each new song; cukees.com keeps it for that song)
        if newSong { body["q"] = Array(p.queue.dropFirst(max(0,p.index)).prefix(100).map(\.id)) }
        Task { _ = try? await API.call("/api/now",body) }
    }

    // ---- Last.fm ----
    private func lastfm(_ p:Player,_ t:Song,heard:Double?) {
        if p.playing && !nowPlayingSent {
            nowPlayingSent = true
            Task { _ = try? await API.call("/api/lastfm/np",["id":t.id]) }
        }
        guard let heard, !scrobbled, p.duration > 0 else { return }
        if p.duration < 30 { scrobbled = true; return }          // Last.fm ignores songs under 30 seconds
        guard heard >= min(240,p.duration / 2) else { return }
        scrobbled = true
        var saved = UserDefaults.standard.array(forKey:queueKey) as? [[String:Any]] ?? []
        saved.append(["id":t.id,"ts":Int(started)])
        UserDefaults.standard.set(Array(saved.suffix(500)),forKey:queueKey)
        Task { await flushScrobbles(owner:true) }
    }
    func flushScrobbles(owner:Bool) async {
        guard owner, !sending else { return }
        sending = true
        defer { sending = false }
        while let saved = UserDefaults.standard.array(forKey:queueKey) as? [[String:Any]], !saved.isEmpty {
            let batch = Array(saved.prefix(50))
            guard (try? await API.call("/api/lastfm/scrobble",["list":batch])) != nil else { return }   // offline: try later
            var rest = UserDefaults.standard.array(forKey:queueKey) as? [[String:Any]] ?? []
            rest.removeFirst(min(batch.count,rest.count))
            UserDefaults.standard.set(rest,forKey:queueKey)
        }
    }
}
