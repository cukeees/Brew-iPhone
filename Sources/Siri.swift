import AppIntents
import CoreSpotlight
import SwiftUI

// (1.0.1) Siri and Shortcuts: "Play my liked songs in Brew", "Shuffle Brew", "Play <song> in Brew". They run in the app in
// the background (audio intents), like the widget buttons, and work with the library that is on this iPhone.
@MainActor enum BrewVoice {
    /// set by Player: starts "liked", "shuffle", "recent" or "song:<id>"; false = nothing to play
    static var start:((String) async -> Bool)?
    /// set by Player: the songs Siri may name
    static var songs:() -> [Song] = { [] }
}
enum BrewVoiceProblem:Error,CustomLocalizedStringResourceConvertible {
    case nothing
    var localizedStringResource:LocalizedStringResource { "Open Brew, sign in and add some songs first." }
}
enum BrewMixChoice:String,AppEnum {
    case liked,shuffle,recent
    static let typeDisplayRepresentation:TypeDisplayRepresentation = "Mix"
    static let caseDisplayRepresentations:[BrewMixChoice:DisplayRepresentation] = [.liked:"Liked Songs",.shuffle:"Everything, shuffled",.recent:"Recently played"]
}
struct BrewPlayMix:AudioPlaybackIntent {
    static let title:LocalizedStringResource = "Play a mix in Brew"
    static let description = IntentDescription("Plays your liked songs, everything shuffled, or what you heard last.")
    @Parameter(title:"Mix",default:.liked) var mix:BrewMixChoice
    init() {}
    init(_ mix:BrewMixChoice) { self.mix = mix }
    func perform() async throws -> some IntentResult {
        let ok = await BrewVoice.start?(mix.rawValue) ?? false
        guard ok else { throw BrewVoiceProblem.nothing }
        return .result()
    }
}
struct BrewSongEntity:AppEntity {
    static let typeDisplayRepresentation:TypeDisplayRepresentation = "Song"
    static let defaultQuery = BrewSongQuery()
    let id:String   // one per line: the App Intents tool can't read "let a, b, c"
    let title:String
    let artist:String
    var displayRepresentation:DisplayRepresentation { DisplayRepresentation(title:"\(title)",subtitle:"\(artist)") }
    init(_ s:Song) { id = s.id; title = s.title; artist = s.artist }
}
struct BrewSongQuery:EntityStringQuery {
    func entities(for ids:[String]) async throws -> [BrewSongEntity] {
        let want = Set(ids); return await MainActor.run { BrewVoice.songs().filter { want.contains($0.id) }.map(BrewSongEntity.init) }
    }
    func entities(matching text:String) async throws -> [BrewSongEntity] {
        let q = BrewFiles.nrm(text)
        return await MainActor.run { BrewVoice.songs().filter { BrewFiles.nrm($0.title + $0.artist).contains(q) }.prefix(30).map(BrewSongEntity.init) }
    }
    func suggestedEntities() async throws -> [BrewSongEntity] { await MainActor.run { BrewVoice.songs().prefix(300).map(BrewSongEntity.init) } }
}
struct BrewPlaySong:AudioPlaybackIntent {
    static let title:LocalizedStringResource = "Play a song in Brew"
    @Parameter(title:"Song") var song:BrewSongEntity
    func perform() async throws -> some IntentResult {
        let ok = await BrewVoice.start?("song:" + song.id) ?? false
        guard ok else { throw BrewVoiceProblem.nothing }
        return .result()
    }
}
struct BrewShortcuts:AppShortcutsProvider {
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:BrewPlayMix(.liked),phrases:["Play my liked songs in \(.applicationName)","Play my favourites in \(.applicationName)"],shortTitle:"Liked Songs",systemImageName:"heart.fill")
        AppShortcut(intent:BrewPlayMix(.shuffle),phrases:["Shuffle \(.applicationName)","Shuffle my music in \(.applicationName)"],shortTitle:"Shuffle all",systemImageName:"shuffle")
        AppShortcut(intent:BrewPlaySong(),phrases:["Play \(\.$song) in \(.applicationName)"],shortTitle:"Play a song",systemImageName:"music.note")
        AppShortcut(intent:BrewTogglePlayback(),phrases:["Pause \(.applicationName)","Play or pause \(.applicationName)"],shortTitle:"Play or pause",systemImageName:"playpause.fill")
    }
}

// (1.0.1) Your songs, albums and playlists in the iPhone's own search (swipe down on the Home Screen). The list stays on
// this iPhone, and it's cleared when you sign out.
@MainActor final class PhoneSearch {
    static let shared = PhoneSearch()
    private var last = 0, task:Task<Void,Never>?, writing:Task<Void,Never>?
    func update(_ p:Player) {
        guard CSSearchableIndex.isIndexingAvailable(), !p.preview, !p.visitor, p.signedIn else { return }
        task?.cancel()
        task = Task { [weak p] in
            do { try await Task.sleep(for:.seconds(4)) } catch { return }   // after the app has settled
            guard let p, p.signedIn, let self = Optional(PhoneSearch.shared) else { return }
            let songs = Array(p.songs.prefix(8000)), albums = p.catalog.albums, mixes = p.mixes
            var h = Hasher()
            for s in songs { h.combine(s.id); h.combine(s.title); h.combine(s.artist); h.combine(s.cover) }
            for m in mixes { h.combine(m.id); h.combine(m.name) }
            let key = h.finalize()
            guard key != self.last else { return }
            let lines = songs.map { (id:"song:" + $0.id,title:$0.title,sub:$0.artist + (($0.m.album ?? "").isEmpty ? "" : " · " + ($0.m.album ?? "")),cover:$0.cover) }
                + albums.map { (id:"card:" + $0.id,title:$0.name,sub:$0.subtitle,cover:$0.faceSong?.cover) }
                + mixes.map { (id:"card:mix:" + $0.id,title:$0.name,sub:String(localized:"Playlist"),cover:nil as String?) }
            self.writing?.cancel()
            let work = Task.detached(priority:.utility) {
                let index = CSSearchableIndex.default()
                try? await index.deleteSearchableItems(withDomainIdentifiers:["brew"])
                var start = 0
                while start < lines.count, !Task.isCancelled {
                    let items = lines[start..<min(start + 200,lines.count)].map { l -> CSSearchableItem in
                        let a = CSSearchableItemAttributeSet(contentType:.audio)
                        a.title = l.title; a.contentDescription = l.sub; a.artist = l.sub; a.keywords = [l.title,l.sub,"Brew"]
                        if let c = l.cover, let url = BrewFiles.coverURL(c,large:false) { a.thumbnailURL = url }
                        return CSSearchableItem(uniqueIdentifier:l.id,domainIdentifier:"brew",attributeSet:a)
                    }
                    try? await index.indexSearchableItems(Array(items))
                    start += 200
                }
            }
            self.writing = work
            await work.value
            if !Task.isCancelled { self.last = key }
        }
    }
    /// signing out: stop writing first, then empty the list once the last piece is written
    func clear() {
        task?.cancel(); writing?.cancel(); last = 0
        let work = writing; writing = nil
        CSSearchableIndex.default().deleteAllSearchableItems { _ in }
        guard let work else { return }
        Task { await work.value; if self.last == 0 { try? await CSSearchableIndex.default().deleteAllSearchableItems() } }
    }
}

extension Player {
    /// Called once at launch: what Siri and Shortcuts can start
    func hookVoice() {
        BrewVoice.songs = { [weak self] in self?.songs ?? [] }
        BrewVoice.start = { [weak self] what in
            guard let self else { return false }
            if !self.signedIn { await self.refresh() }
            if self.hostControls() { return false }
            let songs = self.songs
            switch what {
            case "shuffle":
                guard !songs.isEmpty else { return false }
                self.begin(songs,at:0,from:"Brew",shuffle:true)
            case "recent":
                let list = self.recent.keys.sorted { self.recent[$0,default:0] > self.recent[$1,default:0] }.prefix(50).compactMap { self.catalog.lookup[$0] }
                guard !list.isEmpty else { return false }
                self.begin(list,at:0,from:"Recently played")
            case "liked":
                let list = songs.filter { self.likes.contains($0.id) }.sorted { self.likedAt[$0.id,default:0] > self.likedAt[$1.id,default:0] }
                guard !list.isEmpty else { return false }
                self.begin(list,at:0,from:"Liked Songs")
            default:
                guard what.hasPrefix("song:"), let i = songs.firstIndex(where:{ $0.id == what.dropFirst(5) }) else { return false }
                self.begin(songs,at:i,from:"Songs")
            }
            return true
        }
    }
}
