import Foundation
import SwiftUI

// Offline downloads (0.7). Songs are saved inside Brew (not in Files), with their cover, timed lyrics and
// bass map, so they play, show lyrics and react to the beat with no internet. The library itself is also kept, so Brew opens offline.
// (1.1) iOS itself carries the songs over (a background session), so they keep coming when Brew is closed or the iPhone is locked.
// The covers, lyrics and bass maps are small: Brew fetches them right after a song, or when it is opened next.
@MainActor final class Downloads:ObservableObject {
    static let shared = Downloads()
    struct Entry:Codable {
        var file:String
        var mime:String?
        var bytes:Int64
    }
    @Published private(set) var entries = [String:Entry]()
    @Published private(set) var working:String?
    @Published private(set) var waiting = [String]()
    @Published var offline = false
    /// What is needed to finish a song, also when Brew was closed in between. Travels with the download.
    struct Job:Codable { var id:String; var akey:String; var lyrics:Bool; var cover:String? }
    private var extras = [Job]() { didSet { if let d = try? JSONEncoder().encode(extras) { UserDefaults.standard.set(d,forKey:"brewDownloadExtras") } } }
    private var tidying = false
    private var batchDone = 0, failed = 0

    // Brew's own folder for downloads: Application Support/Brew Downloads, left out of iCloud backups.
    nonisolated static let folder:URL = {
        let base = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        var url = base.appendingPathComponent("Brew Downloads",isDirectory:true)
        try? FileManager.default.createDirectory(at:url.appendingPathComponent("covers",isDirectory:true),withIntermediateDirectories:true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()
    nonisolated static func coverURL(_ key:String,large:Bool) -> URL? {
        if key.hasPrefix("tog_") || key.hasPrefix("pic_") { return BrewFiles.coverURL(key,large:large) } // (build 32) a shared copy's cover, a picture chosen here
        if key.hasPrefix("l_") { return BrewFiles.coverURL(key,large:large) ?? (large ? BrewFiles.coverURL(key,large:false) : nil) }   // your own files' covers
        let url = folder.appendingPathComponent("covers/" + safe(key) + (large ? ".jpg" : ".t.jpg"))
        return FileManager.default.fileExists(atPath:url.path) ? url : nil
    }
    nonisolated static func localLyrics(_ id:String) -> Data? {
        try? Data(contentsOf:folder.appendingPathComponent(safe(id) + ".lyrics.json"))
    }
    nonisolated static func localBass(_ id:String) -> Data? {
        try? Data(contentsOf:folder.appendingPathComponent(safe(id) + ".bass.json"))
    }
    nonisolated static var libraryFile:URL { folder.appendingPathComponent("library.json") }
    nonisolated static func safe(_ text:String) -> String {
        String(text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? Character($0) : "_" })
    }
    private var indexFile:URL { Downloads.folder.appendingPathComponent("index.json") }

    init() {
        if let data = try? Data(contentsOf:indexFile),
           let saved = try? JSONDecoder().decode([String:Entry].self,from:data) {
            entries = saved.filter { FileManager.default.fileExists(atPath:Downloads.folder.appendingPathComponent($0.value.file).path) }
        }
        if let d = UserDefaults.standard.data(forKey:"brewDownloadExtras"), let e = try? JSONDecoder().decode([Job].self,from:d) { extras = e }
        // songs that were still on their way when Brew was closed
        Task { [weak self] in
            let ids = await Carrier.shared.running()
            guard let self else { return }
            for id in ids where !self.has(id) && !self.waiting.contains(id) { self.waiting.append(id) }
            await self.fetchExtras()
        }
    }
    func localBass(_ id:String) -> Data? { Downloads.localBass(id) }
    func has(_ id:String) -> Bool { entries[id] != nil }
    func busy(_ id:String) -> Bool { working == id || waiting.contains(id) }
    func file(_ id:String) -> (url:URL,mime:String?)? {
        guard let e = entries[id] else { return nil }
        return (Downloads.folder.appendingPathComponent(e.file),e.mime)
    }
    var count:Int { entries.count }
    var bytes:Int64 { entries.values.reduce(0) { $0 + $1.bytes } }
    var sizeText:String { ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file) }
    var active:Bool { working != nil || !waiting.isEmpty }

    func download(_ songs:[Song]) {
        let fresh = songs.filter { !has($0.id) && !busy($0.id) && !BrewFiles.isLocal($0.id) && $0.shared != true }   // your own files are on the iPhone already; a shared library only streams
        guard !fresh.isEmpty else { return }
        if !active { batchDone = 0; failed = 0 }
        waiting.append(contentsOf:fresh.map(\.id))
        let wifiOnly = UserDefaults.standard.bool(forKey:"brewWifiOnly")
        for song in fresh {
            var request = URLRequest(url:API.root.appendingPathComponent("m/" + song.akey))
            request.allowsCellularAccess = !wifiOnly
            for (k,v) in HTTPCookie.requestHeaderFields(with:HTTPCookieStorage.shared.cookies(for:API.root) ?? []) { request.setValue(v,forHTTPHeaderField:k) }
            Carrier.shared.take(request,Job(id:song.id,akey:song.akey,lyrics:song.hasLyrics == true,cover:song.cover))
        }
    }
    func cancelAll() {
        waiting.removeAll(); working = nil
        Carrier.shared.stop(nil)
    }
    func remove(_ songs:[Song]) {
        for song in songs {
            if waiting.contains(song.id) { waiting.removeAll { $0 == song.id }; Carrier.shared.stop(song.id) }
            guard let e = entries.removeValue(forKey:song.id) else { continue }
            try? FileManager.default.removeItem(at:Downloads.folder.appendingPathComponent(e.file))
            for extra in [".lyrics.json",".bass.json"] {
                try? FileManager.default.removeItem(at:Downloads.folder.appendingPathComponent(Downloads.safe(song.id) + extra))
            }
        }
        save()
    }
    // (6.9) by id: for cloud songs that left the cloud, and when an account with cloud songs signs out
    func remove(ids:[String]) {
        var changed = false
        for id in ids {
            if waiting.contains(id) { waiting.removeAll { $0 == id }; Carrier.shared.stop(id) }
            guard let e = entries.removeValue(forKey:id) else { continue }
            changed = true
            try? FileManager.default.removeItem(at:Downloads.folder.appendingPathComponent(e.file))
            for extra in [".lyrics.json",".bass.json"] {
                try? FileManager.default.removeItem(at:Downloads.folder.appendingPathComponent(Downloads.safe(id) + extra))
            }
            let key = "p-" + String(id.dropFirst())
            for large in [true,false] where BrewFiles.isCloud(id) {
                try? FileManager.default.removeItem(at:Downloads.folder.appendingPathComponent("covers/" + Downloads.safe(key) + (large ? ".jpg" : ".t.jpg")))
            }
        }
        if changed { save() }
    }
    func removeCloud() { remove(ids:entries.keys.filter { BrewFiles.isCloud($0) }) }
    var cloudIDs:[String] { entries.keys.filter { BrewFiles.isCloud($0) } }
    func removeAll() {
        cancelAll()
        let keep = ["library.json"]
        if let files = try? FileManager.default.contentsOfDirectory(at:Downloads.folder,includingPropertiesForKeys:nil) {
            for file in files where !keep.contains(file.lastPathComponent) && file.lastPathComponent != "covers" {
                try? FileManager.default.removeItem(at:file)
            }
        }
        entries.removeAll()
        save()
    }
    private func save() {
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to:indexFile,options:.atomic) }
    }
    // ---- called by the Carrier ----
    func began(_ id:String) { if waiting.contains(id) { working = id } }
    func arrived(_ job:Job,file:String,mime:String?,bytes:Int64) {
        guard waiting.contains(job.id) || !has(job.id) else { return }
        waiting.removeAll { $0 == job.id }; if working == job.id { working = nil }
        entries[job.id] = Entry(file:file,mime:mime,bytes:bytes)
        save(); batchDone += 1; extras.append(job)
        settle()
    }
    func lost(_ id:String) {
        guard waiting.contains(id) else { return }
        waiting.removeAll { $0 == id }; if working == id { working = nil }
        failed += 1; settle()
    }
    private func settle() {
        Task { await fetchExtras() }
        if waiting.isEmpty && batchDone > 0 { Haptics.success() }
    }
    // The extras are best effort: the song plays without them. What doesn't work now is tried again when Brew opens.
    private func fetchExtras() async {
        guard !tidying else { return }
        tidying = true; defer { tidying = false }
        // a job leaves the list only when it is done: iOS can stop Brew in the middle of it
        var tried = Set<String>(), missing = 0
        while missing < 4, let job = extras.first(where:{ !tried.contains($0.id) }) { // no internet: the rest later
            tried.insert(job.id)
            if has(job.id), !(await extra(job)) { missing += 1 } else { extras.removeAll { $0.id == job.id } }
        }
    }
    private func extra(_ job:Job) async -> Bool {
        var ok = true
        let lyr = Downloads.folder.appendingPathComponent(Downloads.safe(job.id) + ".lyrics.json"), bass = Downloads.folder.appendingPathComponent(Downloads.safe(job.id) + ".bass.json")
        if job.lyrics && !FileManager.default.fileExists(atPath:lyr.path) {
            do { try (try await API.call(API.lyricsPath(job.id))).write(to:lyr) } catch is URLError { ok = false } catch { }
        }
        if !BrewFiles.isCloud(job.id) && !FileManager.default.fileExists(atPath:bass.path) {
            do { try (try await API.call("/api/bass/" + job.id)).write(to:bass) } catch is URLError { ok = false } catch { }
        }
        if let key = job.cover {
            for large in [false,true] where Downloads.coverURL(key,large:large) == nil {
                let url = API.root.appendingPathComponent("m/c/" + key + (large ? "" : ".t"))
                do {
                    let got = try await URLSession.shared.data(from:url)
                    if (got.1 as? HTTPURLResponse)?.statusCode == 200 { try? got.0.write(to:Downloads.folder.appendingPathComponent("covers/" + Downloads.safe(key) + (large ? ".jpg" : ".t.jpg"))) }
                } catch { ok = false }
            }
        }
        return ok
    }
    nonisolated static func fileExtension(_ response:URLResponse) -> String {
        if let suggested = response.suggestedFilename, let dot = suggested.lastIndex(of:".") {
            let ext = suggested[suggested.index(after:dot)...].lowercased()
            if (1...5).contains(ext.count) && ext.allSatisfy({ $0.isLetter || $0.isNumber }) && ext != "bin" { return ext }
        }
        switch response.mimeType?.lowercased() ?? "" {
        case "audio/mpeg","audio/mp3": return "mp3"
        case "audio/mp4","audio/x-m4a","audio/m4a","audio/aac": return "m4a"
        case "audio/flac","audio/x-flac": return "flac"
        case "audio/wav","audio/x-wav","audio/wave": return "wav"
        case "audio/ogg": return "ogg"
        default: return "audio"
        }
    }
}

// (1.1) Hands songs to iOS, which downloads them on its own, one or two at a time, also when Brew isn't running. When Brew was
// closed, iOS starts it for a moment as soon as the songs are here (BrewDelegate).
final class Carrier:NSObject,URLSessionDownloadDelegate,@unchecked Sendable {
    static let shared = Carrier()
    static let name = "com.cukees.brew.downloads"
    var finished:(() -> Void)?   // iOS wants to hear when everything is put away (main thread only)
    private lazy var session:URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier:Carrier.name)
        c.sessionSendsLaunchEvents = true; c.isDiscretionary = false; c.httpMaximumConnectionsPerHost = 2; c.httpShouldSetCookies = false; c.timeoutIntervalForResource = 3 * 24 * 3600
        return URLSession(configuration:c,delegate:self,delegateQueue:nil)
    }()
    func wake() { _ = session }
    func take(_ request:URLRequest,_ job:Downloads.Job) {
        let t = session.downloadTask(with:request)
        t.taskDescription = (try? JSONEncoder().encode(job)).flatMap { String(data:$0,encoding:.utf8) }
        t.resume()
    }
    func running() async -> [String] { await session.allTasks.compactMap { Carrier.job($0)?.id } }
    func stop(_ id:String?) { session.getAllTasks { for t in $0 where id == nil || Carrier.job(t)?.id == id { t.cancel() } } }
    private static func job(_ t:URLSessionTask) -> Downloads.Job? { t.taskDescription.flatMap { $0.data(using:.utf8) }.flatMap { try? JSONDecoder().decode(Downloads.Job.self,from:$0) } }
    func urlSession(_ s:URLSession,downloadTask t:URLSessionDownloadTask,didWriteData:Int64,totalBytesWritten:Int64,totalBytesExpectedToWrite:Int64) {
        if didWriteData == totalBytesWritten, let j = Carrier.job(t) { Task { @MainActor in Downloads.shared.began(j.id) } }
    }
    func urlSession(_ s:URLSession,downloadTask t:URLSessionDownloadTask,didFinishDownloadingTo temp:URL) {
        // the file is only there until this returns
        guard let j = Carrier.job(t), let r = t.response as? HTTPURLResponse, r.statusCode == 200 else { return } // didComplete tells
        guard r.mimeType?.hasPrefix("text/") != true else { Task { @MainActor in Downloads.shared.lost(j.id) }; return }
        let name = Downloads.safe(j.id) + "." + Downloads.fileExtension(r), target = Downloads.folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at:target)
        guard (try? FileManager.default.moveItem(at:temp,to:target)) != nil else { Task { @MainActor in Downloads.shared.lost(j.id) }; return } // no room left
        let bytes = (try? FileManager.default.attributesOfItem(atPath:target.path)[.size] as? NSNumber)?.int64Value ?? 0, mime = r.mimeType
        Task { @MainActor in Downloads.shared.arrived(j,file:name,mime:mime,bytes:bytes) }
    }
    func urlSession(_ s:URLSession,task t:URLSessionTask,didCompleteWithError error:Error?) {
        guard let j = Carrier.job(t) else { return }
        let ok = error == nil && (t.response as? HTTPURLResponse)?.statusCode == 200
        if !ok { Task { @MainActor in Downloads.shared.lost(j.id) } }
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession s:URLSession) {
        Task { @MainActor in let f = Carrier.shared.finished; Carrier.shared.finished = nil; f?() }
    }
}

// The round download button on album, playlist and artist pages.
struct DownloadButton:View {
    @EnvironmentObject private var p:Player
    let tracks:[Song]
    @ObservedObject private var dl = Downloads.shared
    var body:some View {
        let tracks = self.tracks.filter { !BrewFiles.isLocal($0.id) && $0.shared != true }   // (6.9) a mixed album: only its cloud songs download
        let saved = tracks.filter { dl.has($0.id) }.count
        let busy = tracks.contains { dl.busy($0.id) }
        let all = !tracks.isEmpty && saved == tracks.count
        if !tracks.isEmpty { Button {
            if all { p.ask = Ask(title:"Remove these downloads from your iPhone?",button:"Remove downloads") { [tracks] in Downloads.shared.remove(tracks) } }
            else if busy { dl.cancelAll() }
            else { dl.download(tracks); Haptics.tap() }
        } label: {
            ZStack {
                if busy {
                    Circle().stroke(Color.rose.opacity(0.22),lineWidth:3)
                    Circle().trim(from:0,to:CGFloat(saved)/CGFloat(max(1,tracks.count)))
                        .stroke(Color.rose,style:StrokeStyle(lineWidth:3,lineCap:.round)).rotationEffect(.degrees(-90))
                    Image(systemName:"stop.fill").font(.system(size:10,weight:.bold)).foregroundStyle(Color.rose)
                } else {
                    Image(systemName:all ? "arrow.down.circle.fill" : "arrow.down.circle")
                        .font(.system(size:26,weight:.semibold))
                        .foregroundStyle(all ? Color.rose : Color.cream)
                }
            }.frame(width:28,height:28).frame(width:44,height:44).contentShape(Rectangle())
            .animation(.snappy(duration:0.25),value:saved)
        }
        .accessibilityLabel(all ? "Remove downloads" : busy ? "Stop downloading" : "Download") }
    }
}

// A tiny pink arrow next to downloaded songs.
struct DownloadMark:View {
    let id:String
    @ObservedObject private var dl = Downloads.shared
    var body:some View {
        if dl.has(id) {
            Image(systemName:"arrow.down.circle.fill").font(.system(size:11,weight:.bold)).foregroundStyle(Color.rose)
        } else if dl.working == id {
            ProgressView().controlSize(.mini).tint(Color.rose)
        } else if BrewFiles.isCloud(id) {
            // (6.9) in your cloud, not on this iPhone: it streams
            Image(systemName:"cloud").font(.system(size:10,weight:.bold)).foregroundStyle(Color.faded).accessibilityLabel("In your cloud")
        }
    }
}

// Settings → Downloads.
struct DownloadSettings:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var dl = Downloads.shared
    @AppStorage("brewWifiOnly") private var wifiOnly = false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Downloads").font(.brew(20,"ExtraBold"))
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    VStack(alignment:.leading,spacing:3) {
                        Text("\(dl.count) \(dl.count == 1 ? "song" : "songs") on this iPhone")
                        Text(dl.sizeText).font(.brew(13)).foregroundStyle(Color.latte)
                    }
                    Spacer()
                    if dl.active { ProgressView().tint(Color.rose) }
                }
                Toggle("Download on Wi-Fi only",isOn:$wifiOnly)
                Button {
                    dl.download(p.songs.filter { p.likes.contains($0.id) })
                } label: { Label(p.own ? "Download liked cloud songs" : "Download all liked songs",systemImage:"heart.circle") }
                if dl.count > 0 {
                    Button("Remove all downloads",role:.destructive) { p.ask = Ask(title:"Remove all \(dl.count) downloaded songs?",button:"Remove all") { Downloads.shared.removeAll() } }
                }
                Text("Downloaded songs play with no internet, with their lyrics and cover. They keep coming when Brew is closed. Find them in Library → Downloads, or tap ⬇︎ on any album or playlist.").font(.brew(13)).foregroundStyle(Color.latte)
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
        }
    }
}

// Library → Downloads.
struct DownloadsPage:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var dl = Downloads.shared
    var body:some View {
        let songs = p.songs.filter { dl.has($0.id) }
        if songs.isEmpty {
            BearEmpty(title:"No downloads yet",text:"Tap ⬇︎ on an album or playlist, or Download in a song's ⋯ menu. Downloaded songs play with no internet.")
        } else {
            HStack {
                Text("\(songs.count) \(songs.count == 1 ? "song" : "songs") · \(dl.sizeText)").font(.brew(13)).foregroundStyle(Color.latte)
                Spacer()
                Button { p.begin(songs,at:0,from:"Downloads",shuffle:true) } label: { Glyph("shuffle").frame(width:44,height:44) }
                    .accessibilityLabel("Shuffle downloads")
            }
            SongRows(tracks:songs,label:"Downloads")
        }
    }
}

// Home, when Brew opened without internet.
struct OfflineBanner:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var dl = Downloads.shared
    @ObservedObject private var net = Net.shared
    var body:some View {
        if dl.offline || !net.online {
            HStack(spacing:10) {
                Image(systemName:"wifi.slash").font(.system(size:15,weight:.bold)).foregroundStyle(Color.pale)
                VStack(alignment:.leading,spacing:2) {
                    Text("You're offline").font(.brew(14,"ExtraBold"))
                    Text(p.own ? "Your songs on this iPhone still play." : dl.count > 0 ? "Your \(dl.count) downloaded songs still play." : "Download songs to play them without internet.")
                        .font(.brew(12.5)).foregroundStyle(Color.latte)
                }
                Spacer(minLength:0)
                if !p.own && dl.count > 0 {
                    Button { p.begin(p.songs.filter { dl.has($0.id) },at:0,from:"Downloads",shuffle:true) } label: { Text("Play").font(.brew(13,"ExtraBold")).foregroundStyle(Color.ink).padding(.horizontal,14).padding(.vertical,8).background(Color.rose,in:Capsule()) }
                }
            }.padding(12).background(Color.mocha,in:RoundedRectangle(cornerRadius:14)).padding(.bottom,14)
            .transition(.opacity.combined(with:.move(edge:.top)))
        }
    }
}
