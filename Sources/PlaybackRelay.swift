import SwiftUI

struct PlaybackSnapshot: Decodable {
    let rev:Int
    let source:String?
    let queue:[String]?
    let device:String?
    let position:Double?
    let playing:Bool?
    let rate:Double?
}
@MainActor final class PlaybackRelay: ObservableObject {
    @Published var other:PlaybackSnapshot?
    @Published var problem:String?
    private let device = UUID().uuidString
    private var rev = -1
    private var owns = false
    private var busy = false
    private var refreshNeeded = false
    private var epoch = UUID()
    private var lastOrder:[String] = []
    private var lastPlaying = false
    private var lastTime = 0.0
    private var lastSent = Date.distantPast
    private var lastCheck = Date()
    private var lastRate:Float = 1

    func reset() {
        epoch = UUID()
        other = nil; problem = nil; rev = -1; owns = false; busy = false
        refreshNeeded = false; lastPlaying = false; lastOrder = []; lastSent = .distantPast
    }
    private func tag(_ song:Song) -> String {
        BrewFiles.fingerprint(title:song.title,artist:song.artist)
    }
    func match(_ item:PlaybackSnapshot,_ p:Player) -> [Song?] {
        var lookup = [String:Song]()
        for song in p.songs { let fp = tag(song); if lookup[fp] == nil { lookup[fp] = song } }
        return (item.queue ?? []).map { lookup[$0] }
    }
    private func allowed(_ p:Player) -> Bool {
        p.signedIn && !p.visitor && !p.preview && p.accountID != nil
    }
    private func read(_ p:Player,_ token:UUID) async throws -> PlaybackSnapshot {
        let data = try await API.call("/api/playback")
        guard token == epoch, allowed(p) else { throw CancellationError() }
        let item = try JSONDecoder().decode(PlaybackSnapshot.self,from:data)
        guard item.rev >= rev else { throw CancellationError() }
        let lost = owns && item.device != device
        rev = item.rev; owns = item.device == device
        other = owns || item.queue == nil ? nil : item
        if lost {
            p.pauseForHandoff()
            lastPlaying = false
            p.note("Playback continued on another device")
        }
        problem = nil
        return item
    }
    func refresh(_ p:Player) async {
        guard allowed(p) else { return }
        if busy { refreshNeeded = true; return }
        let token = epoch
        busy = true; refreshNeeded = false
        defer { if token == epoch { busy = false } }
        do { _ = try await read(p,token) }
        catch { if token == epoch { problem = "Couldn't refresh playback." } }
    }
    private func write(_ p:Player,_ token:UUID,order:[String],position:Double,play:Bool,claim:Bool,rate:Float? = nil) async throws {
        let payload:[String:Any] = ["device":device,"source":"iPhone","queue":order,"position":max(0,position),"rate":rate ?? p.speed,"playing":play,"rev":rev,"claim":claim]
        let raw = try await API.call("/api/playback",payload)
        guard token == epoch, allowed(p) else { throw CancellationError() }
        rev = try JSONDecoder().decode(PlaybackSnapshot.self,from:raw).rev
        owns = true; other = nil; problem = nil; lastSent = Date()
    }
    func take(_ p:Player,_ expected:Int) async {
        guard allowed(p), !busy else { return }
        let token = epoch
        busy = true
        defer { if token == epoch { busy = false } }
        do {
            let item = try await read(p,token)
            guard item.rev == expected, other != nil else { problem = "Queue changed. Check it and tap again."; return }
            let matched = match(item,p)
            guard !matched.isEmpty, matched[0] != nil else { problem = "Import the current song first."; return }
            let tracks = matched.compactMap { $0 }
            let at = min(item.position ?? 0,max(0,(tracks[0].m.duration ?? 86400)-0.2))
            let speed = Float(item.rate ?? 1)
            try await write(p,token,order:tracks.map(tag),position:at,play:true,claim:true,rate:speed)
            p.changeSpeed(speed)
            p.begin(tracks,at:0,from:"From "+(item.source ?? "Brew"),position:at)
        } catch { if token == epoch { refreshNeeded = true; problem = "Couldn't transfer playback." } }
    }
    func observe(_ p:Player) async {
        await refresh(p)
        var retry = Date().addingTimeInterval(5)
        while !Task.isCancelled && allowed(p) {
            if rev < 0 && Date() >= retry { retry = Date().addingTimeInterval(20); await refresh(p) }
            if refreshNeeded { await refresh(p) }
            if !busy && p.current != nil && p.queue.indices.contains(p.index) {
                let ids = p.queue.dropFirst(p.index).prefix(500).map { $0.id }
                let now = Date(), time = p.seconds, play = p.playing
                let order = Array(ids)
                let elapsed = now.timeIntervalSince(lastCheck)
                let seek = abs(time-lastTime-(lastPlaying ? elapsed*Double(lastRate) : 0)) > 1.25
                let started = play && (!lastPlaying || order.first != lastOrder.first)
                let changed = lastPlaying != play || lastOrder != order || seek || lastRate != p.speed
                lastTime = time; lastRate = p.speed; lastCheck = now
                if (started || (owns && (changed || (play && now.timeIntervalSince(lastSent)>45)))) && rev >= 0 {
                    let token = epoch
                    busy = true
                    do {
                        let keys = p.queue.dropFirst(p.index).prefix(500).map(tag)
                        try await write(p,token,order:keys,position:time,play:play,claim:started)
                    } catch {
                        if token == epoch { refreshNeeded = true; problem = "Playback sync interrupted." }
                    }
                    guard token == epoch else { return }
                    busy = false
                }
                if rev >= 0 { lastOrder = order; lastPlaying = play }
            }
            do { try await Task.sleep(for:.milliseconds(450)) } catch { return }
        }
    }
}
struct ContinuePlayback:View {
    @EnvironmentObject var p:Player
    @ObservedObject var relay:PlaybackRelay
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if let item = relay.other {
                let songs = relay.match(item,p)
                let current = songs.first ?? nil
                let seconds = Int(item.position ?? 0)
                let missing = songs.filter { $0 == nil }.count
                // (build 43) cover, where it plays, one clear button
                HStack(spacing:12) {
                    Cover(song:current,radius:10).frame(width:54,height:54)
                    VStack(alignment:.leading,spacing:2) {
                        Text(((item.playing ?? false) ? "Playing on " : "Paused on ")+(item.source ?? "another device")).textCase(.uppercase)
                            .font(.brew(11,"Bold")).kerning(0.6).foregroundStyle(Color.rose).lineLimit(1)
                        Text(current?.title ?? "Import this song to continue").font(.brew(16,"ExtraBold")).foregroundStyle(Color.cream).lineLimit(1)
                        Text([current?.artist,String(format:"%d:%02d",seconds/60,seconds%60),songs.count > 1 ? "\(songs.count-1) up next" : nil].compactMap { $0 }.joined(separator:" · "))
                            .font(.brew(12)).foregroundStyle(Color.latte).lineLimit(1)
                    }
                    Spacer(minLength:0)
                }
                Button("Continue here") { Task { await relay.take(p,item.rev) } }.disabled(current == nil)
                    .font(.brew(14,"ExtraBold")).foregroundStyle(Color.ink).buttonStyle(BrewPill(h:16,v:9))
                if missing > 0 { Text("\(missing) unavailable on this device").font(.brew(13)) }
                if songs.count>1 {
                    DisclosureGroup("Up next") {
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:6) {
                                ForEach(Array(songs.dropFirst().enumerated()),id:\.offset) { _, song in
                                    Text(song?.title ?? "Not on this device").font(.brew(14))
                                }
                            }
                        }.frame(maxHeight:140)
                    }.tint(Color.rose)
                }
            }
            if let problem = relay.problem { Button(problem+" Retry") { Task { await relay.refresh(p) } } }
        }
        .padding(relay.other == nil ? 0 : 12)
        .background(LinearGradient(colors:[Color.rose.opacity(relay.other == nil ? 0 : 0.18),Color.mocha.opacity(relay.other == nil ? 0 : 1)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:18))
        .task { await relay.refresh(p) }
    }
}
