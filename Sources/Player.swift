import SwiftUI
import UIKit
import AVFoundation
import MediaPlayer

@MainActor final class Player: ObservableObject {
    @Published var songs = [Song]() { didSet { catalog = Catalog(songs,art:artistArt); PhoneSearch.shared.update(self) } }
    // Artist photos and album artwork chosen on the web (key → picture id).
    private var artistArt = [String:String]()
    private(set) var catalog = Catalog()
    /// (build 32) after a picture changed on this iPhone
    func refreshPictures() { catalog = Catalog(songs,art:artistArt); objectWillChange.send() }
    @Published var name = "Brew"
    @Published var guest = false
    @Published var sample = false
    @Published var visitor = false
    // The owner's account: Last.fm scrobbling (the website holds the owner's Last.fm login).
    @Published private(set) var owner = false
    // 6.0: an account with its own music files on this iPhone (MyMusic) instead of cookie's library
    @Published private(set) var own = false
    @Published private(set) var username: String?
    @Published private(set) var testflight: String?
    @Published var recent = [String:Double]()
    @Published var plays = [String:Int]()
    @Published var likedAt = [String:Double]()
    @Published var source = "Songs"
    @Published var speed: Float = 1
    @Published var repeatMode = 0
    @Published var shuffled = false
    private var original = [Song]()
    private var heard = 0.0
    private var counted = false
    private var lastTime = 0.0
    private var jump = 0.0
    let progress = PlaybackProgress()
    var seconds: Double {
        get { progress.time }
        set { progress.time = newValue }
    }
    @Published var mixes = [Mix]()
    @Published var likes = Set<String>()
    @Published var signedIn = false
    @Published var busy = false
    @Published var message: String?
    @Published var notice: String?
    @Published var editing:Song?     // (1.0.1) sheets for one song, shown from the top of the app
    @Published var lyricCard:Song?
    @Published var lyricFix:LyricJob?  // (1.2)
    @Published var game:GameOpen? // (1.1) the rhythm game, shown from the top screen (DuelHost)
    @Published var checkup = false
    @Published var ask:Ask?   // (1.0.1) the question on screen, see Ask.swift
    private var noticeTask:Task<Void,Never>?
    func note(_ text:String) {
        noticeTask?.cancel()
        notice = text
        Haptics.gentle()
        noticeTask = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(1.8)) } catch { return }
            self?.notice = nil
        }
    }
    private var artTask:Task<Void,Never>?
    // Feel the music (0.7): the song's bass map from Brew (20 values a second, made on the PC by the aligner).
    private var beatMap = [UInt8]()
    private var beatFetch:Task<Void,Never>?
    @Published private(set) var beatReady = false
    var hasBeat:Bool { !beatMap.isEmpty }
    func bass(at time:Double) -> Double {
        let i = Int(time * 20)
        guard time >= 0, beatMap.indices.contains(i) else { return 0 }
        return Double(beatMap[i]) / 255
    }
    private var liveLines = [(start:Double,text:String)]()
    private var liveSong:String?
    private var liveFetch:Task<Void,Never>?
    private var artwork:MPMediaItemArtwork?
    @Published private(set) var aura:SongAura?
    // (0.11) codec, bit depth, sample rate and bitrate of the playing file (read from the file, cached per song)
    @Published private(set) var quality:FileQuality?
    private var qualities = [String:FileQuality]()
    private var qualityTask:Task<Void,Never>?
    /// (1.2) the one player, also when the car, a button in Control Center or Siri starts Brew without a window
    static let main = Player()
    @Published var current: Song? = nil {
        didSet {
            guard oldValue?.id != current?.id || oldValue?.cover != current?.cover else { return }
            if oldValue?.id != current?.id { Together.shared.hostNow(flush:true) } // (build 35) friends hear about a new song at once
            artTask?.cancel()
            artwork = nil
            guard let song = current else { aura = nil; return }
            if oldValue?.id != song.id { loadLiveLyrics(song); loadBeat(song) }
            widgets()
            if let cup = BrewArt.original("cup") { artwork = LockArt.media(cup) }
            guard let key = song.cover else { aura = nil; return }
            artTask = Task { [weak self] in
                guard let image = await LockArt.load(key), !Task.isCancelled,
                      self?.current?.cover == key else { return }
                self?.artwork = LockArt.media(image)
                self?.aura = SongAura.from(image,id:key)
                if self?.preview == false { WidgetBridge.shared.saveCover(image,key:key) }
                self?.widgets()
                self?.publish()
            }
        }
    }
    @Published var duration = 0.0
    @Published var playing = false { didSet { if oldValue != playing { widgets() } } }
    @Published var queue = [Song]()
    @Published var index = 0 {
        // (build 47) the songs you queued sit right after the one playing; when playback moves on by one, one of them is used up
        didSet { if index == oldValue + 1 { if queuedAhead > 0 { queuedAhead -= 1 } } else if index != oldValue { queuedAhead = 0 } }
    }
    /// (build 47) how many songs right after the current one were put there by "Add to queue" / "Play next" / a swipe
    private(set) var queuedAhead = 0
    private var audio = AVQueuePlayer()
    var rate:Float { audio.rate }
    var isRunning:Bool { audio.rate != 0 }
    var loaded:Bool { audio.currentItem != nil }
    // Which way the player cover slides on a song change: +1 forward, -1 back.
    private(set) var skipDirection:CGFloat = 1
    // When a row was swiped a moment ago, its tap must not also play the song.
    // Versions (0.7.1): which version plays when you tap a song with several (Make this the main version).
    @Published private(set) var mainVersions = UserDefaults.standard.dictionary(forKey:"brewMainV") as? [String:String] ?? [:]
    var groupsVersions:Bool { UserDefaults.standard.object(forKey:"brewGroupVersions") as? Bool ?? true }
    func versions(of t:Song) -> [Song] { catalog.versions[catalog.versionKeys[t.id] ?? ""] ?? [t] }
    func isMain(_ t:Song) -> Bool {
        guard catalog.versionKeys[t.id] != nil else { return true }
        return catalog.grouped(versions(of:t),plays:plays,main:mainVersions).first?.main.id == t.id
    }
    func makeMain(_ t:Song) {
        guard let key = catalog.versionKeys[t.id] else { return }
        mainVersions[key] = t.id
        UserDefaults.standard.set(mainVersions,forKey:"brewMainV")
        note("Main version: " + t.versionLabel)
    }
    // A list with one song per group: what Play and Shuffle on a page queue up.
    func mains(_ tracks:[Song]) -> [Song] {
        groupsVersions ? catalog.grouped(tracks,plays:plays,main:mainVersions).map(\.main) : tracks
    }
    var lastSwipe = Date.distantPast
    private var seekTarget = 0.0
    private var seekUntil = Date.distantPast
    var justSwiped:Bool { Date().timeIntervalSince(lastSwipe) < 0.45 }
    var mobileVideos = Set<String>()
    @Published var celebration = 0
    private(set) var accountID:Int?
    @Published private(set) var sleepUntil:Date?
    @Published private(set) var sleepAfterSong = false
    private var sleepTask:Task<Void,Never>?
    // Pause when the song that is playing ends (the queue stays ready on the next song).
    func sleepAtEnd() {
        sleepTimer(nil)
        stopBlend()
        sleepAfterSong = true
        audio.actionAtItemEnd = .pause
        Haptics.success()
    }
    func sleepTimer(_ minutes:Int?) {
        sleepTask?.cancel()
        sleepUntil = nil
        if sleepAfterSong {
            sleepAfterSong = false
            audio.actionAtItemEnd = .advance; reloadUpcoming()
        }
        guard let minutes else { return }
        Haptics.success()
        let interval = minutes * 60
        sleepUntil = Date().addingTimeInterval(Double(interval))
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(interval)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.sleepUntil = nil
            self.stopBlend()
            self.audio.pause()
            self.playing = false
            self.publish()
        }
    }
    var lyricTime:Double {
        let value = audio.currentTime().seconds
        return value.isFinite ? max(0,value) : seconds
    }
    private var observer: NSKeyValueObservation?
    private var clock: Any?
    private var pending = Set<String>()
    private var items = [ObjectIdentifier:Int]()
    private var session = UUID()
    var syncID:UUID { session }
    var changeCursor = 0.0
    @Published var route:String?
    @Published var showLyrics = false
    private(set) var preview = false
    #if DEBUG
    func showPreview() {
        preview = true
        songs = ["After Hours", "Coffee Break", "Pink Skies", "Slow Sunday", "Window Seat", "Midnight Rain"].enumerated().map { i, title in
            Song(id: String(i), akey: "", cover: nil,
                 m: Song.Meta(title: title, artist: ["Simo", "Bear", "Cookie"][i % 3], album: ["Late Shift", "Café au lait", "Sunday Club"][i % 3], lyricsOffset: nil), addedAt: nil)
        }
        if ProcessInfo.processInfo.arguments.contains("-video") { songs[0].video = "preview" }
        songs[0].hasLyrics = true
        mixes = [Mix(id: "demo", name: "Late nights", ids: ["2","1","4"]),Mix(id: "demo2", name: "First coffee", ids: ["3","5"])]
        likes = ["0","4"]
        recent = ["1":9,"3":8,"2":5,"4":4]
        name = "Simo"; guest = false
        signedIn = true
    }
    #endif
    /// (6.9 build 27) Hosting with live sound starts: the songs already queued get their audio tap too.
    func liveTaps() {
        for item in audio.items() { LiveTap.attach(item,song:items[ObjectIdentifier(item)].flatMap { queue.indices.contains($0) ? queue[$0].id : nil }) }
        if let item = incoming?.currentItem { LiveTap.attach(item) }
        LiveTap.setCurrent(audio.currentItem)
    }
    /// (1.0.1) a preset or Even volume was changed in Settings: heard at once, also in the song that's playing
    func soundChanged() { BrewSound.reload(); if BrewSound.active { liveTaps() } }
    private func observeAudio() {
        observer = audio.observe(\.currentItem, options:[.new]) { [weak self] _,_ in
            Task { @MainActor in self?.syncItem() }
        }
        clock = audio.addPeriodicTimeObserver(forInterval:CMTime(seconds:0.1,preferredTimescale:600),queue:.main) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    init() {
        observeAudio()
        hookVoice(); CrashReports.shared.start()
        Task { await SignedOut.flush() }
        LiveLyrics.endAll() // Lock Screen cards from 0.6 (they can't update in the background)
        BrewRemote.handler = { [weak self] command in
            switch command {
            case "toggle": self?.toggle()
            case "next": self?.next()
            case "liked","shuffle","recent": Task { _ = await BrewVoice.start?(command) } // (1.2) Control Center
            default: break
            }
        }
        NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:nil,queue:.main) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor in
                guard let self, let finished = self.items[ObjectIdentifier(item)] else { return }
                if self.sleepAfterSong && self.audio.currentItem === item {
                    self.sleepAfterSong = false
                    self.audio.actionAtItemEnd = .advance
                    if self.audio.items().count > 1 { self.audio.advanceToNextItem() }
                    self.audio.pause()
                    self.playing = false
                    self.publish()
                    return
                }
                // (1.1) repeating is gapless: the next round is already waiting in the queue. This is only for when it isn't.
                if self.repeatMode == 1 && self.audio.items().count <= 1 && (self.audio.currentItem === item || self.audio.currentItem == nil) {
                    self.start(self.queue,at:finished)
                } else if self.repeatMode == 2 && finished == self.queue.count - 1 && self.audio.currentItem == nil {
                    self.start(self.queue,at:0)
                }
            }
        }
        let rc = MPRemoteCommandCenter.shared()
        rc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in self?.seek(time) }
            return .success
        }
        rc.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        rc.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stopBlend(); self?.audio.pause() }; return .success }
        rc.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        rc.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
    }
    func resume() {
        if audio.currentItem == nil { startFromSaved() } else { BrewSounds.shared.stop(); audio.play() }
    }
    // Pick up where you left off: the queue, the song and the position come back (paused) after a restart.
    private var resumeAt = 0.0
    private func startFromSaved() {
        let at = resumeAt
        start(queue,at:index)
        if at > 1 { jump = at }
    }
    func saveSession() {
        guard !preview, !visitor, let t = current, queue.indices.contains(index) else { return }
        let lo = max(0,index-200), hi = min(queue.count,index+300)
        let saved:[String:Any] = ["ids":queue[lo..<hi].map(\.id),"song":t.id,"time":seconds,
                                  "source":source,"account":accountID ?? -1]
        UserDefaults.standard.set(saved,forKey:"brewSession")
    }
    private func restoreSession() {
        guard !preview, !visitor, current == nil, queue.isEmpty,
              let saved = UserDefaults.standard.dictionary(forKey:"brewSession"),
              (saved["account"] as? Int) == (accountID ?? -1),
              let ids = saved["ids"] as? [String], let song = saved["song"] as? String else { return }
        let tracks = ids.compactMap { catalog.lookup[$0] }
        guard let at = tracks.firstIndex(where:{ $0.id == song }) else { return }
        queue = tracks; original = tracks; shuffled = false; index = at; queuedAhead = 0
        source = saved["source"] as? String ?? "Brew"
        let time = max(0,saved["time"] as? Double ?? 0)
        resumeAt = time
        duration = tracks[at].m.duration ?? 0
        seconds = time
        current = tracks[at]
        publish()
    }
    /// entered: you just signed in another way (a passkey), the login is there already
    func refresh(password:String? = nil, username:String? = nil, taste:Bool = false, entered:Bool = false) async {
        if preview { return }
        guard !busy else { return }
        // (1.2) signed out on this iPhone stays signed out, whatever is left over somewhere, until you sign in yourself
        if UserDefaults.standard.bool(forKey:Player.leftKey) {
            guard taste || password != nil || entered else { Player.forgetLogin(); return }
        }
        busy = true
        let mine = session   // (1.2) an answer that comes after you signed out is thrown away: it used to sign you in again
        defer { if mine == session { busy = false } }
        do {
            if taste { _ = try await API.call("/api/taste",[:]) }
            else if let password, let username { _ = try await API.call("/api/login",["username":username,"password":password,"device":"Brew iOS"]) }
            else if let password { _ = try await API.call("/api/enter",["password":password,"device":"Brew iOS"]) }   // accounts from before usernames
            guard mine == session else { return }
            let raw = try await API.call("/api/library?view=phone")
            guard mine == session else { return }
            let data = try JSONDecoder().decode(Library.self,from:raw)
            UserDefaults.standard.removeObject(forKey:Player.leftKey)
            if data.me?.kind == "owner" { try? raw.write(to:Downloads.libraryFile,options:.atomic) }
            else { try? FileManager.default.removeItem(at:Downloads.libraryFile) }
            Downloads.shared.offline = false
            install(data)
            restoreSession()
            Task { await self.sendSavedPlays() }
        } catch {
            // Leaving the screen or letting go of a refresh cancels the request. That is not an error.
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            guard mine == session else { return }
            let expired = (error as NSError).code == 401
            if expired { reset(); if password != nil || taste { message = error.localizedDescription }; return }
            // No internet: open the library Brew kept from last time, so downloads still play.
            // Your own music is on this iPhone: it opens without internet too (sync catches up later).
            if !taste, password == nil, !signedIn, let mine = UserDefaults.standard.dictionary(forKey:"brewOwnAccount"),
               let id = mine["id"] as? Int {
                openOwn(id:id,name:mine["name"] as? String ?? "Brew",username:mine["username"] as? String)
                Downloads.shared.offline = true
                return
            }
            if !taste, password == nil, !signedIn, let raw = try? Data(contentsOf:Downloads.libraryFile),
               let data = try? JSONDecoder().decode(Library.self,from:raw), data.me?.kind == "owner" {
                Downloads.shared.offline = true
                install(data)
                restoreSession()
                return
            }
            if Downloads.shared.offline && signedIn { return }
            message = error.localizedDescription
        }
    }
    private func install(_ data:Library) {
            if data.me?.own == true, let id = data.me?.id {
                testflight = data.me?.testflight
                UserDefaults.standard.set(["id":id,"name":data.me?.name ?? "Brew","username":data.me?.username ?? ""],forKey:"brewOwnAccount")
                // (build 48) a library that is shared with this account: its songs sit next to your own files
                sharedSongs = data.me?.shared == true ? data.tracks.filter { $0.shared == true && !$0.akey.isEmpty } : []
                MyMusic.shared.setShared(sharedSongs.map { (id:$0.id,title:$0.title,artist:$0.artist) })   // (build 49) they can go into your playlists
                openOwn(id:id,name:data.me?.name ?? "Brew",username:data.me?.username)
                if !sharedSongs.isEmpty {
                    var pics = [String:String]()
                    for row in data.artists ?? [] { if let pic = row.avatar, !row.key.isEmpty { pics[row.key] = pic } }
                    artistArt = pics
                    let theirs = Set(sharedSongs.map(\.id))
                    for state in data.state where theirs.contains(state.id) {   // your own likes and plays of those songs
                        if state.last > 0 { recent[state.id] = state.last }
                        if state.plays > 0 { plays[state.id] = state.plays }
                        if state.liked { likes.insert(state.id); likedAt[state.id] = state.likedAt } else { likes.remove(state.id) }
                    }
                }
                MyMusic.shared.cloudOn = data.me?.cloud == true   // (6.9) songs in your cloud join the library
                Task { if await MyMusic.shared.sync(force:true) { self.applyOwn() } }
                return
            }
            UserDefaults.standard.removeObject(forKey:"brewOwnAccount")
            own = false
            username = data.me?.username; testflight = data.me?.testflight
            mobileVideos = Set(data.vm ?? [])
            var pics = [String:String]()
            for row in data.artists ?? [] { if let pic = row.avatar, !row.key.isEmpty { pics[row.key] = pic } }
            artistArt = pics
            installTracks(data.tracks)
            changeCursor = max(changeCursor, data.tracks.compactMap { $0.updated }.max() ?? 0)
            accountID = data.me?.id
            name = data.me?.name ?? "Brew"
            guest = data.me?.kind == "biscuit"
            sample = data.me?.sample == true
            visitor = data.me?.visit == true
            owner = data.me?.kind == "owner"
            var dates = [String:Double](), counts = [String:Int](), hearts = [String:Double]()
            for state in data.state {
                if state.last > 0 { dates[state.id] = state.last }
                counts[state.id] = state.plays
                hearts[state.id] = state.likedAt
            }
            recent = dates; plays = counts; likedAt = hearts
            mixes = inMyOrder(data.playlists)
            likes = Set(data.state.filter(\.liked).map(\.id))
            signedIn = true
            widgetsRecent()
    }
    // 6.0: your own files (MyMusic) as the library. Likes, plays and playlists come from your synced marks.
    private func openOwn(id:Int,name:String,username:String?) {
        own = true; owner = false; guest = false; sample = false; visitor = false
        accountID = id; self.name = name; self.username = (username ?? "").isEmpty ? nil : username
        artistArt = [:]; mobileVideos = []
        MyMusic.shared.open(id)
        applyOwn()
        signedIn = true
        widgetsRecent()
    }
    // (6.9) this account has songs in its cloud (they stream, and can be downloaded)
    var hasCloud:Bool { own && MyMusic.shared.cloudCount > 0 }
    private var sharedSongs = [Song]()
    /// (build 48) a new order for an album of your own files: saved as track numbers on this iPhone
    func reorderAlbum(_ ids:[String]) {
        guard own else { return }
        MyMusic.shared.setOrder(ids)
        installTracks(MyMusic.shared.songs + sharedSongs)
        applyOwn()
    }
    func applyOwn(changed:Bool = false) {
        guard own else { return }
        let mine = MyMusic.shared
        let fresh = mine.songs + sharedSongs
        if changed || fresh.map(\.cover) != songs.map(\.cover) || fresh.map(\.id) != songs.map(\.id) || fresh.map(\.hasLyrics) != songs.map(\.hasLyrics)
            || fresh.map({ $0.m.track ?? 0 }) != songs.map({ $0.m.track ?? 0 }) || fresh.map({ $0.m.disc ?? 0 }) != songs.map({ $0.m.disc ?? 0 }) { installTracks(fresh) }   // (build 49) album order from another device
        var dates = [String:Double](), counts = [String:Int](), hearts = [String:Double](), liked = Set<String>()
        for song in songs {
            if song.shared == true {   // (build 48) kept by the account on cukees.com, not with your files
                if let d = recent[song.id] { dates[song.id] = d }
                if let n = plays[song.id] { counts[song.id] = n }
                if likes.contains(song.id) { liked.insert(song.id); hearts[song.id] = likedAt[song.id] ?? 0 }
                continue
            }
            let m = mine.mark(song.id)
            if m.lp > 0 { dates[song.id] = m.lp }
            if m.pc > 0 { counts[song.id] = m.pc }
            if m.lk { liked.insert(song.id); hearts[song.id] = m.la }
        }
        recent = dates; plays = counts; likedAt = hearts; likes = liked
        mixes = inMyOrder(mine.mixes)
    }
    // Home Screen widgets: what's playing and the last songs you heard.
    func widgets() {
        guard !preview else { return }
        WidgetBridge.shared.update(now:current,playing:playing,line:lockLine)
    }
    private func widgetsRecent() {
        guard !preview else { return }
        let ids = recent.keys.sorted { recent[$0,default:0] > recent[$1,default:0] }.prefix(6)
        WidgetBridge.shared.update(recent:ids.compactMap { catalog.lookup[$0] })
    }
    // Plays heard with no internet are kept and sent the next time Brew is online.
    private var playsKey:String { "brewPendingPlays.\(accountID ?? -1).\(sample ? "sample" : "library")" }
    private func savePlay(_ id:String,_ at:Double) {
        guard signedIn, !visitor, accountID != nil else { return }
        var saved = UserDefaults.standard.array(forKey:playsKey) as? [[Any]] ?? []
        saved.append([id,at])
        UserDefaults.standard.set(Array(saved.suffix(500)),forKey:playsKey)
    }
    private func sendSavedPlays() async {
        guard signedIn, !visitor, !own, accountID != nil else { return }
        let expected = session
        guard let saved = UserDefaults.standard.array(forKey:playsKey) as? [[Any]], !saved.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey:playsKey)
        for row in saved {
            guard expected == session else { return }
            guard row.count == 2, let id = row[0] as? String, let at = row[1] as? Double else { continue }
            if (try? await API.call("/api/play",["id":id,"at":at])) == nil, expected == session { savePlay(id,at) }
        }
    }
    func reset() {
        if Together.shared.id != nil { Together.shared.leave() } // (6.10) signing out also leaves a listening session (its timer and its copies went on)
        relay.reset()
        BrewSocial.shared.signedOut()
        PhoneSearch.shared.clear(); CoverStore.shared.drop()   // (1.0.1) nothing of this account stays in the iPhone's search
        sample = false; visitor = false; guest = false; owner = false; artistArt = [:]; sharedSongs = []; MyMusic.shared.setShared([])
        try? FileManager.default.removeItem(at:Downloads.libraryFile)
        WidgetBridge.shared.clear()
        UserDefaults.standard.removeObject(forKey:"brewSession")
        resumeAt = 0; Downloads.shared.offline = false; Downloads.shared.cancelAll()
        stopBlend()
        liveLines = []; liveSong = nil; liveFetch?.cancel(); lockLine = nil
        sleepTimer(nil); accountID = nil
        if own { Downloads.shared.removeCloud() }   // (6.9) cloud songs belong to the account that signed out
        own = false; username = nil; testflight = nil
        MyMusic.shared.close(); UserDefaults.standard.removeObject(forKey:"brewOwnAccount")
        session = UUID(); busy = false; changeCursor = 0; showLyrics = false; route = nil
        signedIn = false
        mobileVideos.removeAll()
        audio.pause(); audio.removeAllItems(); items.removeAll(); playingItem = nil
        repeatMode = 0; audio.actionAtItemEnd = .advance; speed = 1; audio.defaultRate = 1
        playing = false; seconds = 0; duration = 0; index = 0
        original = []; shuffled = false; recent = [:]; plays = [:]; likedAt = [:]; jump = 0
        current = nil; queue = []; songs = []; mixes = []; likes = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }
    /// (1.2) Signing out happens here and now, in one go, with nothing to wait for: also with no internet, also while a refresh is
    /// running. What is still on its way is stopped, every login is taken off this iPhone, and a note stays that you signed out,
    /// so nothing can sign you in again until you do. cukees.com is told afterwards (again at the next start if that fails).
    func signOut() {
        if preview { reset(); preview = false; return }
        let store = HTTPCookieStorage.shared, tokens = (store.cookies ?? []).filter { $0.name == "brew_s" && !$0.value.isEmpty }.map(\.value)
        UserDefaults.standard.set(true,forKey:Player.leftKey)
        Player.forgetLogin()
        reset()
        for t in tokens { SignedOut.add(t) }
        URLSession.shared.getAllTasks { all in
            all.forEach { $0.cancel() }
            Task { @MainActor in
                Player.forgetLogin()   // an answer that came in just now may have brought the login back
                await SignedOut.flush()
            }
        }
    }
    static let leftKey = "brewLeft"
    private static func forgetLogin() {
        for c in HTTPCookieStorage.shared.cookies ?? [] { HTTPCookieStorage.shared.deleteCookie(c) }
        URLCache.shared.removeAllCachedResponses()
    }
    func like(_ song:Song) async {
        if song.id.hasPrefix("tog:") { return } // (build 33) the host's copy isn't in your library
        let id = song.id, on = !likes.contains(song.id), owner = session
        guard pending.insert(id).inserted else { return }
        defer { pending.remove(id) }
        do {
            if own && MyMusic.shared.fp(of:id) != nil { MyMusic.shared.like(id,on) }   // (6.9) also songs in your cloud
            else if !preview { _ = try await API.call("/api/like",["id":id,"on":on]) }
            guard session == owner else { return }
            if on { celebration += 1; sound("pop"); likes.insert(id); likedAt[id] = Date().timeIntervalSince1970 * 1000 } else { likes.remove(id) }
        } catch { message = error.localizedDescription }
    }
    /// (build 32) While you listen to someone else's session, the host picks, pauses and skips. Brew itself still can
    /// (`driven`), when it follows the host.
    var driven = false
    /// (build 46) how long the last jump took to land; a session jump aims that much ahead
    var seekTook = 0.0
    func hostControls() -> Bool {
        if driven { return false }
        let t = Together.shared
        guard t.id != nil && !t.host else { return false }
        note("The host controls the music while you listen together.") // (build 46) was set without the timer that takes notes away: it stayed, even after leaving
        return true
    }
    func drive(_ work:() -> Void) { driven = true; work(); driven = false }
    /// (build 33) asked to play, but no sound comes yet (still loading)
    var waiting:Bool { audio.timeControlStatus != .playing }
    /// (build 33) the Friends screen, opened from anywhere (one sheet at the top of the app, so it always opens)
    @Published var friendsOpen = false
    @Published var sessionOpen = false
    @Published var library:LibrarySheet? // (1.2)
    /// (build 39) "Copy from computer" is shown from the top of the app, so it stays open whatever the page under it does
    @Published var recapOpen = false // (build 44) the recap opens from one place (Shelf), whoever asks
    @Published var wifiOpen = false
    func begin(_ tracks:[Song], at i:Int, from label:String, shuffle:Bool = false, position:Double = 0) {
        guard tracks.indices.contains(i) else { return }
        if hostControls() { return }
        source = label
        shuffled = shuffle
        original = tracks
        start(shuffle ? tracks.shuffled() : tracks, at:i)
        jump = max(0,position)
    }
    func changeSpeed(_ value:Float) {
        stopBlend()
        speed = value
        audio.defaultRate = value
        if audio.rate > 0 { audio.rate = value }
        publish()
    }
    func changeShuffle() {
        guard let t = current else { return }
        shuffled.toggle()
        if shuffled {
            original = queue
            let keep = min(queue.count, index + 1 + queuedAhead)   // (build 47) what you queued stays next, unshuffled
            queue = Array(queue.prefix(keep)) + queue.dropFirst(keep).shuffled()
        } else {
            queue = original.map { catalog.lookup[$0.id] ?? $0 }
            index = queue.firstIndex(where: { $0.id == t.id }) ?? 0
            queuedAhead = 0
        }
        reloadUpcoming()
    }
    func reloadUpcoming() {
        stopBlend()
        guard let item = audio.currentItem else { return }
        for other in audio.items().dropFirst() { audio.remove(other) }
        items = [ObjectIdentifier(item):index]
        fill()
    }
    func playNext(_ song:Song) {
        guard audio.currentItem != nil else { begin([song],at:0,from:"Queue"); return }
        queue.insert(song, at:index+1)
        if !shuffled { original = queue } else if let i = original.firstIndex(where: { $0.id == current?.id }) { original.insert(song,at:i+1) }
        queuedAhead += 1
        reloadUpcoming()
    }
    /// (1.2) the song most people in the session want: right after this one, in place of the last winner
    /// says whether the song was waiting in the queue anyway: then it must not be thrown out when another one wins
    @discardableResult func putNext(_ s:Song,insteadOf old:String?) -> Bool {
        guard audio.currentItem != nil, index < queue.count else { return false }
        var ahead = Array(queue.dropFirst(index + 1))
        if let old, ahead.first?.id == old { ahead.removeFirst() }
        let i = ahead.firstIndex(where:{ $0.id == s.id }); if let i { ahead.remove(at:i) }
        queue = Array(queue.prefix(index + 1)) + [s] + ahead
        if !shuffled { original = queue }
        reloadUpcoming(); return i != nil
    }
    func editUpcoming(_ i:Int,moveTo target:Int?) {
        guard i > index, queue.indices.contains(i) else { return }
        if let target, target <= index || !queue.indices.contains(target) { return }
        var updated = queue
        let moved = updated.remove(at:i)
        if let target { updated.insert(moved,at:target) }
        queue = updated
        // A manual edit establishes the new queue order.
        original = updated
        shuffled = false
        queuedAhead = 0
        reloadUpcoming()
    }
    func clearUpcoming() {
        guard queue.count > index+1 else { return }
        queue = Array(queue.prefix(index+1))
        original = queue
        shuffled = false
        queuedAhead = 0
        reloadUpcoming()
    }
    func cycleRepeat() {
        stopBlend()
        repeatMode = (repeatMode+1)%3
        audio.actionAtItemEnd = sleepAfterSong ? .pause : .advance
        reloadUpcoming() // (1.1) what comes next is prepared ahead, so there is no gap
    }
    func start(_ tracks:[Song], at i:Int) {
        stopBlend()
        guard tracks.indices.contains(i) else { return }
        resumeAt = 0
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback)
            try s.setActive(true)
        } catch { message = error.localizedDescription; return }
        let reuseNext = i == index+1 && tracks.indices.contains(i) && queue.indices.contains(i)
            && tracks[i].id == queue[i].id && queuedNext == i
        skipDirection = i >= index ? 1 : -1
        if reuseNext {
            audio.advanceToNextItem()
            index = i; queue = tracks; current = tracks[i]
            seconds = 0; duration = 0; jump = 0; heard = 0; lastTime = 0; counted = false; playingItem = audio.currentItem
            reloadUpcoming(); BrewSounds.shared.stop(); audio.play(); publish()
            return
        }
        audio.pause(); audio.removeAllItems(); items.removeAll()
        jump = 0; heard = 0; lastTime = 0; counted = false
        queue = tracks; index = i; current = tracks[i]; seconds = 0; duration = 0
        fill(); playingItem = audio.currentItem; BrewSounds.shared.stop(); audio.play(); publish()
    }
    /// The song that plays right now. (1.1) A song can follow itself (repeat), so the place in the queue alone doesn't tell.
    private var playingItem:AVPlayerItem?
    /// which place in the queue is prepared right after the song that plays
    private var queuedNext:Int? { audio.items().dropFirst().first.flatMap { items[ObjectIdentifier($0)] } }
    /// what belongs `step` places after the current song: itself when repeating one, the first song again after the last when repeating all
    private func upcoming(_ step:Int) -> Int? {
        if step == 0 { return queue.indices.contains(index) ? index : nil }
        if repeatMode == 1 { return step == 1 && queue.indices.contains(index) ? index : nil }
        let i = index + step
        if i < queue.count { return i }
        return repeatMode == 2 && !queue.isEmpty ? i % queue.count : nil
    }
    func fill() {
        let cookies = HTTPCookieStorage.shared.cookies(for:API.root) ?? []
        while audio.items().count < 3, let i = upcoming(audio.items().count) {
            let step = audio.items().count
            let url: URL
            if preview {
                guard let sample = Bundle.main.url(forResource: "Preview", withExtension: "wav") else {
                    message = "Run the preview setup to generate the sample audio."
                    return
                }
                url = sample
            } else {
                url = API.root.appendingPathComponent("m/" + queue[i].akey)
            }
            let asset:AVURLAsset
            var onPhone:URL?
            if let temp = TempSongs.audio[queue[i].id] {
                // (build 32) the host's shared copy: fetched early (a file here) or streamed from cukees.com (signed link)
                var options:[String:Any] = [AVURLAssetPreferPreciseDurationAndTimingKey:temp.isFileURL]
                if let mime = TempSongs.mime[queue[i].id] { options[AVURLAssetOverrideMIMETypeKey] = mime }
                asset = AVURLAsset(url:temp,options:options)
            } else if !preview, let mine = MyMusic.shared.file(queue[i].id) {
                // Your own music file on this iPhone.
                // (build 32) measured, not estimated: some MP3s (varying bitrate, no table of contents) were shown at
                // double their length, and the next song's sound played under the old title. Cheap for files on the phone.
                onPhone = mine
                asset = AVURLAsset(url:mine,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true])
            } else if !preview, let local = Downloads.shared.file(queue[i].id) {
                // Downloaded: play the file on the iPhone (works with no internet).
                var options:[String:Any] = [AVURLAssetPreferPreciseDurationAndTimingKey:true] // (build 32) measured length, see above
                if let mime = local.mime, mime.hasPrefix("audio/") { options[AVURLAssetOverrideMIMETypeKey] = mime }
                asset = AVURLAsset(url:local.url,options:options); onPhone = local.url
            } else {
                asset = AVURLAsset(url:url,options:[AVURLAssetHTTPCookiesKey:cookies])
            }
            let item = AVPlayerItem(asset:asset)
            // Leave buffering to AVQueuePlayer and prepare the next asset while playing.
            item.preferredForwardBufferDuration = 0
            if step == 1 {
                Task { [weak item] in
                    guard let asset = item?.asset else { return }
                    _ = try? await asset.load(.isPlayable)
                }
            }
            items[ObjectIdentifier(item)] = i
            // (1.2) silence at the end of this song and at the start of the next one isn't a gap any more
            if let onPhone, Together.shared.id == nil, game == nil { Edges.shared.fit(item,queue[i].id,onPhone,next:step > 0) }
            if LiveTap.on || BrewSound.active { LiveTap.attach(item,song:queue[i].id) } // (build 27) hosting with live sound: friends hear this song too
            audio.insert(item,after:audio.items().last)
            guard audio.items().count > step else { return } // it wasn't taken: don't try forever
        }
    }
    func syncItem() {
        LiveTap.setCurrent(audio.currentItem) // (build 27) the song that plays is the one friends hear live
        guard let item = audio.currentItem, let i = items[ObjectIdentifier(item)] else {
            stopBlend(); playing = false; publish(); return
        }

        let queued = Set(audio.items().map { ObjectIdentifier($0) })
        items = items.filter { queued.contains($0.key) }
        let again = index == i && playingItem != nil && playingItem !== item // (1.1) the same song from the top
        playingItem = item
        if index != i || again { stopBlend(); heard = 0; lastTime = 0; counted = false; jump = 0 }
        if again { seconds = 0; Together.shared.hostNow(flush:true) }
        guard queue.indices.contains(i) else { return }
        if index != i || current?.id != queue[i].id {
            skipDirection = i >= index ? 1 : -1
            index = i; current = queue[i]; seconds = 0; duration = 0
        }
        readQuality(item,song:queue[i])
        fill(); publish()
    }
    private func readQuality(_ item:AVPlayerItem,song:Song) {
        if quality?.id == song.id { return }
        qualityTask?.cancel()
        if let known = qualities[song.id] { quality = known; return }
        quality = nil
        let file = (item.asset as? AVURLAsset).flatMap { $0.url.isFileURL ? $0.url : nil }
        qualityTask = Task { [weak self] in
            guard let q = await FileQuality.read(item.asset,id:song.id,file:file), !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.qualities[song.id] = q
                if self.current?.id == song.id { self.quality = q }
            }
        }
    }
    func tick() {
        let active = audio.currentItem != nil && audio.rate > 0
        if playing != active { playing = active; publish() }
        guard let item = audio.currentItem else { liveUpdate(); BrewSocial.shared.observe(self,heard:nil); return }
        if item.status == .failed {
            let error = item.error?.localizedDescription ?? "Couldn't play this track."
            stopBlend(); audio.removeAllItems(); message = error; return
        }
        guard items[ObjectIdentifier(item)] == index else { return }
        let time = item.currentTime().seconds
        if Date() < seekUntil && abs(time - seekTarget) > 0.75 {
            // Still jumping: the old position isn't news.
        } else if time.isFinite {
            let delta = time - lastTime
            if active && delta > 0 && delta < 1.5 { heard += delta }
            lastTime = time; seconds = max(0,time)
        }
        var length = item.duration.seconds
        // (build 32) a streamed MP3's length can still be an estimate (double, for some files): the song's own length
        // from its tags wins when they disagree by more than a quarter, and the song ends there
        if let known = current?.m.duration, known > 20, length.isFinite, length > known * 1.25 {
            length = known
            if time.isFinite && time > known + 1.5 && active && !Together.shared.following { endOfSong(); return }
        }
        if length.isFinite && length > 0 && duration != length { duration = length; publish() }
        if jump > 0 && duration > 0 { let t = jump; jump = 0; seek(t); return }
        liveUpdate()
        if !counted, duration > 0, heard >= min(30,duration / 2), let id = current?.id {
            counted = true
            let now = Date().timeIntervalSince1970 * 1000
            recent[id] = now; plays[id,default:0] += 1
            widgetsRecent()
            if own && MyMusic.shared.fp(of:id) != nil { MyMusic.shared.played(id,at:now) }
            else if !preview && !visitor {
                let expected = session
                Task {
                    guard self.session == expected else { return }
                    if (try? await API.call("/api/play",["id":id,"at":now])) == nil, self.session == expected { self.savePlay(id,now) }
                }
            }
        }
        BrewSocial.shared.observe(self,heard:heard)
        if active { prepareBlend() }
        else if outgoing != nil || incoming != nil { stopBlend() }
    }

    // Prepare a separate muted item from the queued asset. Keep the original queue
    // untouched until playback on the new player has actually advanced.
    // Off by default: the queue player hands over to the next song with no gap and no overlap.
    @Published var crossfade = UserDefaults.standard.object(forKey:"brewCrossfade") as? Int ?? 0 {
        didSet {
            UserDefaults.standard.set(crossfade,forKey:"brewCrossfade")
            stopBlend()
        }
    }
    private var incoming:AVQueuePlayer?
    private weak var preparedFor:AVPlayerItem?
    private var outgoing:AVQueuePlayer?
    private var fadeTask:Task<Void,Never>?
    private func stopBlend() {
        fadeTask?.cancel()
        fadeTask = nil
        incoming?.pause()
        incoming = nil
        preparedFor = nil
        outgoing?.pause()
        outgoing = nil
        audio.volume = 1
    }
    private func prepareBlend() {
        guard outgoing == nil else { return }
        let ends = audio.currentItem.map { $0.forwardPlaybackEndTime.seconds } ?? .nan, soundEnd = ends.isFinite && ends > 0 ? min(ends,duration) : duration // (1.2) fades over the sound, not over silence
        let remaining = soundEnd-lyricTime
        let length = Double(crossfade)
        guard audio.timeControlStatus == .playing, length > 0, speed == 1, repeatMode != 1, game == nil, !sleepAfterSong, duration > max(10,length*2),
              remaining > 0.12, remaining <= length+20, !audio.isExternalPlaybackActive,
              queue.indices.contains(index+1), let next = audio.items().dropFirst().first,
              items[ObjectIdentifier(next)] == index+1 else {
            if incoming != nil { stopBlend() }
            return
        }
        if preparedFor !== next {
            stopBlend()
            let copy = AVPlayerItem(asset:next.asset)
            copy.forwardPlaybackEndTime = next.forwardPlaybackEndTime
            let from = next.currentTime()
            if from.seconds > 0.1 { copy.seek(to:from,toleranceBefore:.zero,toleranceAfter:.zero,completionHandler:nil) }
            if LiveTap.on || BrewSound.active { LiveTap.attach(copy,song:queue[index+1].id) }
            let candidate = AVQueuePlayer(items:[copy])
            candidate.volume = 0
            candidate.automaticallyWaitsToMinimizeStalling = false
            incoming = candidate
            preparedFor = next
        }
        guard remaining <= length, let candidate = incoming,
              candidate.currentItem?.status == .readyToPlay,
              candidate.rate > 0 || candidate.currentItem?.isPlaybackLikelyToKeepUp == true else { return }
        if candidate.rate == 0 {
            candidate.play()
            Task { [weak self,weak candidate] in
                for _ in 0..<9 {
                    try? await Task.sleep(for:.milliseconds(10))
                    guard let self, let candidate, self.incoming === candidate,
                          self.audio.timeControlStatus == .playing, candidate.rate > 0 else { return }
                    if candidate.timeControlStatus == .playing {
                        self.prepareBlend()
                        return
                    }
                }
            }
            return
        }
        guard candidate.timeControlStatus == .playing, let item = candidate.currentItem,
              candidate.currentTime().seconds > 0 else { return }

        let old = audio
        observer?.invalidate()
        if let clock { old.removeTimeObserver(clock) }
        old.actionAtItemEnd = .pause
        for unused in old.items().dropFirst() { old.remove(unused) }
        outgoing = old
        incoming = nil
        preparedFor = nil
        audio = candidate
        audio.automaticallyWaitsToMinimizeStalling = true
        LiveTap.setCurrent(item); playingItem = item
        items = [ObjectIdentifier(item):index+1]
        index += 1
        current = queue[index]
        seconds = 0; duration = 0; jump = 0; heard = 0; lastTime = 0; counted = false
        observeAudio()
        fill()
        publish()
        let started = ProcessInfo.processInfo.systemUptime
        fadeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let old = self.outgoing else { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                let mix = min(1,elapsed/remaining)
                self.audio.volume = Float(sin(mix * .pi / 2))
                old.volume = Float(cos(mix * .pi / 2))
                if mix >= 1 || self.audio.rate == 0 { self.stopBlend(); return }
                do { try await Task.sleep(for:.milliseconds(20)) } catch { return }
            }
        }
    }
    private func loadBeat(_ song:Song) {
        beatFetch?.cancel()
        beatMap = []
        if beatReady { beatReady = false }
        guard !preview else { return }
        let id = song.id
        beatFetch = Task { [weak self] in
            var data = Downloads.shared.localBass(id)
            if data == nil && !MyMusic.isLocal(id) && !BrewFiles.isCloud(id) { data = try? await API.call("/api/bass/" + id) }
            guard let data, !Task.isCancelled,
                  let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let text = json["d"] as? String, let raw = Data(base64Encoded:text) else { return }
            let map = [UInt8](raw)
            guard let self, self.current?.id == id else { return }
            self.beatMap = map
            self.beatReady = !map.isEmpty
        }
    }
    // Lyrics on the Lock Screen: the timed lines of the playing song, fetched once per song.
    private func loadLiveLyrics(_ song:Song) {
        liveFetch?.cancel()
        liveLines = []
        lockLine = nil
        liveSong = song.id
        guard !preview, song.hasLyrics == true else { return }
        let id = song.id
        liveFetch = Task { [weak self] in
            var fetched:Data? = TempSongs.lyrics[id]
            if fetched == nil { fetched = MyMusic.isLocal(id) ? MyMusic.lyrics(id) : try? await API.call(API.lyricsPath(id)) }
            if fetched == nil { fetched = Downloads.localLyrics(id) }
            guard let data = fetched,
                  let model = (try? JSONDecoder().decode(Lyrics.self,from:data))?.model,
                  model.synced == true, !Task.isCancelled else { return }
            let lines = LockLines.make(model.lines)   // (1.2) long lines in pieces that fit
            guard let self, self.liveSong == id else { return }
            self.liveLines = lines
            self.liveUpdate()
        }
    }
    // Lyrics on the Lock Screen (0.7): iOS doesn't let a music app update a Live Activity from the
    // background, but it does let it update its own "Now Playing" card. So while a timed line is sung,
    // that card shows the line big (as the title) and "song · artist" under it. It works locked, in
    // Control Center, in the car and on the Apple Watch.
    private(set) var lockLine:String?
    func liveUpdate() {
        guard !preview, !visitor, let t = current else { return }
        var line:String?
        if UserDefaults.standard.object(forKey:"lockLyrics") as? Bool ?? true {
            let offset = (t.m.lyricsOffset ?? 0) + UserDefaults.standard.double(forKey:"lyric-offset-"+t.id)
            let time = seconds - offset + 0.15
            if let i = liveLines.lastIndex(where:{ $0.start <= time }), liveLines[i].text != "♪" {
                line = liveLines[i].text
            }
        }
        if line != lockLine {
            lockLine = line
            publish()
        }
    }
    func publish() {
        guard let t = current else { return }
        let sung = lockLine.map { ($0, t.title + " · " + t.artist) }
        var info:[String:Any] = [
            MPMediaItemPropertyTitle:sung?.0 ?? t.title, MPMediaItemPropertyArtist:sung?.1 ?? t.artist,
            MPMediaItemPropertyPlaybackDuration:duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime:seconds,
            MPNowPlayingInfoPropertyPlaybackRate:audio.rate]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        if let album = t.m.album { info[MPMediaItemPropertyAlbumTitle] = album }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        BrewSocial.shared.observe(self,heard:nil)
    }
    func seek(_ time:Double) {
        if hostControls() { return }
        stopBlend()
        guard time.isFinite else { return }
        let target = max(0, duration > 0 ? min(time, duration) : time)
        seconds = target
        lastTime = target
        if audio.currentItem == nil { resumeAt = target }
        // Until the jump lands, keep showing where you let go (no snapping back to the old spot).
        seekTarget = target
        seekUntil = Date().addingTimeInterval(2)
        let began = Date()
        audio.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero) { [weak self] _ in
            Task { @MainActor in self?.seekUntil = .distantPast; self?.seekTook = min(2,max(0,Date().timeIntervalSince(began))) }
        }
        publish()
        Together.shared.hostNow(flush:true) // (build 35)
    }
    let relay = PlaybackRelay()
    /// (build 39) The host's copy belongs to the listening session. When the session ends (the host stops it, you
    /// leave, it runs out), the song leaves this iPhone's player completely: it can't be played, shown or resumed.
    func dropSessionCopy() {
        let mine = { (id:String) in id.hasPrefix("tog:") }
        recent = recent.filter { !mine($0.key) }; plays = plays.filter { !mine($0.key) }
        guard current.map({ mine($0.id) }) == true || queue.contains(where:{ mine($0.id) }) else { return }
        stopBlend()
        audio.pause(); audio.removeAllItems(); items.removeAll(); playingItem = nil
        playing = false; seconds = 0; duration = 0; index = 0; jump = 0; heard = 0; lastTime = 0; counted = false
        current = nil; queue = []; original = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        UserDefaults.standard.removeObject(forKey:"brewSession")
        publish()
    }
    func pauseForHandoff() {
        stopBlend()
        audio.pause()
        playing = false
        publish()
    }
    func toggle() {
        if hostControls() { return }
        stopBlend()
        if audio.currentItem == nil { startFromSaved() }
        else if audio.rate > 0 { audio.pause() } else { BrewSounds.shared.stop(); audio.play() }
        playing = audio.rate > 0; publish()
        Together.shared.hostNow(flush:!playing) // (build 35) a pause reaches friends at once, with no sound left over
    }
    /// (build 32) the end of a song whose file claims to be longer than it is: on to the next one, like a normal end
    private func endOfSong() {
        if repeatMode == 1 { seek(0); return }
        if index+1 < queue.count || repeatMode == 2 { driven = true; next(); driven = false } else { audio.pause(); playing = false; publish() }
    }
    func next() {
        if hostControls() { return }
        Haptics.tap(0.6)
        stopBlend()
        if index+1 < queue.count {
            if queuedNext == index+1 { audio.advanceToNextItem(); syncItem(); BrewSounds.shared.stop(); audio.play() }
            else { start(queue,at:index+1) }
        } else if repeatMode == 2 { start(queue,at:0) }
    }
    func previous() {
        if hostControls() { return }
        Haptics.tap(0.6)
        stopBlend()
        if seconds > 3 || index == 0 { seek(0) }
        else { start(queue,at:index-1) }
    }
    /// "Add to queue" and the swipe. (build 47) The song plays next: after the one playing and after anything queued
    /// before it, ahead of the rest of the album or playlist. It used to go to the very end, so on a long album it
    /// seemed that queueing did nothing.
    func append(_ t:Song) {
        guard audio.currentItem != nil else { begin([t],at:0,from:"Queue"); return }
        let ahead = queuedAhead
        queue.insert(t, at:min(queue.count, index + 1 + ahead))
        if !shuffled { original = queue }
        else if let i = original.firstIndex(where: { $0.id == current?.id }) { original.insert(t, at:min(original.count, i + 1 + ahead)) }
        else { original.append(t) }
        queuedAhead = ahead + 1
        reloadUpcoming()
    }
}

@MainActor final class PlaybackProgress: ObservableObject { @Published var time = 0.0 }

extension Player {
    /// (build 32) returns the new playlist; no longer silently does nothing while something else is busy
    @discardableResult func createPlaylist(_ text:String, including tracks:[String] = []) async -> Mix? {
        let title = String(text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120))
        guard !title.isEmpty else { return nil }
        if guest || sample { note("Sign in with your own account to make playlists."); return nil }
        do {
            let mix:Mix
            if preview { mix = Mix(id:UUID().uuidString,name:title,ids:tracks) }
            else if own { mix = MyMusic.shared.newList(title,ids:tracks) }
            else {
                let data = try await API.call("/api/playlists",["name":title,"ids":tracks])
                mix = try JSONDecoder().decode(Mix.self,from:data)
            }
            mixes.append(mix)
            Haptics.tap()
            return mix
        } catch { message = error.localizedDescription; return nil }
    }
    /// (build 32) rename a playlist or change its songs
    func editPlaylist(_ id:String,name:String? = nil,ids:[String]? = nil) async {
        guard let i = mixes.firstIndex(where:{ $0.id == id }) else { return }
        let old = mixes[i]
        var new = Mix(id:id,name:name ?? old.name,ids:ids ?? old.ids,cover:old.cover)
        new.coverId = old.coverId
        mixes[i] = new
        if preview { return }
        if own { MyMusic.shared.updateList(id,name:name,ids:ids); return }
        var body = [String:Any]()
        if let name { body["name"] = name }
        if let ids { body["ids"] = ids }
        do { _ = try await API.call("/api/playlists/" + id,body,method:"PUT") }
        catch { if let j = mixes.firstIndex(where:{ $0.id == id }) { mixes[j] = old }; message = error.localizedDescription }
    }
    func addToPlaylist(_ id:String,_ songs:[String]) async {
        guard let mix = mixes.first(where:{ $0.id == id }) else { return }
        let fresh = songs.filter { !mix.ids.contains($0) }
        guard !fresh.isEmpty else { note("Already in \u{201C}\(mix.name)\u{201D}"); return }
        await editPlaylist(id,ids:mix.ids + fresh)
        note("Added to \u{201C}\(mix.name)\u{201D}")
    }
    func removeFromPlaylist(_ id:String,_ song:String) async {
        guard let mix = mixes.first(where:{ $0.id == id }) else { return }
        await editPlaylist(id,ids:mix.ids.filter { $0 != song })
    }
    func deletePlaylist(_ id:String) async {
        guard let i = mixes.firstIndex(where:{ $0.id == id }) else { return }
        let old = mixes.remove(at:i)
        PhonePictures.shared.remove("mix:" + id)
        if preview { return }
        if own { MyMusic.shared.deleteList(id); return }
        do { _ = try await API.call("/api/playlists/" + id,method:"DELETE") }
        catch { mixes.insert(old,at:min(i,mixes.count)); message = error.localizedDescription }
    }
}

/// (1.0.1) Logins that were left on this iPhone but not yet ended on cukees.com. Kept in the Keychain, only until it's done.
enum SignedOut {
    private static let key = "brewSignedOut"
    static func add(_ token:String) {
        var all = list(); if !all.contains(token) { all.append(token) }
        BrewKeychain.set(all.suffix(5).joined(separator:"\n"),for:key)
    }
    private static func list() -> [String] { (BrewKeychain.get(key) ?? "").split(separator:"\n").map(String.init) }
    static func flush() async {
        var left = [String]()
        for token in list() {
            var req = URLRequest(url:URL(string:"/api/logout",relativeTo:API.root)!.absoluteURL)
            req.httpMethod = "POST"; req.httpShouldHandleCookies = false; req.timeoutInterval = 15
            req.setValue("1",forHTTPHeaderField:"X-Brew"); req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.setValue("brew_s=" + token,forHTTPHeaderField:"Cookie"); req.httpBody = Data("{}".utf8)
            let status = ((try? await URLSession.shared.data(for:req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            if !((200...299).contains(status) || status == 401) { left.append(token) }   // 401 = already ended
        }
        BrewKeychain.set(left.joined(separator:"\n"),for:key)
    }
}
