import AppIntents
import Foundation

// Shared by the app and the widgets (0.7). The app writes what's playing and your recent songs into
// a shared App Group folder; the widgets read it. Without the App Group (see the guide) the widgets
// simply show "Open Brew".
enum BrewShared {
    static let group = "group.com.cukees.brew"
    static var folder:URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group) }
    struct Now:Codable {
        var id:String
        var title:String
        var artist:String
        var playing:Bool
        var cover:String?
        var line:String?
    }
    struct Recent:Codable {
        var id:String
        var title:String
        var artist:String
        var cover:String?
    }
    struct Snapshot:Codable {
        var now:Now?
        var recent:[Recent]
    }
    static func load() -> Snapshot? {
        guard let folder, let data = try? Data(contentsOf:folder.appendingPathComponent("widget.json")) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self,from:data)
    }
    static func save(_ snapshot:Snapshot) {
        guard let folder, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to:folder.appendingPathComponent("widget.json"),options:.atomic)
    }
    static func imageFile(_ name:String) -> URL? {
        folder?.appendingPathComponent("covers",isDirectory:true).appendingPathComponent(name)
    }
}

// Play/pause and next from the widgets. iOS runs these inside the Brew app (audio intents),
// where the player hooks itself up to BrewRemote.
@MainActor enum BrewRemote {
    static var handler:((String) -> Void)?
    static func run(_ command:String) { handler?(command) }
}
struct BrewTogglePlayback:AudioPlaybackIntent {
    static var title:LocalizedStringResource = "Play or pause Brew"
    func perform() async throws -> some IntentResult {
        await BrewRemote.run("toggle")
        return .result()
    }
}
struct BrewStartShuffle:AudioPlaybackIntent { // (1.2) buttons for Control Center, the Lock Screen and the Action button
    static var title:LocalizedStringResource = "Shuffle Brew"
    func perform() async throws -> some IntentResult { await BrewRemote.run("shuffle"); return .result() }
}
struct BrewStartLiked:AudioPlaybackIntent {
    static var title:LocalizedStringResource = "Play Liked Songs"
    func perform() async throws -> some IntentResult { await BrewRemote.run("liked"); return .result() }
}
struct BrewNextSong:AudioPlaybackIntent {
    static var title:LocalizedStringResource = "Next song in Brew"
    func perform() async throws -> some IntentResult {
        await BrewRemote.run("next")
        return .result()
    }
}
