import SwiftUI
import UniformTypeIdentifiers

// (1.2) Playlists that fill themselves by your rules, and playlists from a file. The rules stay on this iPhone, per account.
@MainActor final class SmartLists:ObservableObject {
    static let shared = SmartLists()
    @Published private(set) var lists = [SmartList]()
    private var account = Int.min
    private var key:String { "brewSmart.\(account)" }
    func open(_ id:Int?) {
        let id = id ?? -1; guard id != account else { return }
        account = id; made = [:]; lists = (UserDefaults.standard.data(forKey:key).flatMap { try? JSONDecoder().decode([SmartList].self,from:$0) }) ?? []
    }
    func save(_ l:SmartList) { if let i = lists.firstIndex(where:{ $0.id == l.id }) { lists[i] = l } else { lists.append(l) }; keep() }
    func drop(_ id:UUID) { lists.removeAll { $0.id == id }; keep() }
    /// worked out again only when something changed, or after half a minute
    private var made = [UUID:(key:Int,at:Date,list:SmartList,songs:[Song])]()
    func tracks(_ l:SmartList,_ p:Player) -> [Song] {
        var h = Hasher(); h.combine(p.songs.count); h.combine(p.likes.count); h.combine(p.recent.count); h.combine(p.plays.values.reduce(0,+)); let k = h.finalize()
        if let m = made[l.id], m.key == k, m.list == l, Date().timeIntervalSince(m.at) < 30 { return m.songs }
        let t = p.filled(l); made[l.id] = (k,Date(),l,t); return t
    }
    private func keep() { if let d = try? JSONEncoder().encode(lists) { UserDefaults.standard.set(d,forKey:key) } }
}
extension Player {
    func filled(_ l:SmartList) -> [Song] {
        l.fill(songs,now:Date().timeIntervalSince1970 * 1000) { SmartList.Facts(plays:plays[$0.id] ?? 0,last:recent[$0.id] ?? 0,liked:likes.contains($0.id)) }
    }
    var smartCards:[CollectionCard] {
        let all = SmartLists.shared.lists; if all.isEmpty { return [] }
        return all.map { l in let t = SmartLists.shared.tracks(l,self); return CollectionCard(id:"smart:" + l.id.uuidString,name:l.name,subtitle:String(localized:"Fills itself") + " · " + CollectionCard.count(t.count),tracks:t) }
    }
}
extension SmartRule.Kind {
    var name:LocalizedStringKey {
        switch self {
        case .artist: return "Artist is"; case .title: return "Title has"; case .album: return "Album has"; case .genre: return "Genre has"
        case .since: return "From the year"; case .until: return "Up to the year"; case .played: return "Played at least"; case .rarely: return "Played at most"
        case .lately: return "Heard in the last days"; case .away: return "Not heard for days"; case .fresh: return "Added in the last days"
        case .liked: return "Is liked"; case .unliked: return "Isn't liked"; case .lyrics: return "Has lyrics"
        }
    }
}
extension SmartList.Order {
    var name:LocalizedStringKey {
        switch self { case .newest: return "Newest first"; case .most: return "Most played first"; case .least: return "Least played first"; case .recent: return "Last heard first"; case .title: return "A–Z"; case .random: return "New mix every day" }
    }
}

/// what the Library and Settings open. Shown by the shelf itself
enum LibrarySheet:String,Identifiable {
    case new, order, smart, file, trash
    var id:String { rawValue }
    @MainActor @ViewBuilder var page:some View {
        switch self {
        case .new: NewPlaylistSheet()
        case .order: ReorderLists()
        case .smart: SmartListSheet(list:SmartList(),new:true)
        case .file: ListImportSheet()
        case .trash: TrashSheet()
        }
    }
}
struct SmartListSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @State var list:SmartList
    var new = false
    var saved:((UUID) -> Void)? = nil
    private var ready:Bool { !list.name.trimmingCharacters(in:.whitespaces).isEmpty && !list.said.isEmpty }
    var body:some View {
        let songs = p.filled(list)
        NavigationStack {
            Form {
                Section { TextField("Playlist name",text:$list.name).font(.brew(18,"ExtraBold")).accessibilityIdentifier("SmartName") }.listRowBackground(Color.mocha)
                Section {
                    if list.rules.count > 1 { Picker("Songs must fit",selection:$list.every) { Text("every rule").tag(true); Text("one of the rules").tag(false) } }
                    ForEach($list.rules) { $r in
                        VStack(alignment:.leading,spacing:8) {
                            HStack {
                                Picker("Rule",selection:$r.kind) { ForEach(SmartRule.Kind.allCases,id:\.self) { Text($0.name).tag($0) } }.labelsHidden().tint(Color.rose)
                                    .onChange(of:r.kind) { if r.kind.number { r.n = r.kind.usual } }
                                Spacer()
                                if list.rules.count > 1 { Button { list.rules.removeAll { $0.id == r.id } } label: { Image(systemName:"minus.circle.fill").font(.system(size:20)).foregroundStyle(Color.faded).frame(width:44,height:36) }.buttonStyle(.plain).accessibilityLabel("Remove rule") }
                            }
                            if r.kind.words { TextField("Several with a comma",text:$r.text).autocorrectionDisabled().font(.brew(16,"Bold")).accessibilityIdentifier("SmartWords") }
                            if r.kind.number {
                                HStack { TextField("Number",value:$r.n,format:.number.grouping(.never)).keyboardType(.numberPad).font(.brew(18,"ExtraBold")).monospacedDigit().frame(width:90)
                                    Stepper("Number",value:$r.n,in:0...9999).labelsHidden(); Spacer() }
                            }
                        }.padding(.vertical,2)
                    }
                    Button { list.rules.append(SmartRule()) } label: { Label("Add a rule",systemImage:"plus") }.foregroundStyle(Color.rose)
                }.listRowBackground(Color.mocha)
                Section {
                    Picker("Order",selection:$list.order) { ForEach(SmartList.Order.allCases,id:\.self) { Text($0.name).tag($0) } }
                    Picker("At most",selection:$list.most) { ForEach([25,50,100,250],id:\.self) { Text("\($0) songs").tag($0) }; Text("All that fit").tag(0) }
                }.listRowBackground(Color.mocha)
                Section {
                    ForEach(songs.prefix(6)) { s in TrackLabel(song:s) }
                    if songs.isEmpty { Text("No song fits yet.").foregroundStyle(Color.latte) }
                } header: { Text(CollectionCard.count(songs.count)).foregroundStyle(Color.pale) }.listRowBackground(Color.mocha)
            }
            .font(.brew(15)).foregroundStyle(Color.cream).scrollContentBackground(.hidden).background(Color.roast)
            .navigationTitle("Smart playlist").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Save") { list.name = String(list.name.trimmingCharacters(in:.whitespaces).prefix(120)); SmartLists.shared.save(list); Haptics.success(); saved?(list.id); dismiss() }.disabled(!ready) }
            }
        }.tint(.rose).presentationDetents([.large])
    }
}

/// A playlist from a file (M3U, CSV, text) or from pasted lines, matched with the songs you have.
struct ListImportSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""
    @State private var pick = false
    @State private var note:LocalizedStringKey = ""
    @State private var rows = [ListText.Row]()
    @State private var ids = [String]()
    @State private var missing = [ListText.Row]()
    @State private var all = false
    @State private var saving = false
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text("Brew finds the songs you already have and makes a playlist of them. It takes M3U, CSV and text files, or paste the lines here.").font(.brew(14)).foregroundStyle(Color.latte)
                    Button { pick = true } label: { Label("Choose a file",systemImage:"doc.badge.plus").font(.brew(16,"ExtraBold")).foregroundStyle(Color.ink).frame(maxWidth:.infinity,minHeight:50).background(Color.rose,in:Capsule()) }
                    TextEditor(text:$text).font(.brew(15)).frame(minHeight:130).scrollContentBackground(.hidden).padding(10).background(Color.mocha,in:RoundedRectangle(cornerRadius:14)).autocorrectionDisabled().accessibilityIdentifier("ImportText")
                        .overlay(alignment:.topLeading) { if text.isEmpty { Text(verbatim:"Juice WRLD - Lucid Dreams\nslayr - …").font(.brew(15)).foregroundStyle(Color.faded).padding(18).allowsHitTesting(false) } }
                    if note != "" { Text(note).font(.brew(14,"Bold")).foregroundStyle(Color.pale) }
                    if !rows.isEmpty {
                        Text("\(ids.count) of \(rows.count) songs found").font(.brew(20,"ExtraBold")).accessibilityIdentifier("ImportFound")
                        TextField("Playlist name",text:$name).modifier(BrewField())
                        ForEach(ids.prefix(5),id:\.self) { id in if let s = p.catalog.lookup[id] { TrackLabel(song:s) } }
                        if !missing.isEmpty {
                            Button { withAnimation(.snappy) { all.toggle() } } label: { HStack { Text("\(missing.count) you don't have"); Spacer(); Image(systemName:all ? "chevron.up" : "chevron.down") }.font(.brew(15,"Bold")).foregroundStyle(Color.latte).contentShape(Rectangle()) }
                            if all { ForEach(Array(missing.prefix(200).enumerated()),id:\.offset) { _,r in Text(verbatim:r.artist.isEmpty ? r.title : r.artist + " – " + r.title).font(.brew(14)).foregroundStyle(Color.latte).lineLimit(1) } }
                        }
                    }
                }.padding(20).foregroundStyle(Color.cream)
            }.buttonStyle(BrewPress()).background(Color.roast.ignoresSafeArea()).scrollDismissesKeyboard(.interactively)
            .navigationTitle("Playlist from a file").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Create") { make() }.disabled(ids.isEmpty || saving) }
            }
        }.tint(.rose)
        .task(id:text) { do { try await Task.sleep(for:.milliseconds(350)) } catch { return }; await look() }
        .fileImporter(isPresented:$pick,allowedContentTypes:[.plainText,.commaSeparatedText,.m3uPlaylist] + ["m3u","m3u8","csv","tsv"].compactMap { UTType(filenameExtension:$0) }) { r in
            guard case .success(let url) = r else { return }
            let open = url.startAccessingSecurityScopedResource(); defer { if open { url.stopAccessingSecurityScopedResource() } }
            guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size < 5_000_000, let d = try? Data(contentsOf:url), let t = String(data:d,encoding:.utf8) ?? String(data:d,encoding:.isoLatin1) else { note = "Brew can't read this file."; return }
            if name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
            text = t
        }
    }
    private func look() async {
        let t = text, songs = p.songs
        if t.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { rows = []; ids = []; missing = []; note = ""; return }
        let found = await Task.detached(priority:.userInitiated) { () -> ([ListText.Row],[String],[ListText.Row]) in let r = ListText.parse(t), m = ListText.match(r,songs); return (r,m.ids,m.missing) }.value
        guard !Task.isCancelled else { return }
        rows = found.0; ids = found.1; missing = found.2; note = rows.isEmpty ? "No songs in there. Try lines like Artist - Title." : ""
    }
    private func make() {
        saving = true
        let n = name.trimmingCharacters(in:.whitespaces)
        Task { if let m = await p.createPlaylist(n.isEmpty ? String(localized:"Imported playlist") : n,including:ids) { p.note("Playlist \u{201C}\(m.name)\u{201D} made"); dismiss() }; saving = false }
    }
}
