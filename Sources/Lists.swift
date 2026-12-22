import SwiftUI

// (1.0.1) A playlist as a list of song names behind a link (cukees.com/p/…). Never a music file. Whoever opens the link sees
// the names and can take the list into their own Brew: the songs they have play, the others join once they are added.
struct SharedList:Identifiable,Decodable {
    struct Line:Decodable { let t:String; let a:String }
    let id:String, name:String, by:String
    let songs:[Line]
}
struct ListLink:Identifiable { let id = UUID(); let name:String; let url:URL }

@MainActor final class SongLists:ObservableObject {
    static let shared = SongLists()
    @Published var incoming:SharedList?
    @Published var link:ListLink?
    @Published var busy = false
    /// songs a playlist still waits for: playlist id → title and artist
    private var waiting:[String:[[String]]] {
        get { UserDefaults.standard.dictionary(forKey:"brewWaiting") as? [String:[[String]]] ?? [:] }
        set { UserDefaults.standard.set(newValue,forKey:"brewWaiting") }
    }
    func share(_ mix:Mix,songs:[Song],player p:Player) async {
        guard !busy, !songs.isEmpty else { return }
        busy = true; defer { busy = false }
        do {
            let data = try await API.call("/api/lists",["name":mix.name,"src":String(mix.id.prefix(80)),"songs":songs.prefix(1000).map { ["t":$0.title,"a":$0.artist] }])
            guard let j = try JSONSerialization.jsonObject(with:data) as? [String:Any], let s = j["url"] as? String, let url = URL(string:s) else { return }
            link = ListLink(name:mix.name,url:url)
        } catch { p.message = error.localizedDescription }
    }
    func open(_ id:String,player p:Player) async {
        guard id.range(of:"^[a-z0-9]{8,24}$",options:.regularExpression) != nil else { return }
        do { incoming = try JSONDecoder().decode(SharedList.self,from:try await API.call("/api/lists/" + id)) }
        catch { p.message = error.localizedDescription }
    }
    static func key(_ title:String,_ artist:String) -> String {
        let first = artist.components(separatedBy:CharacterSet(charactersIn:",&;")).first ?? artist
        return BrewFiles.nrm(title) + "|" + BrewFiles.nrm(first)
    }
    static func mine(_ songs:[Song]) -> [String:Song] {
        var m = [String:Song](); for s in songs where m[key(s.title,s.artist)] == nil { m[key(s.title,s.artist)] = s }
        return m
    }
    func take(_ list:SharedList,player p:Player) async {
        let mine = Self.mine(p.songs), have = list.songs.compactMap { mine[Self.key($0.t,$0.a)]?.id }
        guard let mix = await p.createPlaylist(list.name,including:have) else { return }
        let missing = list.songs.filter { mine[Self.key($0.t,$0.a)] == nil }.map { [$0.t,$0.a] }
        if !missing.isEmpty { waiting[mix.id] = missing }
        incoming = nil
    }
    /// called when the library changed: songs that arrived join the playlists that were waiting for them
    func fill(_ p:Player) {
        guard !waiting.isEmpty else { return }
        let mine = Self.mine(p.songs)
        for (id,rows) in waiting {
            guard let mix = p.mixes.first(where:{ $0.id == id }) else { continue }
            let got = rows.compactMap { mine[Self.key($0[0],$0[1])]?.id }.filter { !mix.ids.contains($0) }
            let left = rows.filter { mine[Self.key($0[0],$0[1])] == nil }
            guard left.count != rows.count else { continue }
            waiting[id] = left.isEmpty ? nil : left
            if !got.isEmpty { Task { await p.editPlaylist(id,ids:mix.ids + got) } }
        }
    }
}

struct IncomingListSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    let list:SharedList
    @State private var adding = false
    var body:some View {
        let mine = SongLists.mine(p.songs), have = list.songs.filter { mine[SongLists.key($0.t,$0.a)] != nil }.count
        NavigationStack {
            List {
                Section {
                    VStack(alignment:.leading,spacing:6) {
                        Text(list.name).font(.brew(24,"ExtraBold")).foregroundStyle(Color.cream)
                        Text("Shared by @\(list.by)").font(.brew(14)).foregroundStyle(Color.latte)
                        Text("You have \(have) of \(list.songs.count) songs. The others join the playlist once you add them to Brew.").font(.brew(14)).foregroundStyle(Color.latte)
                    }
                }.listRowBackground(Color.clear)
                Section {
                    ForEach(Array(list.songs.enumerated()),id:\.offset) { _,s in
                        if let song = mine[SongLists.key(s.t,s.a)] { TrackLabel(song:song) }
                        else {
                            VStack(alignment:.leading,spacing:2) { Text(s.t).font(.brew(15,"Bold")); Text(s.a).font(.brew(13)).foregroundStyle(Color.latte) }.opacity(0.55)
                        }
                    }
                }.listRowBackground(Color.mocha)
            }
            .scrollContentBackground(.hidden).background(Color.roast).foregroundStyle(Color.cream)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Not now") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Add playlist") { adding = true; Task { await SongLists.shared.take(list,player:p); Haptics.success(); dismiss() } }.disabled(adding) }
            }
        }.tint(.rose)
    }
}
struct ListLinkSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    let link:ListLink
    var body:some View {
        VStack(spacing:16) {
            Image("WelcomeBear").resizable().scaledToFit().frame(width:84,height:84).clipShape(RoundedRectangle(cornerRadius:24))
            Text(link.name).font(.brew(22,"ExtraBold")).multilineTextAlignment(.center)
            Text("Anyone with this link sees the song names and can take the list into their own Brew. Your music files are never shared.").font(.brew(14)).foregroundStyle(Color.latte).multilineTextAlignment(.center)
            ShareLink(item:link.url) { Label("Share the link",systemImage:"square.and.arrow.up").font(.brew(17,"ExtraBold")).frame(maxWidth:.infinity).padding().background(Color.rose,in:Capsule()).foregroundStyle(Color.ink) }
            Button("End this link") {
                Task { _ = try? await API.call("/api/lists/" + link.url.lastPathComponent,method:"DELETE"); p.note(String(localized:"The link no longer works.")); dismiss() }
            }.font(.brew(15,"Bold")).foregroundStyle(Color.latte)
        }.padding(26).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.roast.ignoresSafeArea()).foregroundStyle(Color.cream)
        .presentationDetents([.medium]).presentationCornerRadius(28)
    }
}
/// both sheets, hung on the top of the app
struct ListSheets:ViewModifier {
    @EnvironmentObject private var p:Player
    @ObservedObject private var lists = SongLists.shared
    func body(content:Content) -> some View {
        content
            .background(Color.clear.sheet(item:$lists.incoming) { IncomingListSheet(list:$0).environmentObject(p) })
            .background(Color.clear.sheet(item:$lists.link) { ListLinkSheet(link:$0).environmentObject(p) })
            .onChange(of:p.songs.count) { SongLists.shared.fill(p) }
    }
}
