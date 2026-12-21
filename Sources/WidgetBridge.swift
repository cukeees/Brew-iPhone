import UIKit
import WidgetKit

// Keeps the Home Screen widgets up to date (0.7): what's playing, its cover, and your recent songs.
@MainActor final class WidgetBridge {
    static let shared = WidgetBridge()
    private var lastNow = ""
    private var lastRecent = ""
    private var snapshot = BrewShared.Snapshot(now:nil,recent:[])
    private var fetching = Set<String>()
    private var recentSongs = [Song]()

    func clear() {
        recentSongs = []; lastNow = ""; lastRecent = ""
        snapshot = BrewShared.Snapshot(now:nil,recent:[])
        BrewShared.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
    // A small square copy of the playing cover.
    func saveCover(_ image:UIImage,key:String) {
        guard let url = BrewShared.imageFile(Downloads.safe(key) + ".jpg") else { return }
        if FileManager.default.fileExists(atPath:url.path) { return }
        try? FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        let side:CGFloat = 320
        let renderer = UIGraphicsImageRenderer(size:CGSize(width:side,height:side))
        let small = renderer.image { _ in image.draw(in:CGRect(x:0,y:0,width:side,height:side)) }
        try? small.jpegData(compressionQuality:0.82)?.write(to:url,options:.atomic)
        lastNow = ""
    }
    func update(now song:Song?,playing:Bool,line:String?) {
        guard BrewShared.folder != nil else { return }
        let now = song.map { BrewShared.Now(id:$0.id,title:$0.title,artist:$0.artist,playing:playing,cover:coverFile($0.cover),line:line) }
        let key = "\(now?.id ?? "")|\(playing)|\(now?.cover ?? "")"
        snapshot.now = now
        guard key != lastNow else { return }
        lastNow = key
        BrewShared.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind:"BrewNow")
    }
    func update(recent songs:[Song]) {
        guard BrewShared.folder != nil else { return }
        recentSongs = Array(songs.prefix(6))
        let list = songs.prefix(6).map { BrewShared.Recent(id:$0.id,title:$0.title,artist:$0.artist,cover:coverFile($0.cover)) }
        let key = list.map { $0.id + ($0.cover ?? "") }.joined(separator:",")
        snapshot.recent = Array(list)
        for song in songs.prefix(6) { if let cover = song.cover { fetchCover(cover) } }
        guard key != lastRecent else { return }
        lastRecent = key
        BrewShared.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind:"BrewRecent")
    }
    private func coverFile(_ key:String?) -> String? {
        guard let key, let url = BrewShared.imageFile(Downloads.safe(key) + ".jpg"),
              FileManager.default.fileExists(atPath:url.path) else { return nil }
        return url.lastPathComponent
    }
    // Small covers for the recent songs: from downloads, else from the web.
    private func fetchCover(_ key:String) {
        guard let url = BrewShared.imageFile(Downloads.safe(key) + ".jpg"),
              !FileManager.default.fileExists(atPath:url.path), fetching.insert(key).inserted else { return }
        Task {
            defer { fetching.remove(key) }
            var data:Data?
            if let local = Downloads.coverURL(key,large:false) { data = try? Data(contentsOf:local) }
            if data == nil, let got = try? await URLSession.shared.data(from:API.root.appendingPathComponent("m/c/" + key + ".t")),
               (got.1 as? HTTPURLResponse)?.statusCode == 200 { data = got.0 }
            guard let data, let image = UIImage(data:data) else { return }
            saveCover(image,key:key)
            lastRecent = ""
            update(recent:recentSongs)
        }
    }
}
