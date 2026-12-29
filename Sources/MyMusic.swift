import Foundation
import JavaScriptCore
import AVFoundation
import UIKit
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

// 6.0: Brew is a player for your own music files.
// Accounts without access to cookie's library keep their songs on this iPhone (copied in from the Files app).
// Only text goes through cukees.com (/api/local): likes, plays, playlists and lyric files. Never the audio.
// A song is matched across devices by its title + artist ("fingerprint"), worked out exactly like Brew on the PC.
@MainActor final class MyMusic: ObservableObject {
    static let shared = MyMusic()

    struct Item: Codable {
        var id: String          // "f:<uuid>"
        var file: String        // file name in Brew Music/files
        var origin: String      // the file's own name, for matching lyric files
        var title: String
        var artist: String
        var album: String
        var duration: Double
        var cover: String?      // "l_<uuid>", saved in Brew Music/covers
        var added: Double
        var bytes: Int64
        var lyrics: Bool        // a lyric file is on this iPhone
        var lyricsSent: Bool    // …and has gone to your account
        var fp: String
        var sha: String? = nil  // (6.3) SHA-256 of the file: the same bytes are the same song, whatever the file is called
        // (build 47) the song's place on its album, from the file's tags (or a number at the start of the file name).
        // nil = not looked up yet (songs added before build 47), 0 = looked up, the file doesn't say
        var track: Int? = nil
        var disc: Int? = nil
        // (build 49) when someone put this album in their own order (on this iPhone or another device), ms. nil = never:
        // the numbers come from the file. The newest order wins on every device (account fields tn, dn, ta).
        var orderAt: Double? = nil
    }
    // (6.9) A song in your private cloud (sent up from Brew on your computer). It streams, and can be downloaded.
    struct CloudSong: Codable, Equatable {
        var fp: String          // "t:<16 letters>", the same fingerprint as the song has on your computer
        var title: String
        var artist: String
        var album: String
        var albumArtist: String
        var genre: String
        var year: String
        var track: Int
        var disc: Int
        var duration: Double
        var cover: Bool
        var bytes: Int64
        var added: Double
    }
    struct CloudRoom: Codable, Equatable { var used: Int64 = 0; var limit: Int64 = 0; var running = false; var ending = false; var until = 0.0 }
    struct Mark: Codable { var lk = false; var la = 0.0; var pc = 0; var lp = 0.0 }
    struct PlaylistEntry: Codable { var id: String; var name: String; var fps: [String]; var at: Double; var made: Double }
    struct Saved: Codable {
        var items = [Item]()
        var marks = [String:Mark]()       // by fingerprint
        var lists = [PlaylistEntry]()
        var gone = [String:Double]()      // deleted playlists (id → when), until the delete has been sent
        var dirty = Set<String>()         // what still has to go up: "t:…" or "pl:<id>"
        var remote = [String:String]()    // the last data the server had for a fingerprint (keeps what other Brews wrote, like offsets)
        var lyr = Set<String>()           // fingerprints with a lyric file in your account
        var since = 0.0
        var after = ""
        var art: [String:String]? = nil   // (6.3) fingerprint → the custom cover (picture hash) already shown here. Optional: older saved files decode as before
        var cloud: [CloudSong]? = nil     // (6.9) your cloud songs, kept so downloaded ones still show with no internet
        var manualLyrics: [String:String]? = nil
        var room: CloudRoom? = nil        // (6.9) how full your cloud is
        // (1.2) lyrics changed or removed by hand carry the time it was done (lt on cukees.com, the same as on the computer): the
        // newest wins on every device. All by fingerprint.
        var lyrAt: [String:Double]? = nil
        var lyrGone: Set<String>? = nil    // removed here, still to be told to the account
        var lyrWant: Set<String>? = nil    // newer ones are waiting in the account
        var lyrNo: [String:[String]]? = nil // thrown out: they don't come back from a file (short numbers, LyricFix.sig)
        var artOut: [String:String]? = nil // covers picked on this iPhone, still to go up: fingerprint → cover
    }

    @Published private(set) var saved = Saved()
    @Published private(set) var working = false
    @Published private(set) var importing = ""
    @Published var problem: String?
    @Published private(set) var syncedAt: Date?
    private(set) var account = -1
    private var changeSerial = 0
    private var soonTask: Task<Void,Never>?
    private var lastPull = Date.distantPast
    private(set) var attachedLyrics = Set<URL>()
    // (6.9) set when signing in: the account has cloud songs to show
    var cloudOn = false
    private var lastCloud = Date.distantPast

    // ---------------- where things live (BrewFiles.swift) ----------------
    nonisolated static var folder: URL { BrewFiles.folder }
    nonisolated static func isLocal(_ id:String) -> Bool { BrewFiles.isLocal(id) }
    nonisolated static func coverURL(_ key:String,large:Bool) -> URL? { BrewFiles.coverURL(key,large:large) }
    nonisolated static func lyricsFile(_ id:String) -> URL { BrewFiles.lyricsFile(id) }
    nonisolated static func lyrics(_ id:String) -> Data? { BrewFiles.lyrics(id) }
    nonisolated static func nrm(_ s:String) -> String { BrewFiles.nrm(s) }
    nonisolated static func fingerprint(title:String,artist:String) -> String { BrewFiles.fingerprint(title:title,artist:artist) }
    nonisolated static func parseFileName(_ name:String,knownArtist:String) -> (title:String?,artist:String?) { BrewFiles.parseFileName(name,knownArtist:knownArtist) }
    nonisolated static func lyricModel(_ text:String) -> [String:Any]? { BrewFiles.lyricModel(text) }
    nonisolated static func number(_ v:Any?) -> Double { BrewFiles.number(v) }
    // (build 41) songs added from now on are kept where people can see them: Files → On My iPhone → Brew → Brew Music.
    // Their Item.file is "v/<file name>". Songs added before stay inside Brew (Item.file is a bare name in files/).
    nonisolated static let visibleName = "Brew Music"
    nonisolated static var visible: URL {
        let url = inbox.appendingPathComponent(visibleName,isDirectory:true)
        if !FileManager.default.fileExists(atPath:url.path) {
            try? FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            var values = URLResourceValues(); values.isExcludedFromBackup = !MusicBackup.on
            var marked = url; try? marked.setResourceValues(values)
        }
        return url
    }
    nonisolated static func fileURL(_ file:String) -> URL {
        file.hasPrefix("v/") ? visible.appendingPathComponent(String(file.dropFirst(2))) : folder.appendingPathComponent("files/" + file)
    }
    nonisolated static func freeName(_ origin:String,ext:String) -> String {
        var base = (origin as NSString).deletingPathExtension.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        if base.isEmpty || base.hasPrefix(".") { base = "Song" }
        var name = base + "." + ext, n = 2
        while FileManager.default.fileExists(atPath:visible.appendingPathComponent(name).path) { name = "\(base) \(n).\(ext)"; n += 1 }
        return name
    }
    // A song whose file was renamed in the Files app is found again by its content; one that was deleted there leaves the library.
    func tidyVisible() async -> Int {
        guard account >= 0, !working else { return 0 }
        let fm = FileManager.default
        guard fm.fileExists(atPath:MyMusic.visible.path) else { return 0 }
        var missing = saved.items.filter { $0.file.hasPrefix("v/") && !fm.fileExists(atPath:MyMusic.fileURL($0.file).path) }
        guard !missing.isEmpty else { return 0 }
        let known = Set(saved.items.map(\.file))
        let all = (try? fm.contentsOfDirectory(at:MyMusic.visible,includingPropertiesForKeys:[.fileSizeKey],options:[.skipsHiddenFiles])) ?? []
        for url in all where !known.contains("v/" + url.lastPathComponent) && MyMusic.audioTypes.contains(url.pathExtension.lowercased()) {
            let size = Int64((try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize ?? 0)
            guard missing.contains(where: { $0.bytes == size && $0.sha != nil }), let sha = await MyMusic.sha256(url) else { continue }
            if let m = missing.first(where: { $0.sha == sha }), let i = saved.items.firstIndex(where: { $0.id == m.id }) {
                saved.items[i].file = "v/" + url.lastPathComponent
                missing.removeAll { $0.id == m.id }
            }
        }
        if missing.isEmpty { store() } else { remove(Set(missing.map(\.id))) }
        return missing.count
    }
    var knownVisible: Set<String> { Set(saved.items.compactMap { $0.file.hasPrefix("v/") ? String($0.file.dropFirst(2)) : nil }) }
    private var indexFile: URL { MyMusic.folder.appendingPathComponent("library-\(account).json") }
    func file(_ id:String) -> URL? {
        guard MyMusic.isLocal(id), let item = saved.items.first(where: { $0.id == id }) else { return nil }
        let url = MyMusic.fileURL(item.file)
        return FileManager.default.fileExists(atPath:url.path) ? url : nil
    }
    var count: Int { saved.items.count }
    var bytes: Int64 { saved.items.reduce(0) { $0 + $1.bytes } }
    // (6.9) cloud songs that aren't on this iPhone as a file already (the same song is shown once)
    var cloudSongs: [CloudSong] {
        guard let all = saved.cloud, !all.isEmpty else { return [] }
        let here = Set(saved.items.map(\.fp))
        return all.filter { !here.contains($0.fp) }
    }
    var cloudCount: Int { saved.cloud?.count ?? 0 }
    var room: CloudRoom? { saved.room }

    func open(_ id:Int) {
        guard id != account else { return }
        account = id
        saved = (try? Data(contentsOf:indexFile)).flatMap { try? JSONDecoder().decode(Saved.self,from:$0) } ?? Saved()
        syncedAt = nil; lastPull = .distantPast; lastCloud = .distantPast; problem = nil
        burnOld()   // (1.2) deleted more than 30 days ago
    }
    func close() { soonTask?.cancel(); account = -1; saved = Saved(); syncedAt = nil; cloudOn = false; lastCloud = .distantPast }
    private func store() {
        guard account >= 0, let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to:indexFile,options:.atomic)
    }

    // ---------------- what the player shows ----------------
    var songs: [Song] {
        let files: [Song] = saved.items.map { item -> Song in
            var meta = Song.Meta(title:item.title,artist:item.artist,album:item.album.isEmpty ? nil : item.album,lyricsOffset:nil)
            meta.duration = item.duration > 0 ? item.duration : nil
            if let n = item.track, n > 0 { meta.track = n }   // (build 47) albums play in album order, not by name
            if let n = item.disc, n > 0 { meta.disc = n }
            var song = Song(id:item.id,akey:"",cover:item.cover,m:meta,addedAt:item.added)
            song.hasLyrics = item.lyrics
            return song
        }
        let cloud: [Song] = cloudSongs.compactMap { c -> Song? in
            guard let id = BrewFiles.cloudID(c.fp) else { return nil }
            var meta = Song.Meta(title:c.title,artist:c.artist,album:c.album.isEmpty ? nil : c.album,lyricsOffset:nil)
            meta.albumArtist = c.albumArtist.isEmpty ? nil : c.albumArtist
            meta.genre = c.genre.isEmpty ? nil : c.genre
            meta.year = c.year.isEmpty ? nil : c.year
            meta.track = c.track > 0 ? c.track : nil
            meta.disc = c.disc > 0 ? c.disc : nil
            meta.duration = c.duration > 0 ? c.duration : nil
            let tail = String(id.dropFirst())
            var song = Song(id:id,akey:"p/" + tail,cover:c.cover ? "p-" + tail : nil,m:meta,addedAt:c.added)
            song.hasLyrics = saved.lyr.contains(c.fp)
            return song
        }
        return files + cloud
    }
    private var idsByFp: [String:[String]] {
        var out = [String:[String]]()
        for item in saved.items { out[item.fp,default:[]].append(item.id) }
        for c in cloudSongs { if let id = BrewFiles.cloudID(c.fp) { out[c.fp,default:[]].append(id) } }
        for (id,fp) in sharedIDs.sorted(by:{ $0.key < $1.key }) { out[fp,default:[]].append(id) }   // (build 49) after your own copies
        return out
    }
    /// (build 49) songs of a library shared with this account: id → fingerprint (title + artist, as on the computer).
    /// Only playlists use them; likes and plays of shared songs keep going to cukees.com by the song's id.
    private var sharedIDs = [String:String]()
    func setShared(_ songs:[(id:String,title:String,artist:String)]) {
        var map = [String:String]()
        for s in songs { map[s.id] = MyMusic.fingerprint(title:s.title,artist:s.artist) }
        sharedIDs = map
    }
    /// the fingerprint a playlist stores for a song: your own file or cloud song, else a shared song
    func listFp(of id:String) -> String? { fp(of:id) ?? sharedIDs[id] }
    private func has(fp:String) -> Bool {
        saved.items.contains { $0.fp == fp } || (saved.cloud ?? []).contains { $0.fp == fp }
    }
    var mixes: [Mix] {
        let map = idsByFp
        return saved.lists.map { list in Mix(id:list.id,name:list.name,ids:list.fps.compactMap { map[$0]?.first }) }
    }
    func fp(of id:String) -> String? {
        if let fp = BrewFiles.cloudFingerprint(id) { return (saved.cloud ?? []).contains { $0.fp == fp } ? fp : nil }
        return saved.items.first { $0.id == id }?.fp
    }
    func mark(_ id:String) -> Mark { fp(of:id).flatMap { saved.marks[$0] } ?? Mark() }

    // ---------------- changes made on this iPhone ----------------
    func like(_ id:String,_ on:Bool) {
        guard let fp = fp(of:id) else { return }
        var m = saved.marks[fp] ?? Mark()
        m.lk = on; m.la = MyMusic.now
        saved.marks[fp] = m; saved.dirty.insert(fp); store(); soon()
    }
    func played(_ id:String,at:Double) {
        guard let fp = fp(of:id) else { return }
        var m = saved.marks[fp] ?? Mark()
        m.pc += 1; m.lp = max(m.lp,at)
        saved.marks[fp] = m; saved.dirty.insert(fp); store(); soon()
    }
    /// (build 48) the order you gave an album: track 1, 2, 3… (one disc)
    func setOrder(_ ids:[String]) {
        let at = MyMusic.now
        for (n,id) in ids.enumerated() {
            guard let i = saved.items.firstIndex(where:{ $0.id == id }) else { continue }
            saved.items[i].track = n + 1; saved.items[i].disc = 0; saved.items[i].orderAt = at
            saved.dirty.insert(saved.items[i].fp)   // (build 49) the order goes to your other devices
        }
        store(); soon()
    }
    /// (build 49) an album order made on another device: taken when it is newer than this iPhone's
    private func takeOrder(_ fp:String,_ d:[String:Any]) -> Bool {
        let at = MyMusic.number(d["ta"]), tn = Int(MyMusic.number(d["tn"])), dn = Int(MyMusic.number(d["dn"]))
        guard at > 0, tn > 0 else { return false }
        var changed = false
        for i in saved.items.indices where saved.items[i].fp == fp && (saved.items[i].orderAt ?? 0) < at {
            saved.items[i].track = tn; saved.items[i].disc = max(0,dn); saved.items[i].orderAt = at
            changed = true
        }
        return changed
    }
    func newList(_ name:String,ids:[String]) -> Mix {
        let id = "i" + UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(15).lowercased()
        let fps = ids.compactMap { listFp(of:$0) }
        saved.lists.append(PlaylistEntry(id:id,name:name,fps:fps,at:MyMusic.now,made:MyMusic.now))
        saved.dirty.insert("pl:" + id); store(); soon()
        return Mix(id:id,name:name,ids:ids)
    }
    func updateList(_ id:String,name:String?,ids:[String]?) { // (build 32)
        guard let i = saved.lists.firstIndex(where:{ $0.id == id }) else { return }
        if let name { saved.lists[i].name = name }
        if let ids {
            // (build 49) songs of this playlist that this iPhone can't show (only on the computer, or from a shared library
            // that isn't here right now) were dropped by every change made here. They keep their place now.
            let known = idsByFp
            saved.lists[i].fps = BrewFiles.keepUnseen(ids.compactMap { listFp(of:$0) },old:saved.lists[i].fps) { known[$0] != nil }
        }
        saved.lists[i].at = MyMusic.now
        saved.dirty.insert("pl:" + id); store(); soon()
    }
    func deleteList(_ id:String) {
        if let l = saved.lists.first(where:{ $0.id == id }) { setAsideDeleted(l) }
        saved.lists.removeAll { $0.id == id }
        saved.gone[id] = MyMusic.now
        saved.dirty.insert("pl:" + id); store(); soon()
    }
    // Removes the copy Brew keeps (the original in the Files app is not touched).
    func remove(_ ids:Set<String>) {
        let gone = saved.items.filter { ids.contains($0.id) }
        saved.items.removeAll { ids.contains($0.id) }   // first, so a cover that only these songs shared goes with them
        let kept = setAsideDeleted(gone); for item in gone { wipe(item,keptFor30Days:kept.contains(item.id)) }   // (1.2) Recently deleted
        store()
    }
    /// (1.2) back from Recently deleted (Trash.swift)
    func bringItem(_ item:Item) { var i = item; i.lyricsSent = false; saved.items.append(i); saved.dirty.insert(i.fp); store(); soon() }
    func bringList(_ l:PlaylistEntry) {
        let id = "i" + UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(15).lowercased()
        saved.lists.append(PlaylistEntry(id:id,name:l.name,fps:l.fps,at:MyMusic.now,made:l.made)); saved.dirty.insert("pl:" + id); store(); soon()
    }
    func removeAll() {
        for item in saved.items { wipe(item) }
        saved.items.removeAll(); burnAll()
        store()
    }
    private func wipe(_ item:Item,keptFor30Days kept:Bool = false) {
        let fm = FileManager.default
        try? fm.removeItem(at:MyMusic.fileURL(item.file))
        try? fm.removeItem(at:MyMusic.lyricsFile(item.id))
        try? fm.removeItem(at:MyMusic.lyricsFile(item.id).appendingPathExtension("source"))
        saved.manualLyrics = saved.manualLyrics?.filter { $0.value != item.id }
        if !kept { try? PhoneVideos.shared.unlink(item.id,account) }
        if let key = item.cover, !saved.items.contains(where: { $0.cover == key && $0.id != item.id }) {
            for large in [true,false] { try? fm.removeItem(at:MyMusic.folder.appendingPathComponent("covers/" + Downloads.safe(key) + (large ? ".jpg" : ".t.jpg"))) }
        }
    }

    // ---------------- adding files ----------------
    nonisolated static let audioTypes: Set<String> = LocalUploadServer.audioTypes
    nonisolated static let lyricTypes: Set<String> = LocalUploadServer.lyricTypes.union(["json"])
    static var pickerTypes: [UTType] {
        let base: [UTType] = [.audio,.folder,.plainText,.json,.mpeg4Movie,.quickTimeMovie,.image]
        return base + ["lrc","flac","m4a"].compactMap { UTType(filenameExtension:$0) }
    }
    struct Report { var added = 0, same = 0, failed = 0, lyrics = 0, gone = 0 }

    // urls come from the Files picker: single files and/or folders (looked through, sub-folders too).
    func add(_ urls:[URL]) async -> Report {
        var report = Report()
        guard account >= 0 else { return report }
        // (build 35) a sync that happens to run right now is waited for (before, the files you picked were dropped silently)
        var waited = 0
        while working && waited < 300 { try? await Task.sleep(for:.milliseconds(100)); waited += 1 }
        guard !working else { return report }
        working = true
        defer { working = false; importing = ""; store() }
        var scoped = [URL]()
        for url in urls where url.startAccessingSecurityScopedResource() { scoped.append(url) }
        defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
        var audio = [URL](), lyrics = [URL]()
        for url in urls {
            if (try? url.resourceValues(forKeys:[.isDirectoryKey]))?.isDirectory == true {
                let walk = FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles])
                while let child = walk?.nextObject() as? URL {
                    let ext = child.pathExtension.lowercased()
                    if MyMusic.audioTypes.contains(ext) { audio.append(child) } else if MyMusic.lyricTypes.contains(ext) { lyrics.append(child) }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                if MyMusic.lyricTypes.contains(ext) { lyrics.append(url) } else { audio.append(url) }
            }
        }
        for (n,url) in audio.enumerated() {
            importing = "Adding \(n + 1) of \(audio.count)…"
            switch await addSong(url) {
            case .added: report.added += 1
            case .same: report.same += 1
            case .failed: report.failed += 1
            }
            await Task.yield()
        }
        attachedLyrics = []
        let owner = account
        let ordered = lyrics.filter { $0.pathExtension.lowercased() != "json" } + lyrics.filter { $0.pathExtension.lowercased() == "json" }
        for url in ordered {
            guard account == owner else { return report }
            if await attach(url,owner:owner,byHand:audio.isEmpty && !MyMusic.isInInbox(url)) { report.lyrics += 1; attachedLyrics.insert(url) }
        }
        if report.added > 0 || report.lyrics > 0 { soon() }
        return report
    }
    private enum Outcome { case added, same, failed }
    private func addSong(_ url:URL) async -> Outcome {
        let ext = url.pathExtension.lowercased().isEmpty ? "m4a" : url.pathExtension.lowercased()
        let size = Int64((try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize ?? 0)
        let origin = url.lastPathComponent
        let uuid = UUID().uuidString.lowercased()
        let id = "f:" + uuid
        // (build 41) the file goes to the visible Brew Music folder under its own name; one already lying there stays where it is
        let inPlace = url.deletingLastPathComponent().standardizedFileURL.path == MyMusic.visible.standardizedFileURL.path
        let shown = inPlace ? url.lastPathComponent : MyMusic.freeName(origin,ext:ext)
        let name = "v/" + shown
        let target = MyMusic.visible.appendingPathComponent(shown)
        // (6.3) files received over Wi-Fi or dropped into Brew's own Files folder are moved, not copied (no second copy on the phone)
        let adopt = MyMusic.adoptable(url)
        do {
            if inPlace {
            } else if adopt {
                try await Task.detached(priority:.userInitiated) { try? FileManager.default.removeItem(at:target); try FileManager.default.moveItem(at:url,to:target) }.value
            } else {
                // Files can live in iCloud Drive: NSFileCoordinator downloads them first. Copying runs off the main thread.
                try await Task.detached(priority:.userInitiated) {
                    var failure: Error?
                    var coordinated: NSError?
                    NSFileCoordinator().coordinate(readingItemAt:url,options:[],error:&coordinated) { real in
                        do { try? FileManager.default.removeItem(at:target); try FileManager.default.copyItem(at:real,to:target) }
                        catch { failure = error }
                    }
                    if let e = failure { throw e }
                    if let e = coordinated { throw e }
                }.value
            }
        } catch { return .failed }
        // (6.3) duplicates by content, not by name + size: two different "Track 01.mp3" of the same size both come in,
        // and the same file renamed does not come in twice
        let sha = await MyMusic.sha256(target)
        if let sha, await isDuplicate(sha:sha,bytes:size) { try? FileManager.default.removeItem(at:target); return .same }
        let tags = await MyMusic.readTags(target)
        guard tags.playable else {
            if adopt && MyMusic.isInInbox(url) { MyMusic.setAside(target,name:origin) } else { try? FileManager.default.removeItem(at:target) }
            return .failed
        }
        let guess = MyMusic.parseFileName(origin,knownArtist:tags.artist ?? "")
        let artist = tags.artist ?? guess.artist ?? "Unknown artist"
        let title = tags.title ?? guess.title ?? "Untitled"
        var cover: String?
        if let art = tags.art {
            cover = await MyMusic.keepCover(art,key:"l_" + uuid.replacingOccurrences(of:"-",with:""))
        }
        let fp = MyMusic.fingerprint(title:title,artist:artist)
        let item = Item(id:id,file:name,origin:origin,title:title,artist:artist,album:tags.album ?? "",duration:tags.duration,
                        cover:cover,added:MyMusic.now,bytes:size,lyrics:false,lyricsSent:false,fp:fp,sha:sha,
                        track:tags.track > 0 ? tags.track : MyMusic.leadingNumber(origin).track,disc:tags.disc > 0 ? tags.disc : MyMusic.leadingNumber(origin).disc)
        saved.items.append(item)
        saved.dirty.insert(fp)
        return .added
    }
    // Songs added before 6.3 have no hash yet: it's worked out once, only for songs of exactly the same size.
    private func isDuplicate(sha:String,bytes:Int64) async -> Bool {
        if saved.items.contains(where: { $0.sha == sha }) { return true }
        let candidates = saved.items.filter { $0.sha == nil && $0.bytes == bytes }.map { ($0.id,$0.file) }
        for (id,file) in candidates {
            guard let old = await MyMusic.sha256(MyMusic.fileURL(file)) else { continue }
            if let i = saved.items.firstIndex(where: { $0.id == id }) { saved.items[i].sha = old }
            if old == sha { return true }
        }
        return false
    }
    nonisolated static func sha256(_ url:URL) async -> String? {
        await Task.detached(priority:.utility) { () -> String? in
            guard let h = try? FileHandle(forReadingFrom:url) else { return nil }
            defer { try? h.close() }
            var hasher = SHA256()
            do {
                while true {
                    let chunk: Data? = try autoreleasepool { try h.read(upToCount:1 << 20) }
                    guard let chunk, !chunk.isEmpty else { break }
                    hasher.update(data:chunk)
                }
            } catch { return nil }
            return hasher.finalize().map { String(format:"%02x",$0) }.joined()
        }.value
    }

    // ---------------- (6.3) the Brew folder in Files, Finder and Apple Devices ----------------
    // Documents is shared (UIFileSharingEnabled): drop music into Files → On My iPhone → Brew, or copy it there with a cable
    // from Apple Devices (Windows) or Finder (Mac). Brew moves it into its library the next time it opens.
    nonisolated static var inbox: URL { FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0] }
    nonisolated static let asideName = "Couldn't add"
    nonisolated static func isInInbox(_ url:URL) -> Bool { url.standardizedFileURL.path.hasPrefix(inbox.standardizedFileURL.path + "/") }
    nonisolated static func adoptable(_ url:URL) -> Bool {
        let p = url.standardizedFileURL.path
        return isInInbox(url) || p.hasPrefix(WiFiReceiver.staging.standardizedFileURL.path + "/")
    }
    nonisolated static func setAside(_ file:URL,name:String) {
        let dir = inbox.appendingPathComponent(asideName,isDirectory:true)
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let dest = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at:dest)
        try? FileManager.default.moveItem(at:file,to:dest)
    }
    // music in the inbox that has stopped growing (a copy from the computer may still be on its way)
    nonisolated static func inboxFiles(known:Set<String> = []) async -> [URL] {
        let visiblePath = visible.standardizedFileURL.path
        func scan() -> [URL: Int64] {
            var out = [URL: Int64]()
            let walk = FileManager.default.enumerator(at:inbox,includingPropertiesForKeys:[.isRegularFileKey,.fileSizeKey],options:[.skipsHiddenFiles])
            while let url = walk?.nextObject() as? URL {
                if url.pathComponents.contains(asideName) { walk?.skipDescendants(); continue }
                if url.deletingLastPathComponent().standardizedFileURL.path == visiblePath && known.contains(url.lastPathComponent) { continue }
                let ext = url.pathExtension.lowercased()
                guard audioTypes.contains(ext) || lyricTypes.contains(ext),
                      let v = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]), v.isRegularFile == true else { continue }
                out[url] = Int64(v.fileSize ?? 0)
            }
            return out
        }
        let first = scan()
        guard !first.isEmpty else { return [] }
        try? await Task.sleep(for:.seconds(2))
        let second = scan()
        return first.filter { second[$0.key] == $0.value }.map(\.key).sorted { $0.path < $1.path }
    }
    /// (build 47) songs added before build 47 have no track number on record: read it once from each file
    /// (a few at a time, so opening Brew stays quick). Albums then play in album order.
    func fillTrackNumbers(limit:Int = 60) async {
        guard account >= 0, !working else { return }
        let mine = account
        let todo = saved.items.filter { $0.track == nil }.prefix(limit)
        guard !todo.isEmpty else { return }
        var found: [String:(Int,Int)] = [:]
        for item in todo {
            let url = MyMusic.fileURL(item.file)
            var t = 0, d = 0
            if FileManager.default.fileExists(atPath:url.path) {
                let tags = await MyMusic.readTags(url)
                let guess = MyMusic.leadingNumber(item.origin)
                t = tags.track > 0 ? tags.track : guess.track
                d = tags.disc > 0 ? tags.disc : guess.disc
            }
            found[item.id] = (t,d)
        }
        guard account == mine else { return }
        for i in saved.items.indices { if let f = found[saved.items[i].id], saved.items[i].track == nil { saved.items[i].track = f.0; saved.items[i].disc = f.1 } }
        store()
    }
    func importInbox() async -> Report? {
        guard account >= 0, !working else { return nil }
        let gone = await tidyVisible()
        await fillTrackNumbers()
        let files = await MyMusic.inboxFiles(known:knownVisible)
        guard !files.isEmpty else { return gone > 0 ? Report(gone:gone) : nil }
        var r = await add(files)
        r.gone = gone
        // lyric files that found their song are moved away; ones that didn't stay for next time
        for url in attachedLyrics where MyMusic.isInInbox(url) && url.pathExtension.lowercased() != "json" { try? FileManager.default.removeItem(at:url) }
        // empty album folders left behind
        if let dirs = try? FileManager.default.contentsOfDirectory(at:MyMusic.inbox,includingPropertiesForKeys:[.isDirectoryKey]) {
            for d in dirs where d.lastPathComponent != MyMusic.asideName && d.lastPathComponent != MyMusic.visibleName && (try? d.resourceValues(forKeys:[.isDirectoryKey]))?.isDirectory == true {
                if (FileManager.default.enumerator(at:d,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])?.nextObject()) == nil { try? FileManager.default.removeItem(at:d) }
            }
        }
        return r
    }

    // Keep the original JSON in Files. Only changed, unambiguous matches update the library.
    private func lyricMatch(_ url:URL) -> String? {
        let stem = url.deletingPathExtension().lastPathComponent
        let clean = stem.replacingOccurrences(of:#"(?i)(?:[-_. (]+(?:lyrics?|synced|sync|karaoke|lrc|words?|timed|aligned|word-timing)[ )]*)+$"#,with:"",options:.regularExpression)
        let names = [stem,clean,(clean as NSString).deletingPathExtension == clean ? clean :
            (MyMusic.audioTypes.contains((clean as NSString).pathExtension.lowercased()) ? (clean as NSString).deletingPathExtension : clean)]
        for name in names {
            let base = MyMusic.nrm(name)
            if base.isEmpty { continue }
            let exact = saved.items.filter {
                MyMusic.nrm(($0.origin as NSString).deletingPathExtension) == base ||
                MyMusic.nrm(($0.file as NSString).lastPathComponent.components(separatedBy:".").dropLast().joined(separator:".")) == base
            }
            let candidates = exact.isEmpty ? saved.items.filter {
                MyMusic.nrm($0.title) == base || MyMusic.nrm($0.artist + $0.title) == base || MyMusic.nrm($0.title + $0.artist) == base
            } : exact
            if candidates.count > 1 { return nil }
            if let item = candidates.first { return item.id }
        }
        return nil
    }

    // Manual selection always takes priority over a guess from a filename.
    func linkExtra(_ url:URL,to id:String,owner:Int,cover:Bool) async throws {
        while working && account == owner { try await Task.sleep(for:.milliseconds(120)) }
        guard account == owner, saved.items.contains(where:{ $0.id == id }) else { throw CancellationError() }
        working = true
        defer { working = false }
        if cover {
            guard let bytes = try? Data(contentsOf:url,options:.mappedIfSafe), let key = await MyMusic.keepCover(bytes,key:"l_phone_" + UUID().uuidString) else { throw CocoaError(.fileReadCorruptFile) }
            guard owner == account, let i = saved.items.firstIndex(where:{ $0.id == id }) else {
                discardCover(key)
                throw CocoaError(.fileReadCorruptFile)
            }
            let old = saved.items[i].cover
            saved.items[i].cover = key
            if let old, old != key { discardCover(old) }
        } else {
            guard await attach(url,owner:owner,target:id) else { throw CocoaError(.fileReadCorruptFile) }
            soon()
        }
        store()
    }
    /// (1.0.1) Saves a cover, unless this picture is here already: then the song uses the one that's there.
    nonisolated static func keepCover(_ data:Data,key:String) async -> String? {
        let print = await Task.detached(priority:.utility) { CoverPrint.make(data) }.value
        if let print, let there = await CoverPrints.shared.find(print) {
            // Brew keeps covers at up to 900 px. A clearly sharper one takes the place of the one that's there, for every song with it
            let was = await CoverPrints.shared.size(there)
            if min(print.size,900) > was * 5 / 4, await saveCover(data,key:there) { await CoverPrints.shared.keep(there,print.kept); await CoverStore.shared.drop() }
            return there
        }
        guard await saveCover(data,key:key) else { return nil }
        if let print { await CoverPrints.shared.keep(key,print.kept) }
        return key
    }
    /// copy → the cover to use instead; the copies' files are removed once no song uses them
    func useCovers(_ same:[String:String]) {
        for i in saved.items.indices { if let c = saved.items[i].cover, let keep = same[c] { saved.items[i].cover = keep } }
        store()
        for c in same.keys where !saved.items.contains(where:{ $0.cover == c }) {
            for large in [true,false] { try? FileManager.default.removeItem(at:MyMusic.folder.appendingPathComponent("covers/" + Downloads.safe(c) + (large ? ".jpg" : ".t.jpg"))) }
        }
    }
    /// (1.0.1) a new title, artist, album or cover. Likes, plays, playlists and lyrics move along when the title or artist changes.
    func edit(_ id:String,title:String,artist:String,album:String,picture:Data?) async {
        while working { try? await Task.sleep(for:.milliseconds(120)) }
        let owner = account
        var fresh:String?
        if let picture { fresh = await MyMusic.keepCover(picture,key:"l_phone_" + UUID().uuidString) }
        guard owner == account, let i = saved.items.firstIndex(where:{ $0.id == id }) else { return }
        func clean(_ s:String) -> String { String(s.trimmingCharacters(in:.whitespacesAndNewlines).prefix(300)) }
        let old = saved.items[i].fp
        if !clean(title).isEmpty { saved.items[i].title = clean(title) }
        if !clean(artist).isEmpty { saved.items[i].artist = clean(artist) }
        saved.items[i].album = clean(album)
        if let fresh { let was = saved.items[i].cover; saved.items[i].cover = fresh; if let was, was != fresh { discardCover(was) } }
        let new = MyMusic.fingerprint(title:saved.items[i].title,artist:saved.items[i].artist)
        saved.items[i].fp = new
        if new != old {
            let still = saved.items.contains { $0.fp == old }          // another version keeps the old name
            if let m = saved.marks[old] {
                var n = saved.marks[new] ?? Mark()
                n.lk = n.lk || m.lk; n.la = max(n.la,m.la); n.pc = max(n.pc,m.pc); n.lp = max(n.lp,m.lp)
                saved.marks[new] = n
                if !still { saved.marks[old] = nil }
            }
            if !still {
                for l in saved.lists.indices where saved.lists[l].fps.contains(old) {
                    var seen = Set<String>()
                    saved.lists[l].fps = saved.lists[l].fps.map { $0 == old ? new : $0 }.filter { seen.insert($0).inserted }
                    saved.lists[l].at = MyMusic.now; saved.dirty.insert("pl:" + saved.lists[l].id)
                }
            }
            saved.items[i].lyricsSent = false
            if let at = saved.lyrAt?[old], (saved.lyrAt?[new] ?? 0) < at { saved.lyrAt?[new] = at }
            if let c = saved.artOut?[old] { saved.artOut?[old] = nil; saved.artOut?[new] = c }
        }
        if let fresh { if saved.artOut == nil { saved.artOut = [:] }; saved.artOut?[new] = fresh }   // (1.2) your other devices and bear show it too
        saved.dirty.insert(new)
        store(); soon()
    }
    /// (1.0.1) looks for synced lyrics of one song online and keeps them. true = found
    func fetchLyrics(_ id:String) async -> Bool {
        guard let item = saved.items.first(where:{ $0.id == id }), !item.lyrics else { return false }
        let owner = account
        var parts = URLComponents(); parts.path = "/api/lookup-lyrics"
        parts.queryItems = [URLQueryItem(name:"title",value:item.title),URLQueryItem(name:"artist",value:item.artist),URLQueryItem(name:"hint",value:"1")]
        guard let path = parts.string, let data = try? await API.call(path), let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let lrc = json["lrc"] as? String, let model = BrewFiles.lyricModel(lrc), let raw = try? JSONSerialization.data(withJSONObject:model),
              let parsed = try? JSONDecoder().decode(Lyrics.self,from:raw).model, parsed.synced == true, !parsed.lines.isEmpty,
              owner == account, let i = saved.items.firstIndex(where:{ $0.id == id }), !saved.items[i].lyrics,
              (try? raw.write(to:MyMusic.lyricsFile(id),options:.atomic)) != nil else { return false }
        saved.items[i].lyrics = true; saved.items[i].lyricsSent = false; saved.dirty.insert(saved.items[i].fp)
        stamp(saved.items[i].fp); saved.lyrGone?.remove(saved.items[i].fp)
        NotificationCenter.default.post(name:Notification.Name("BrewLyricsImported"),object:id)
        store(); soon()
        return true
    }
    private func discardCover(_ key:String) {
        guard key.hasPrefix("l_phone_"), !saved.items.contains(where:{ $0.cover == key }) else { return }
        for large in [true,false] {
            if let url = BrewFiles.coverURL(key,large:large) { try? FileManager.default.removeItem(at:url) }
        }
    }

    /// a JSON or LRC file as Brew keeps lyrics
    nonisolated static func readLyrics(_ url:URL) -> Data? {
        guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size > 0, size <= 8_388_608, let bytes = try? Data(contentsOf:url) else { return nil }
        if let data = DesktopLyrics.parse(bytes) { return data }
        guard let text = String(data:bytes,encoding:.utf8) ?? String(data:bytes,encoding:.isoLatin1), let model = BrewFiles.lyricModel(text) else { return nil }
        return try? JSONSerialization.data(withJSONObject:model)
    }
    // ---------------- (1.2) lyrics: fix, replace, remove (LyricFix.swift has the screens) ----------------
    private func stamp(_ fp:String) { if saved.lyrAt == nil { saved.lyrAt = [:] }; saved.lyrAt?[fp] = max(MyMusic.now,(saved.lyrAt?[fp] ?? 0) + 1,remoteNumber(fp,"lt") + 1) }
    private func remoteObject(_ fp:String) -> [String:Any] { saved.remote[fp].flatMap { try? JSONSerialization.jsonObject(with:Data($0.utf8)) as? [String:Any] } ?? [:] }
    private func remoteNumber(_ fp:String,_ key:String) -> Double { guard let text = saved.remote[fp], text.contains("\"" + key + "\"") else { return 0 }; return MyMusic.number(remoteObject(fp)[key]) }
    private func refuse(_ fp:String,_ old:Data?) {
        guard let old, let sig = LyricFix.sig(old) else { return }
        if saved.lyrNo == nil { saved.lyrNo = [:] }
        saved.lyrNo?[fp] = Array(((saved.lyrNo?[fp] ?? []).filter { $0 != sig } + [sig]).suffix(8))
    }
    /// your own files that carry the very same lyrics as this one, words and times (its other versions): changed or cleared together.
    /// A slowed version with the same words has its own times and is left alone.
    func lyricTwins(_ id:String) -> [String] {
        guard let me = saved.items.first(where:{ $0.id == id }), let same = MyMusic.lyrics(id).flatMap(LyricFix.model) else { return [id] }
        func key(_ i:Item) -> String { Song.key(Song.baseTitle(i.title)) + "|" + Song.key(i.artist) }
        let k = key(me)
        return [id] + saved.items.filter { $0.id != id && $0.lyrics && key($0) == k && MyMusic.lyrics($0.id).flatMap(LyricFix.model).map { LyricFix.alike($0,same) } == true }.map(\.id)
    }
    /// nil = remove. The JSON or LRC file you once added stays where it is.
    func setLyrics(_ ids:[String],_ data:Data?,undo:Bool = false) {
        for id in ids {
            guard let i = saved.items.firstIndex(where:{ $0.id == id }) else { continue }
            let fp = saved.items[i].fp, file = MyMusic.lyricsFile(id), old = MyMusic.lyrics(id)
            if let data {
                guard (try? data.write(to:file,options:.atomic)) != nil else { continue }
                if undo, let sig = LyricFix.sig(data) { saved.lyrNo?[fp]?.removeAll { $0 == sig } }
                saved.items[i].lyrics = true; saved.items[i].lyricsSent = false; saved.lyrGone?.remove(fp)
                if !undo, let old, LyricFix.sig(old) != LyricFix.sig(data) { refuse(fp,old) }   // the first version, from its file, stays out too
            } else {
                refuse(fp,old)
                try? FileManager.default.removeItem(at:file)
                saved.items[i].lyrics = false; saved.items[i].lyricsSent = false
                if !saved.items.contains(where:{ $0.fp == fp && $0.lyrics }) { if saved.lyrGone == nil { saved.lyrGone = [] }; saved.lyrGone?.insert(fp) }
            }
            stamp(fp); saved.lyrWant?.remove(fp); saved.dirty.insert(fp)
        }
        store(); soon()
        for id in ids { NotificationCenter.default.post(name:Notification.Name("BrewLyricsImported"),object:id) }
    }
    /// a song that is only in your cloud: its lyrics live in the account, so the change goes there directly
    func setCloudLyrics(_ id:String,_ data:Data?) async throws {
        guard let fp = BrewFiles.cloudFingerprint(id) else { return }
        let owner = account
        var d = remoteObject(fp)
        if let c = (saved.cloud ?? []).first(where:{ $0.fp == fp }) { d["ti"] = c.title; d["ar"] = c.artist; d["al"] = c.album; if d["du"] == nil { d["du"] = c.duration } }
        let at = max(MyMusic.now,MyMusic.number(d["lt"]) + 1); d["lt"] = at
        let lyrics:Any = try data.map { try JSONSerialization.jsonObject(with:$0) } ?? NSNull()
        _ = try await API.call("/api/local",["items":[["fp":fp,"data":d,"lyrics":lyrics] as [String:Any]]])
        guard owner == account else { return }
        if saved.lyrAt == nil { saved.lyrAt = [:] }
        saved.lyrAt?[fp] = at
        if let text = try? JSONSerialization.data(withJSONObject:d) { saved.remote[fp] = String(decoding:text,as:UTF8.self) }
        if data == nil { saved.lyr.remove(fp) } else { saved.lyr.insert(fp) }
        store()
        NotificationCenter.default.post(name:Notification.Name("BrewLyricsImported"),object:id)
    }
    // ---------------- (1.2) covers on Discord, and covers picked here for your other devices ----------------
    func coverHidden(_ id:String) -> Bool { guard let fp = fp(of:id) else { return false }; return remoteNumber(fp,"nc") > 0 }
    func hideCover(_ id:String,_ on:Bool) {
        guard let fp = fp(of:id) else { return }
        var d = remoteObject(fp); d["nc"] = on ? 1 : 0
        if let text = try? JSONSerialization.data(withJSONObject:d) { saved.remote[fp] = String(decoding:text,as:UTF8.self) }
        saved.dirty.insert(fp); store(); soon()
    }
    private func sendCovers() async {
        let owner = account
        for (fp,key) in saved.artOut ?? [:] {
            guard let i = saved.items.first(where:{ $0.fp == fp }), i.cover == key, let url = BrewFiles.coverURL(key,large:true), let raw = try? Data(contentsOf:url), let small = LyricFix.jpeg(raw,edge:600,most:200_000) else { saved.artOut?[fp] = nil; continue }
            let answer:Data
            do { answer = try await API.send("/api/art",small,"image/jpeg") }
            catch { if owner == account, [400,403,413,415].contains((error as NSError).code) { saved.artOut?[fp] = nil; continue }; return }   // refused for good: not tried forever
            guard owner == account else { return }
            saved.artOut?[fp] = nil
            guard let sha = ((try? JSONSerialization.jsonObject(with:answer)) as? [String:Any])?["sha"] as? String, sha.count == 64 else { continue }
            var d = remoteObject(fp); d["cv"] = sha; if d["nc"] == nil { d["nc"] = 0 }
            if let text = try? JSONSerialization.data(withJSONObject:d) { saved.remote[fp] = String(decoding:text,as:UTF8.self) }
            if saved.art == nil { saved.art = [:] }
            saved.art?[fp] = sha; saved.dirty.insert(fp)
        }
    }

    private func attach(_ url:URL,owner:Int,target:String? = nil,byHand:Bool = false) async -> Bool {
        let json = url.pathExtension.lowercased() == "json"
        let path = url.standardizedFileURL.path
        let inboxKey = json && MyMusic.isInInbox(url) ? String(path.dropFirst(MyMusic.inbox.standardizedFileURL.path.count)) : nil
        let assigned = inboxKey.flatMap { saved.manualLyrics?[$0] }
        guard let id = target ?? assigned ?? lyricMatch(url), saved.items.contains(where:{ $0.id == id }) else { return false }
        let output = MyMusic.lyricsFile(id)
        let result = await Task.detached(priority:.utility) { () -> (Data,Data?)? in
            guard let info = try? url.resourceValues(forKeys:[.fileSizeKey,.isSymbolicLinkKey]),
                  info.isSymbolicLink != true, let size = info.fileSize, size > 0, size <= 8_388_608,
                  let bytes = try? Data(contentsOf:url), bytes.count == size else { return nil }
            if json {
                let marker = output.appendingPathExtension("source")
                let digest = Data(SHA256.hash(data:bytes))
                if target == nil, (try? Data(contentsOf:marker)) == digest && FileManager.default.fileExists(atPath:output.path) { return nil }
                guard let data = DesktopLyrics.parse(bytes) else { return nil }
                return (data,digest)
            }
            guard let text = String(data:bytes,encoding:.utf8) ?? String(data:bytes,encoding:.isoLatin1),
                  let model = BrewFiles.lyricModel(text) else { return nil }
            guard let data = try? JSONSerialization.data(withJSONObject:model) else { return nil }
            return (data,nil)
        }.value
        guard owner == account, let (data,digest) = result, let i = saved.items.firstIndex(where:{ $0.id == id }) else { return false }
        if !json, let previous = MyMusic.lyrics(id),
           let old = try? JSONDecoder().decode(Lyrics.self,from:previous).model,
           old.lines.contains(where:{ !($0.words ?? []).isEmpty }) { return false }
        let mine = saved.items[i].fp
        if target != nil || byHand { stamp(mine); saved.lyrNo?[mine] = nil }   // (1.2) your own choice counts from now on, everywhere
        else if let no = saved.lyrNo?[mine], let sig = LyricFix.sig(data), no.contains(sig) { return false }   // thrown out before
        saved.lyrGone?.remove(mine)
        guard (try? data.write(to:output,options:.atomic)) != nil else { return false }
        if target != nil, let inboxKey {
            if saved.manualLyrics == nil { saved.manualLyrics = [:] }
            saved.manualLyrics?[inboxKey] = id
        }
        if let digest { try? digest.write(to:output.appendingPathExtension("source"),options:.atomic) }
        NotificationCenter.default.post(name:Notification.Name("BrewLyricsImported"),object:id)
        saved.items[i].lyrics = true
        saved.items[i].lyricsSent = false
        saved.dirty.insert(saved.items[i].fp)
        return true
    }

    // ---------------- sync (text only) ----------------
    func soon() {
        changeSerial &+= 1
        soonTask?.cancel()
        soonTask = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(550)) } catch { return }
            guard let self else { return }
            while self.working { do { try await Task.sleep(for:.milliseconds(150)) } catch { return } }
            _ = await self.sync()
        }
    }
    // Returns true when something came down that the player should show.
    @discardableResult func sync(force:Bool = false) async -> Bool {
        guard account >= 0, !working else { return false }
        if !force && saved.dirty.isEmpty && Date().timeIntervalSince(lastPull) < 110 { return false }
        working = true
        defer { working = false; store() }
        let mine = account
        do {
            var changed = try await pull()
            guard mine == account else { return false }
            if await pullCloud(force:force) { changed = true }
            guard mine == account else { return false }
            await sendCovers()
            guard mine == account else { return false }
            try await push()
            guard mine == account else { return false }
            lastPull = Date(); syncedAt = Date(); problem = nil
            return changed
        } catch {
            if mine == account && !(error is CancellationError) { problem = error.localizedDescription }
            return false
        }
    }
    private func pull() async throws -> Bool {
        let session = account
        var changed = false
        var artWanted = [String:String]()   // (6.3) fingerprint → custom cover set in Brew on another device
        for _ in 0..<40 {
            let after = saved.after.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
            let raw = try await API.call("/api/local?since=\(Int64(saved.since))&after=\(after)")
            guard session == account else { throw CancellationError() }
            guard let page = try JSONSerialization.jsonObject(with:raw) as? [String:Any],
                  let rows = page["items"] as? [[String:Any]] else { throw URLError(.cannotParseResponse) }
            for row in rows {
                guard let fp = row["fp"] as? String else { continue }
                let data = row["data"] as? [String:Any] ?? [:]
                let updated = MyMusic.number(row["updated"])
                if let text = try? JSONSerialization.data(withJSONObject:data) { saved.remote[fp] = String(decoding:text,as:UTF8.self) }
                if fp.hasPrefix("st:") {   // (6.5) settings entries: st:look = the look picked on another device
                    if fp == "st:look" { BrewLook.takeSynced(data) }
                    saved.since = updated; saved.after = fp   // the paging cursor must move past it too
                    continue
                }
                if fp.hasPrefix("pl:") { changed = takeList(String(fp.dropFirst(3)),data) || changed }
                else if fp.hasPrefix("t:"), takeMark(fp,data) { changed = true }   // ar: (artist pictures) are for the computer apps
                if fp.hasPrefix("t:"), takeOrder(fp,data) { changed = true }   // (build 49) album order from another device
                if fp.hasPrefix("t:"), let cv = data["cv"] as? String, cv.count == 64, cv.allSatisfy({ $0.isHexDigit }) { artWanted[fp] = cv }
                let has = row["lyr"] as? Bool == true
                if has { saved.lyr.insert(fp) } else { saved.lyr.remove(fp) }
                if fp.hasPrefix("t:"), takeLyrics(fp,MyMusic.number(data["lt"]),has) { changed = true }   // (1.2)
                saved.since = updated; saved.after = fp
            }
            if page["more"] as? Bool != true { break }
        }
        // (6.3) covers you set in Brew on your computer replace the one from the file (at most 40 per sync)
        var pictures = 0
        for (fp,cv) in artWanted where saved.art?[fp] != cv && saved.items.contains(where: { $0.fp == fp }) {
            if pictures >= 40 { break }
            pictures += 1
            guard let raw = try? await API.call("/api/art/" + cv), !raw.isEmpty else { continue }
            guard session == account else { throw CancellationError() }
            let key = "l_" + String(cv.prefix(32))
            guard await MyMusic.saveCover(raw,key:key) else { continue }
            var old = Set<String>()
            for i in saved.items.indices where saved.items[i].fp == fp {
                if saved.items[i].cover?.hasPrefix("l_phone_") == true { continue }
                if let c = saved.items[i].cover, c != key { old.insert(c) }
                saved.items[i].cover = key
            }
            for c in old where !saved.items.contains(where: { $0.cover == c }) {
                for large in [true,false] { try? FileManager.default.removeItem(at:MyMusic.folder.appendingPathComponent("covers/" + Downloads.safe(c) + (large ? ".jpg" : ".t.jpg"))) }
            }
            if saved.art == nil { saved.art = [:] }
            saved.art?[fp] = cv
            changed = true
        }
        // songs that came to this iPhone with older lyrics than the ones somebody corrected or removed in the account
        for fp in Set(saved.items.filter(\.lyrics).map(\.fp)) {
            let lt = remoteNumber(fp,"lt")
            if lt > (saved.lyrAt?[fp] ?? 0), takeLyrics(fp,lt,saved.lyr.contains(fp)) { changed = true }
        }
        // Lyric files from your other devices: for songs here without lyrics (also songs added here later), and (1.2) newer ones.
        var fetched = 0
        let gone = saved.lyrGone ?? [], want = saved.lyrWant ?? []
        for fp in Set(saved.items.filter { (!$0.lyrics && saved.lyr.contains($0.fp) && !gone.contains($0.fp)) || want.contains($0.fp) }.map(\.fp)) where fetched < 60 {
            fetched += 1
            guard let got = try? await API.call("/api/local/lyrics/" + (fp.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? fp)),
                  let obj = try? JSONSerialization.jsonObject(with:got) as? [String:Any], obj["model"] != nil else { continue }
            guard session == account else { throw CancellationError() }
            let lt = remoteNumber(fp,"lt"), newer = lt > (saved.lyrAt?[fp] ?? 0)
            for i in saved.items.indices where saved.items[i].fp == fp && (newer || !saved.items[i].lyrics) {
                try? got.write(to:MyMusic.lyricsFile(saved.items[i].id),options:.atomic)
                saved.items[i].lyrics = true; saved.items[i].lyricsSent = true
                NotificationCenter.default.post(name:Notification.Name("BrewLyricsImported"),object:saved.items[i].id)
            }
            if newer { if saved.lyrAt == nil { saved.lyrAt = [:] }; saved.lyrAt?[fp] = lt }
            saved.lyrWant?.remove(fp)
            changed = true
        }
        return changed
    }
    /// (1.2) somebody changed or removed these lyrics by hand on another device, later than anything done here
    private func takeLyrics(_ fp:String,_ lt:Double,_ has:Bool) -> Bool {
        guard lt > (saved.lyrAt?[fp] ?? 0), saved.items.contains(where:{ $0.fp == fp }) else { return false }
        if has { if saved.lyrWant == nil { saved.lyrWant = [] }; saved.lyrWant?.insert(fp); return false }   // fetched further down
        if saved.lyrAt == nil { saved.lyrAt = [:] }
        saved.lyrAt?[fp] = lt; saved.lyrWant?.remove(fp)
        var changed = false
        for i in saved.items.indices where saved.items[i].fp == fp && saved.items[i].lyrics {
            let id = saved.items[i].id
            refuse(fp,MyMusic.lyrics(id)); try? FileManager.default.removeItem(at:MyMusic.lyricsFile(id))
            saved.items[i].lyrics = false; saved.items[i].lyricsSent = false; changed = true
            NotificationCenter.default.post(name:Notification.Name("BrewLyricsImported"),object:id)
        }
        return changed
    }
    // (6.9) The list of your cloud songs. A failed request keeps the list from last time (so downloads keep playing).
    private func pullCloud(force:Bool) async -> Bool {
        guard cloudOn || cloudCount > 0 else { return false }
        if !force && Date().timeIntervalSince(lastCloud) < 110 { return false }
        let session = account
        guard let raw = try? await API.call("/api/cloud"), session == account,
              let page = try? JSONSerialization.jsonObject(with:raw) as? [String:Any],
              let rows = page["files"] as? [[String:Any]] else { return false }
        lastCloud = Date()
        var list = [CloudSong]()
        for row in rows {
            guard let fp = row["fp"] as? String, BrewFiles.cloudID(fp) != nil else { continue }
            let m = row["meta"] as? [String:Any] ?? [:]
            func text(_ key:String) -> String {
                if let s = m[key] as? String { return s.trimmingCharacters(in:.whitespacesAndNewlines) }
                if let n = m[key] as? NSNumber { return n.stringValue }
                return ""
            }
            let title = text("title").isEmpty ? ((row["name"] as? String) ?? "Untitled") : text("title")
            list.append(CloudSong(fp:fp,title:title,artist:text("artist").isEmpty ? "Unknown artist" : text("artist"),album:text("album"),
                                  albumArtist:text("albumArtist"),genre:text("genre"),year:text("year"),
                                  track:Int(MyMusic.number(m["trackNo"] ?? m["no"])),disc:Int(MyMusic.number(m["discNo"] ?? m["disc"])), // (build 47) the account calls them trackNo and discNo; "no" was never sent, so albums fell back to A-Z
                                  duration:MyMusic.number(m["duration"]),
                                  cover:(row["cover"] as? Bool) == true || MyMusic.number(row["cover"]) > 0,
                                  bytes:Int64(MyMusic.number(row["size"])),added:MyMusic.number(row["at"])))
        }
        let room = CloudRoom(used:Int64(MyMusic.number(page["used"])),limit:Int64(MyMusic.number(page["limit"])),
                             running:(page["plus"] as? Bool) == true,ending:(page["ending"] as? Bool) == true,until:MyMusic.number(page["until"]))
        let before = saved.cloud ?? []
        guard before != list || saved.room != room else { return false }
        // songs taken out of the cloud: their downloads on this iPhone go too
        let kept = Set(list.map(\.fp))
        let gone = before.filter { !kept.contains($0.fp) }.compactMap { BrewFiles.cloudID($0.fp) }
        if !gone.isEmpty { Downloads.shared.remove(ids:gone) }
        saved.cloud = list; saved.room = room
        return true
    }
    private func takeMark(_ fp:String,_ d:[String:Any]) -> Bool {
        var m = saved.marks[fp] ?? Mark()
        let before = (m.lk,m.pc,m.lp)
        let la = MyMusic.number(d["la"])
        if la > m.la { m.lk = MyMusic.number(d["lk"]) > 0 || d["lk"] as? Bool == true; m.la = la }
        let pc = Int(MyMusic.number(d["pc"])), lp = MyMusic.number(d["lp"])
        if m.pc > pc || m.lp > lp { saved.dirty.insert(fp) }   // this iPhone heard more: send it back up
        m.pc = max(m.pc,pc); m.lp = max(m.lp,lp)
        saved.marks[fp] = m
        return before != (m.lk,m.pc,m.lp) && has(fp:fp)
    }
    private func takeList(_ id:String,_ d:[String:Any]) -> Bool {
        let at = MyMusic.number(d["at"])
        if saved.dirty.contains("pl:" + id) {
            // changed here too: the newer one wins
            let mine = saved.lists.first { $0.id == id }?.at ?? saved.gone[id] ?? 0
            if mine >= at { return false }
            saved.dirty.remove("pl:" + id)
        }
        if MyMusic.number(d["del"]) > 0 || d["del"] as? Bool == true {
            let had = saved.lists.contains { $0.id == id }
            saved.lists.removeAll { $0.id == id }
            return had
        }
        let list = PlaylistEntry(id:id,name:(d["name"] as? String) ?? "Playlist",fps:(d["fps"] as? [String]) ?? [],at:at,made:MyMusic.number(d["made"]))
        if let i = saved.lists.firstIndex(where: { $0.id == id }) { saved.lists[i] = list } else { saved.lists.append(list) }
        return true
    }
    private func push() async throws {
        // (6.5) the look travels with the account: send it when it was picked here after the last time it went up
        if let look = BrewLook.toSync() {
            _ = try await API.call("/api/local",["items":[["fp":"st:look","data":look]]])
            BrewLook.markSent(look["at"] as? Double ?? 0)
        }
        let generation = changeSerial, session = account
        let todo = Array(saved.dirty)
        var parcel = [[String:Any]](), sent = [String](), size = 0
        var lyricIDs = Set<String>(), lyricsGone = Set<String>()
        func flush() async throws {
            guard !parcel.isEmpty else { return }
            _ = try await API.call("/api/local",["items":parcel])
            guard generation == changeSerial, session == account else { throw CancellationError() }
            for fp in sent {
                saved.dirty.remove(fp)
                if fp.hasPrefix("t:"), saved.items.contains(where: { $0.fp == fp && lyricIDs.contains($0.id) }) {
                    for i in saved.items.indices where saved.items[i].fp == fp && lyricIDs.contains(saved.items[i].id) { saved.items[i].lyricsSent = true }
                    saved.lyr.insert(fp)
                }
                if lyricsGone.contains(fp) { saved.lyrGone?.remove(fp); saved.lyr.remove(fp) }
            }
            for entry in parcel {
                if let fp = entry["fp"] as? String, let data = entry["data"], let text = try? JSONSerialization.data(withJSONObject:data) {
                    saved.remote[fp] = String(decoding:text,as:UTF8.self)
                }
            }
            parcel = []; sent = []; size = 0
        }
        for fp in todo {
            var entry: [String:Any] = ["fp":fp]
            if fp.hasPrefix("pl:") {
                let id = String(fp.dropFirst(3))
                if let list = saved.lists.first(where: { $0.id == id }) {
                    entry["data"] = ["name":list.name,"fps":list.fps,"at":list.at,"made":list.made]
                } else { let at: Double = saved.gone[id] ?? MyMusic.now
                    entry["data"] = ["del":1,"at":at] as [String:Any] }
            } else {
                let item = saved.items.first(where: { $0.fp == fp })
                let cloud = item == nil ? (saved.cloud ?? []).first(where: { $0.fp == fp }) : nil   // (6.9) liked or played from the cloud
                guard item != nil || cloud != nil else { saved.dirty.remove(fp); continue }
                var data = saved.remote[fp].flatMap { try? JSONSerialization.jsonObject(with:Data($0.utf8)) as? [String:Any] } ?? [:]
                let m = saved.marks[fp] ?? Mark()
                data["ti"] = item?.title ?? cloud?.title ?? ""; data["ar"] = item?.artist ?? cloud?.artist ?? ""; data["al"] = item?.album ?? cloud?.album ?? ""
                data["du"] = ((item?.duration ?? cloud?.duration ?? 0) * 10).rounded() / 10
                data["lk"] = m.lk ? 1 : 0; data["la"] = m.la; data["pc"] = m.pc; data["lp"] = m.lp
                if let item, let at = item.orderAt, at > 0, let tn = item.track, tn > 0 {   // (build 49) album order made here
                    if at >= MyMusic.number(data["ta"]) { data["tn"] = tn; data["dn"] = item.disc ?? 0; data["ta"] = at }
                }
                // (1.2) when the lyrics were last changed by hand; older ones than the account has are not sent
                let there = MyMusic.number(data["lt"]), here = saved.lyrAt?[fp] ?? 0
                if here > there { data["lt"] = here }
                entry["data"] = data
                if saved.lyrGone?.contains(fp) == true { if here >= there { entry["lyrics"] = NSNull() }; lyricsGone.insert(fp) }
                else if here >= there, let item = saved.items.first(where:{ $0.fp == fp && $0.lyrics && !$0.lyricsSent }), let raw = MyMusic.lyrics(item.id),
                   let lyrics = try? JSONSerialization.jsonObject(with:raw), raw.count < 6_900_000 {
                    lyricIDs.insert(item.id)
                    entry["lyrics"] = lyrics
                    size += raw.count
                }
            }
            parcel.append(entry); sent.append(fp)
            if parcel.count >= 200 || size > 1_800_000 { try await flush() }
        }
        try await flush()
        saved.gone = saved.gone.filter { saved.dirty.contains("pl:" + $0.key) }
    }

    // ---------------- helpers ----------------
    static var now: Double { (Date().timeIntervalSince1970 * 1000).rounded() }
    struct Tags { var title,artist,album:String?; var duration = 0.0; var art:Data?; var playable = false; var track = 0; var disc = 0 }
    nonisolated static func leadingNumber(_ name:String) -> (track:Int,disc:Int) { BrewFiles.leadingNumber(name) }
    nonisolated static func firstNumber(_ text:String) -> Int { BrewFiles.firstNumber(text) }
    nonisolated static func readTags(_ url:URL) async -> Tags {
        let asset = AVURLAsset(url:url,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true]) // (build 32) the real length, not an estimate
        var tags = Tags()
        tags.playable = (try? await asset.load(.isPlayable)) ?? false
        if let d = try? await asset.load(.duration), d.seconds.isFinite { tags.duration = d.seconds }
        let common = (try? await asset.load(.commonMetadata)) ?? []
        let items = common + ((try? await asset.load(.metadata)) ?? [])
        func text(_ ids:[AVMetadataIdentifier]) async -> String? {
            for id in ids {
                for item in AVMetadataItem.metadataItems(from:items,filteredByIdentifier:id) {
                    if let s = try? await item.load(.stringValue) {
                        let t = s.trimmingCharacters(in:.whitespacesAndNewlines)
                        if !t.isEmpty { return t }
                    }
                }
            }
            return nil
        }
        tags.title = await text([.commonIdentifierTitle,.id3MetadataTitleDescription,.iTunesMetadataSongName])
        tags.artist = await text([.commonIdentifierArtist,.id3MetadataLeadPerformer,.iTunesMetadataArtist])
        tags.album = await text([.commonIdentifierAlbumName,.id3MetadataAlbumTitle,.iTunesMetadataAlbum])
        // (build 47) track and disc number: MP3 keeps them as text ("3/12"), M4A as a few bytes (the number is bytes 2-3)
        func place(_ ids:[AVMetadataIdentifier]) async -> Int {
            for id in ids {
                for item in AVMetadataItem.metadataItems(from:items,filteredByIdentifier:id) {
                    if let s = try? await item.load(.stringValue) { let n = MyMusic.firstNumber(s); if n > 0 { return n } }
                    if let n = try? await item.load(.numberValue), n.intValue > 0, n.intValue < 1000 { return n.intValue }
                    if let d = try? await item.load(.dataValue), d.count >= 4 { let b = [UInt8](d); let n = Int(b[2]) << 8 | Int(b[3]); if n > 0, n < 1000 { return n } }
                }
            }
            return 0
        }
        tags.track = await place([.id3MetadataTrackNumber,.iTunesMetadataTrackNumber])
        tags.disc = await place([.id3MetadataPartOfASet,.iTunesMetadataDiscNumber])
        for item in AVMetadataItem.metadataItems(from:items,filteredByIdentifier:.commonIdentifierArtwork) + AVMetadataItem.metadataItems(from:items,filteredByIdentifier:.id3MetadataAttachedPicture) {
            if let data = try? await item.load(.dataValue), !data.isEmpty { tags.art = data; break }
        }
        return tags
    }
    nonisolated static func saveCover(_ data:Data,key:String) async -> Bool {
        await Task.detached(priority:.utility) {
            guard let source = CGImageSourceCreateWithData(data as CFData,nil) else { return false }
            var ok = false
            for (large,edge) in [(true,900),(false,180)] {
                let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
                                               kCGImageSourceThumbnailMaxPixelSize:edge]
                guard let cg = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
                      let jpg = UIImage(cgImage:cg).jpegData(compressionQuality:large ? 0.86 : 0.8) else { if key.hasPrefix("l_phone_") { return false }; continue }
                let url = MyMusic.folder.appendingPathComponent("covers/" + Downloads.safe(key) + (large ? ".jpg" : ".t.jpg"))
                if (try? jpg.write(to:url,options:.atomic)) != nil { ok = true } else if key.hasPrefix("l_phone_") { return false }
            }
            return ok
        }.value
    }
}

// Bundled desktop parser. The file is supplied as a string argument, never as script.
private enum DesktopLyrics {
    static func parse(_ bytes:Data) -> Data? {
        guard let text = String(data:bytes,encoding:.utf8),
              let context = JSContext(),
              let function = context.evaluateScript(source),
              let output = function.call(withArguments:[text]), !output.isUndefined, !output.isNull,
              let string = output.toString(), let data = string.data(using:.utf8),
              let model = try? JSONDecoder().decode(Lyrics.self,from:data).model,
              !model.lines.isEmpty, model.lines.count <= 10000 else { return nil }
        return data
    }
    private static let source = ###"""
(function(raw) {
/* Brew — lyrics parsing & export
   Understands:
   - Word-timing JSON: { words:[{text,start,end}], lyrics:"[00:12.34]line…" }  (section markers like "[Chorus]" allowed in words)
   - Line/word JSON: { lines:[{start|time|startTimeMs, text|words, words:[…]}] }, Spotify-style, Whisper-style segments
   - LRC (standard + enhanced <mm:ss.xx> word tags), LRCLIB { syncedLyrics }
   - Plain text (unsynced)
   Output model: { synced, kind:'word'|'line'|'plain', lines:[{start,end,text,section,words:[{text,start,end,space}]|null}] } */
const Lyrics = (() => {
  const START_KEYS = ['start', 'startTime', 'start_time', 'startTimeMs', 'startMs', 'start_ms', 'time', 'timeMs', 'begin', 'beginTime', 'ts', 't', 'timestamp', 'offset', 's'];
  const END_KEYS = ['end', 'endTime', 'end_time', 'endTimeMs', 'endMs', 'end_ms', 'finish', 'stop', 'te', 'e'];
  const TEXT_KEYS = ['text', 'word', 'words', 'line', 'content', 'lyric', 'lyrics', 'value', 'w', 'txt', 'v'];
  const WORDLIST_KEYS = ['words', 'syllables', 'syllabus', 'syllable', 'parts', 'tokens', 'segments', 'chars', 'items'];
  const LINE_KEYS = ['lines', 'lyrics', 'synced', 'syncedLyrics', 'data', 'result', 'segments', 'verses', 'items', 'content'];
  const SECTION_RE = /^\s*\[([^\]]+)\]\s*$/;
  const TIMETAG_RE = /^\d+:\d+([.:,]\d+)?$/;

  const isNum = v => typeof v === 'number' && isFinite(v);
  const r3 = v => Math.round(v * 1000) / 1000;

  function parseTime(v, lrc) {
    if (typeof v === 'number') return isFinite(v) ? v : NaN;
    if (typeof v !== 'string') return NaN;
    const s = v.trim();
    if (/^-?\d+(\.\d+)?$/.test(s)) return parseFloat(s);
    let m;
    if (lrc && (m = s.match(/^(\d+):(\d+)(?:[.:,](\d+))?$/))) return (+m[1]) * 60 + (+m[2]) + (m[3] ? parseFloat('0.' + m[3]) : 0);
    if ((m = s.match(/^(?:(\d+):)?(\d+):(\d+)(?:[.,](\d+))?$/))) return (+(m[1] || 0)) * 3600 + (+m[2]) * 60 + (+m[3]) + (m[4] ? parseFloat('0.' + m[4]) : 0);
    return NaN;
  }

  function pick(o, keys) {
    for (const k of keys) if (o[k] != null && o[k] !== '') return { k, v: o[k] };
    return null;
  }
  // returns { v (seconds or raw), ms (explicit ms key) }
  function pickTime(o, keys) {
    const p = pick(o, keys);
    if (!p) return { v: NaN, ms: false };
    const ms = /ms$/i.test(p.k);
    const v = parseTime(p.v, false);
    return { v: ms && isFinite(v) ? v / 1000 : v, ms, colon: typeof p.v === 'string' && p.v.includes(':') };
  }
  function pickText(o) {
    for (const k of TEXT_KEYS) if (typeof o[k] === 'string') return o[k];
    return null;
  }
  const hasTime = o => o && typeof o === 'object' && START_KEYS.some(k => o[k] != null);
  const isMarker = s => SECTION_RE.test(s) && !TIMETAG_RE.test(SECTION_RE.exec(s)[1]);

  /* ---------- text layout (plain or LRC-ish) ---------- */
  function parseEnhanced(s) {
    if (!/<\d+:\d+(?:[.:]\d+)?>/.test(s)) return { text: s.trim(), words: null };
    const toks = s.split(/(<\d+:\d+(?:[.:]\d+)?>)/);
    const words = [];
    let t = NaN;
    for (const tok of toks) {
      const m = tok.match(/^<(.+)>$/);
      if (m) {
        t = parseTime(m[1], true);
        const last = words[words.length - 1];
        if (last && !isFinite(last.end)) last.end = t;
        continue;
      }
      if (!tok) continue;
      if (!tok.trim()) { if (words.length) words[words.length - 1].text += tok; continue; }
      words.push({ text: tok, start: t, end: NaN });
      t = NaN;
    }
    return { text: words.map(w => w.text).join('').trim(), words };
  }

  // Lines of text with optional [mm:ss.xx] tags → [{text,start,section,words?}], plus meta
  function parseTextLines(text) {
    const out = [], meta = {};
    let offset = 0, section = null, timed = 0;
    for (const raw of String(text || '').split(/\r?\n/)) {
      let rest = raw, m;
      const times = [], tags = [];
      while ((m = rest.match(/^\s*\[([^\]]*)\]/))) { tags.push(m[1]); rest = rest.slice(m[0].length); }
      for (const tg of tags) {
        const t = TIMETAG_RE.test(tg.trim()) ? parseTime(tg, true) : NaN;
        if (isFinite(t)) { times.push(t); continue; }
        const mm = tg.match(/^(ti|ar|al|au|by|offset|length|re|ve|la|id|lang|tool|#)\s*:(.*)$/i);
        if (mm && !rest.trim()) {
          const k = mm[1].toLowerCase();
          meta[k] = mm[2].trim();
          if (k === 'offset') offset = (parseFloat(mm[2]) || 0) / 1000;
        } else if (!rest.trim()) section = tg.trim();
      }
      if (times.length) timed++;
      const { text: lt, words } = parseEnhanced(rest);
      if (!times.length) {
        if (lt) { out.push({ text: lt, start: NaN, section, words }); section = null; }
        continue;
      }
      for (const t of times) {
        out.push({ text: lt, start: t, section: lt ? section : null, words: words ? words.map(w => ({ ...w })) : null });
      }
      if (lt) section = null;
    }
    if (offset) for (const l of out) {
      if (isFinite(l.start)) l.start -= offset;
      if (l.words) for (const w of l.words) { w.start -= offset; w.end -= offset; }
    }
    return { lines: out, meta, timed };
  }

  /* ---------- word helpers ---------- */
  function wordsFrom(list, autoScale = true) {
    const words = [];
    let anyMs = false, anyColon = false;
    for (const w of list) {
      if (!w || typeof w !== 'object') continue;
      const text = pickText(w);
      if (text == null || !String(text).trim()) continue;
      const s = pickTime(w, START_KEYS), e = pickTime(w, END_KEYS);
      anyMs = anyMs || s.ms; anyColon = anyColon || s.colon;
      words.push({ text: String(text), start: s.v, end: e.v, part: !!(w.part || w.isPart || w.connected || w.joined) });
    }
    if (autoScale && !anyMs && !anyColon) scaleIfMs(words);
    words.explicit = anyMs || anyColon;
    return words;
  }
  function scaleIfMs(items) {
    let max = 0;
    for (const it of items) { if (isFinite(it.start)) max = Math.max(max, it.start); if (isFinite(it.end)) max = Math.max(max, it.end); }
    if (max > 3000) for (const it of items) { it.start /= 1000; it.end /= 1000; }
  }
  function fillWordTimes(ws, lineStart, lineEnd) {
    const n = ws.length;
    if (!n) return;
    for (const w of ws) { if (!isFinite(w.start)) w.start = NaN; if (!isFinite(w.end)) w.end = NaN; }
    if (!isFinite(ws[0].start) && isFinite(lineStart)) ws[0].start = lineStart;
    let i = 0;
    while (i < n) {
      if (isFinite(ws[i].start)) { i++; continue; }
      let j = i;
      while (j < n && !isFinite(ws[j].start)) j++;
      const prev = ws[i - 1];
      const a = prev ? (isFinite(prev.end) && prev.end > prev.start ? prev.end : prev.start + 0.25) : (j < n ? ws[j].start - 0.3 * (j - i) : 0);
      const b = j < n ? ws[j].start : (isFinite(lineEnd) && lineEnd > a ? lineEnd : a + 0.3 * (j - i));
      const step = (b - a) / (j - i + (j < n ? 0 : 0));
      for (let k = i; k < j; k++) ws[k].start = a + step * (k - i);
      i = j;
    }
    for (let k = 0; k < n; k++) {
      const w = ws[k], nx = ws[k + 1];
      if (!isFinite(w.end) || w.end <= w.start) w.end = nx ? Math.max(nx.start, w.start + 0.05) : (isFinite(lineEnd) && lineEnd > w.start ? lineEnd : w.start + 0.4);
    }
  }
  const norm = s => String(s).toLowerCase().normalize('NFKD').replace(/[^\p{L}\p{N}]+/gu, '');

  // Map timed words onto a text layout, tolerant of small mismatches.
  function alignToLayout(words, layout) {
    const ws = words.filter(w => !w.marker);
    const out = [];
    let wi = 0, matched = 0, total = 0;
    for (const L of layout) {
      const toks = L.text.split(/\s+/).filter(Boolean);
      const lw = [];
      for (let k = 0; k < toks.length; k++) {
        const tok = toks[k], nt = norm(tok);
        total++;
        let p = -1;
        if (wi < ws.length) {
          if (!nt || norm(ws[wi].text) === nt) { p = wi; if (nt) matched++; }
          else {
            for (let j = wi + 1; j < Math.min(ws.length, wi + 4); j++) if (norm(ws[j].text) === nt) { p = j; matched++; break; }
            if (p < 0) {
              const nn = toks[k + 1] ? norm(toks[k + 1]) : null;
              p = nn && norm(ws[wi].text) === nn ? -2 : wi;
            }
          }
        }
        if (p >= 0) { lw.push({ text: tok, start: ws[p].start, end: ws[p].end }); wi = p + 1; }
        else lw.push({ text: tok, start: NaN, end: NaN });
      }
      out.push({ text: L.text, start: L.start, words: lw.length ? lw : null, section: L.section });
    }
    const leftover = ws.slice(wi);
    return { lines: out, quality: total ? matched / total : 0, leftover };
  }
  function bucketByTime(words, layout) {
    const ws = words.filter(w => !w.marker);
    const timed = layout.filter(l => isFinite(l.start)).sort((a, b) => a.start - b.start);
    const out = timed.map(l => ({ text: l.text, start: l.start, words: [], section: l.section }));
    let li = 0;
    for (const w of ws) {
      while (li + 1 < out.length && w.start >= out[li + 1].start - 0.12) li++;
      if (out[li]) out[li].words.push({ text: w.text, start: w.start, end: w.end });
    }
    for (const l of out) { if (!l.words.length) l.words = null; }
    return out;
  }
  function groupByGaps(words) {
    const out = [];
    let cur = null, section = null;
    for (const w of words) {
      if (w.marker) { if (cur) { out.push(cur); cur = null; } section = w.marker; continue; }
      const prev = cur && cur.words[cur.words.length - 1];
      const gap = prev ? w.start - (isFinite(prev.end) ? prev.end : prev.start) : 0;
      const n = cur ? cur.words.length : 0;
      const brk = !cur || gap > 0.85 || (gap > 0.32 && n >= 5) || n >= 10 || (prev && /[.!?]["'”’)\]]*$/.test(prev.text.trim()) && n >= 2);
      if (brk) { if (cur) out.push(cur); cur = { words: [], section, start: NaN }; section = null; }
      cur.words.push({ text: w.text, start: w.start, end: w.end, part: w.part });
    }
    if (cur) out.push(cur);
    return out;
  }

  function fromWordList(list, layoutText) {
    const words = wordsFrom(list);
    for (const w of words) if (isMarker(w.text)) w.marker = SECTION_RE.exec(w.text)[1].trim();
    const real = words.filter(w => !w.marker);
    fillWordTimes(real);
    // carry marker times
    for (let i = 0; i < words.length; i++) if (words[i].marker && !isFinite(words[i].start)) words[i].start = (words.slice(i).find(w => !w.marker) || {}).start;
    const layout = layoutText ? parseTextLines(layoutText).lines.filter(l => l.text) : [];
    if (layout.length) {
      const a = alignToLayout(words, layout);
      const timedLayout = layout.filter(l => isFinite(l.start)).length;
      if (a.quality < 0.6 && timedLayout >= layout.length * 0.8) return bucketByTime(words, layout);
      if (a.leftover.length) a.lines.push(...groupByGaps(a.leftover));
      return a.lines;
    }
    return groupByGaps(words);
  }

  /* ---------- JSON ---------- */
  function findLineArray(o, depth = 0) {
    if (Array.isArray(o)) return o.length && o.some(x => typeof x === 'string' || (x && typeof x === 'object' && (hasTime(x) || pickText(x) != null))) ? o : null;
    if (!o || typeof o !== 'object' || depth > 4) return null;
    for (const k of LINE_KEYS) if (o[k] && typeof o[k] === 'object') { const r = findLineArray(o[k], depth + 1); if (r) return r; }
    for (const k in o) if (o[k] && typeof o[k] === 'object' && !LINE_KEYS.includes(k)) { const r = findLineArray(o[k], depth + 1); if (r) return r; }
    return null;
  }
  function looksLikeFlatWords(arr) {
    const items = arr.filter(x => x && typeof x === 'object');
    if (items.length < 25) return false;
    const texts = items.map(pickText).filter(t => t != null);
    const single = texts.filter(t => !/\S\s+\S/.test(t.trim())).length;
    return single / Math.max(1, texts.length) > 0.9 && !items.some(it => WORDLIST_KEYS.some(k => Array.isArray(it[k])));
  }

  function fromJSON(obj, layoutText, prefer) {
    if (obj && typeof obj === 'object' && !Array.isArray(obj)) {
      const wl = obj.words || obj.word_segments || obj.wordSegments || obj.wordTimings;
      if (Array.isArray(wl) && wl.length && wl.some(hasTime)) {
        const own = [obj.lyrics, obj.text, obj.plainLyrics, obj.layout].find(v => typeof v === 'string' && v.trim());
        return fromWordList(wl, prefer && layoutText && layoutText.trim() ? layoutText : (own || layoutText));
      }
      for (const k of ['syncedLyrics', 'lrc', 'lyrics', 'text']) {
        if (typeof obj[k] === 'string' && /\[\d+:\d+/.test(obj[k])) return parseTextLines(obj[k]).lines;
      }
    }
    const arr = findLineArray(obj);
    if (!arr) {
      const plain = obj && typeof obj === 'object' ? [obj.plainLyrics, obj.lyrics, obj.text].find(v => typeof v === 'string') : null;
      if (plain) return parseTextLines(plain).lines;
      throw new Error('No lyric lines found in this JSON');
    }
    if (looksLikeFlatWords(arr)) return fromWordList(arr, layoutText);
    const lines = [];
    let anyMs = false, anyColon = false;
    for (const o of arr) {
      if (typeof o === 'string') { lines.push({ text: o, start: NaN }); continue; }
      if (!o || typeof o !== 'object') continue;
      const wlist = WORDLIST_KEYS.map(k => o[k]).find(v => Array.isArray(v) && v.length && typeof v[0] === 'object');
      const words = wlist ? wordsFrom(wlist, false) : null;
      let text = pickText(o);
      if (text == null && words) text = words.map(w => w.text).join(words.some(w => /\s$/.test(w.text)) ? '' : ' ');
      const s = pickTime(o, START_KEYS), e = pickTime(o, END_KEYS);
      anyMs = anyMs || s.ms; anyColon = anyColon || s.colon;
      lines.push({ text: text || '', start: s.v, end: e.v, words: words && words.length ? words : null, section: typeof o.section === 'string' ? o.section : null, bg: !!(o.background || o.bg) });
    }
    if (!anyMs && !anyColon) {
      const all = [...lines];
      for (const l of lines) if (l.words && !l.words.explicit) all.push(...l.words);
      let max = 0;
      for (const it of all) for (const v of [it.start, it.end]) if (isFinite(v)) max = Math.max(max, v);
      if (max > 3000) for (const it of all) { it.start /= 1000; it.end /= 1000; }
    } else for (const l of lines) if (l.words && !l.words.explicit) scaleIfMs(l.words);
    return lines;
  }

  /* ---------- finalize ---------- */
  function finalize(lines, fallbackLayout) {
    lines = (lines || []).filter(Boolean);
    const timed = lines.filter(l => isFinite(l.start) || (l.words && l.words.some(w => isFinite(w.start))));
    if (!timed.length) {
      const plain = lines.length ? lines : (fallbackLayout ? parseTextLines(fallbackLayout).lines : []);
      const pl = plain.filter(l => l.text && l.text.trim()).map(l => ({ text: l.text.trim(), section: l.section || null, start: NaN, end: NaN, words: null }));
      if (!pl.length) return null;
      return { synced: false, kind: 'plain', lines: pl };
    }
    for (const l of timed) {
      if (l.words && l.words.length) {
        fillWordTimes(l.words, l.start, l.end);
        if (isFinite(l.words[0].start)) l.start = l.words[0].start;
        const raw = l.words.some(w => /^\s|\s$/.test(w.text));
        l.words.forEach((w, i) => {
          const nx = l.words[i + 1];
          w.space = w.part ? false : raw ? (/\s$/.test(w.text) || (nx && /^\s/.test(nx.text))) : true;
        });
        l.words.forEach(w => { w.text = w.text.trim(); });
        l.words = l.words.filter(w => w.text);
        if (!l.words.length) l.words = null;
        else l.text = l.words.map((w, i) => w.text + (w.space && i < l.words.length - 1 ? ' ' : '')).join('');
      }
    }
    timed.sort((a, b) => a.start - b.start);
    for (let i = 0; i < timed.length; i++) {
      const l = timed[i], nx = timed[i + 1];
      const lw = l.words && l.words[l.words.length - 1];
      let end = isFinite(l.end) && l.end > l.start ? l.end : (lw ? lw.end : (nx ? nx.start : l.start + 5));
      if (!l.words && nx && end > nx.start) end = nx.start;
      if (!l.words && nx && (!isFinite(l.end) || l.end <= l.start)) end = nx.start;
      l.end = end;
    }
    const out = timed.filter(l => l.text && l.text.trim()).map(l => ({
      start: r3(Math.max(0, l.start)), end: r3(Math.max(0, l.end)), text: l.text.trim(), section: l.section || null, bg: !!l.bg,
      words: l.words ? l.words.map(w => ({ text: w.text, start: r3(Math.max(0, w.start)), end: r3(Math.max(0, w.end)), space: w.space })) : null
    }));
    if (!out.length) return null;
    return { synced: true, kind: out.some(l => l.words) ? 'word' : 'line', lines: out };
  }

  /* ---------- public ---------- */
  function parse(raw, filename = '', layoutText = '', opts = {}) {
    const s = String(raw).replace(/^﻿/, '');
    const trimmed = s.trim();
    if (!trimmed) throw new Error('The file is empty');
    let lines;
    if (/\.lrc$/i.test(filename)) lines = parseTextLines(trimmed).lines;
    else if (/^[\[{]/.test(trimmed)) {
      let obj, ok = true;
      try { obj = JSON.parse(trimmed); } catch (e) {
        ok = false;
        if (/\[\d+:\d+/.test(trimmed) || !/^\{/.test(trimmed)) lines = parseTextLines(trimmed).lines;
        else throw new Error('Not valid JSON: ' + e.message);
      }
      if (ok) lines = fromJSON(obj, layoutText, opts.preferLayout);
    } else lines = parseTextLines(trimmed).lines;
    const res = finalize(lines, layoutText);
    if (!res) throw new Error('No lyrics found in this file');
    return res;
  }
  function plain(text) {
    return finalize(parseTextLines(text).lines.map(l => ({ ...l, start: NaN })), '');
  }
  function lrcTime(t) {
    t = Math.max(0, t);
    const m = Math.floor(t / 60), s = t - m * 60;
    return `${String(m).padStart(2, '0')}:${s.toFixed(2).padStart(5, '0')}`;
  }
  function shifted(lyr, offset) {
    const sh = t => r3(Math.max(0, t + (offset || 0)));
    return lyr.lines.map(l => ({ ...l, start: sh(l.start), end: sh(l.end), words: l.words ? l.words.map(w => ({ ...w, start: sh(w.start), end: sh(w.end) })) : null }));
  }
  // Same shape as word-timing JSON files: { lyrics:"[mm:ss.xx]line", words:[{text,start,end}] }
  function toJSON(lyr, offset, meta = {}) {
    const lines = shifted(lyr, offset);
    const text = [], words = [];
    for (const l of lines) {
      if (l.section) { text.push(`[${l.section}]`); words.push({ text: `[${l.section}]`, start: l.start, end: l.start }); }
      text.push(`[${lrcTime(l.start)}]${l.text}`);
      if (l.words) for (const w of l.words) words.push({ text: w.text, start: w.start, end: w.end });
    }
    const out = { title: meta.title || undefined, artist: meta.artist || undefined, lyrics: text.join('\n'), words };
    if (!words.filter(w => !isMarker(w.text)).length) out.lines = lines.map(l => ({ start: l.start, end: l.end, text: l.text }));
    return JSON.stringify(out, null, 2);
  }
  function toLRC(lyr, offset, meta = {}) {
    const lines = shifted(lyr, offset);
    const out = [];
    if (meta.title) out.push(`[ti:${meta.title}]`);
    if (meta.artist) out.push(`[ar:${meta.artist}]`);
    if (meta.album) out.push(`[al:${meta.album}]`);
    for (const l of lines) {
      if (l.words) out.push(`[${lrcTime(l.start)}]` + l.words.map((w, i) => `<${lrcTime(w.start)}>${w.text}${w.space && i < l.words.length - 1 ? ' ' : ''}`).join('') + ` <${lrcTime(l.words[l.words.length - 1].end)}>`);
      else out.push(`[${lrcTime(l.start)}]${l.text}`);
    }
    return out.join('\n');
  }
  function toText(lyr) {
    const out = [];
    for (const l of lyr.lines) { if (l.section) out.push(`[${l.section}]`); out.push(l.text); }
    return out.join('\n');
  }
  // ad-libs = anything in (round) or [square] brackets inside a line. Shown smaller, under the line.
  // adlibFlags(words) -> [true/false per word];  splitAdlibs("go (go) higher") -> ["go higher", "(go)"]
  function adlibFlags(words) {
    let depth = 0;
    return words.map(w => {
      const t = String(w.text || ''), open = (t.match(/[([]/g) || []).length, close = (t.match(/[)\]]/g) || []).length;
      const ad = depth > 0 || open > 0;
      depth = Math.max(0, depth + open - close);
      return ad;
    });
  }
  function splitAdlibs(text) {
    const ad = [];
    const main = String(text || '').replace(/\s*[([][^)\]]*(?:[)\]]|$)/g, m => { ad.push(m.trim()); return ' '; }).replace(/\s+/g, ' ').trim();
    return [main, ad.join(' ')];
  }
  return { parse, plain, toJSON, toLRC, toText, lrcTime, adlibFlags, splitAdlibs };
})();
if (typeof module !== 'undefined') module.exports = Lyrics;

const obj = JSON.parse(raw.replace(/^\uFEFF/,''));
let input = obj && obj.model && Array.isArray(obj.model.lines) ? obj.model : obj;
if (Array.isArray(input) && input.length && input.every(w => w && (w.word || w.text) && !w.words && (w.word || w.end != null) && !/\s/.test(String(w.word || w.text).trim()))) input = {words:input};
const rows = Array.isArray(input) ? input : input && (input.lines || input.segments);
if (Array.isArray(rows)) for (const line of rows) {
  if (line && Array.isArray(line.words) && line.words.length && !line.text)
    line.text = line.words.map(w => w && (w.text || w.word || '')).join(' ').trim();
}
const model = Lyrics.parse(JSON.stringify(input),'song.json');
if (!model.lines.some(l => l.text && l.text.trim())) return null;
return JSON.stringify({model,plain:model.lines.map(l=>l.text).join('\n')});
})
"""###
}
