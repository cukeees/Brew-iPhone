import SwiftUI
import PhotosUI

// (1.0.1) Library check: duplicates, missing covers, missing lyrics, and covers that were stored more than once.
extension MyMusic {
    /// The same title and artist with (nearly) the same length: copies of one recording. Another album's or a longer version isn't listed.
    var twins:[[Item]] {
        var groups = [String:[Item]]()
        for i in saved.items { groups[i.fp,default:[]].append(i) }
        var out = [[Item]]()
        for g in groups.values where g.count > 1 {
            var left = g.sorted { $0.added < $1.added }
            while let first = left.first {
                let same = left.filter { abs($0.duration - first.duration) < 1.2 && nrmAlbum($0) == nrmAlbum(first) }
                if same.count > 1 { out.append(same.sorted { ($0.lyrics ? 1 : 0,$0.bytes) > ($1.lyrics ? 1 : 0,$1.bytes) }) }
                left.removeAll { x in same.contains { $0.id == x.id } }
            }
        }
        return out.sorted { $0[0].title.localizedStandardCompare($1[0].title) == .orderedAscending }
    }
    private func nrmAlbum(_ i:Item) -> String { MyMusic.nrm(i.album) }
    /// Covers that are the same picture: copy → the one to use instead. Nothing changes until `useCovers`.
    func sameCovers() async -> [String:String] {
        while working { try? await Task.sleep(for:.milliseconds(150)) }
        let owner = account
        let keys = Array(NSOrderedSet(array:saved.items.compactMap(\.cover)).array as? [String] ?? [])
        let same = await CoverPrints.shared.twins(keys)
        return owner == account ? same : [:]
    }
}
struct CheckupSheet:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var mine = MyMusic.shared
    @Environment(\.dismiss) private var dismiss
    @State private var same:[String:String]?
    @State private var shared = 0
    @State private var looking = false
    @State private var found = 0
    @State private var drawing = false
    @State private var painted = 0
    @State private var editing:Song?
    @State private var deleting:[MyMusic.Item]?
    var body:some View {
        let twins = mine.twins
        let bare = p.songs.filter { MyMusic.isLocal($0.id) && $0.cover == nil }
        let mute = p.songs.filter { MyMusic.isLocal($0.id) && $0.hasLyrics != true }
        NavigationStack {
            List {
                Section {
                    if let same, !same.isEmpty {
                        Text("\(same.count) covers are stored more than once. Songs with the same picture can share one; the sharpest stays.").font(.brew(14)).foregroundStyle(Color.latte)
                        Button { mine.useCovers(same); shared = same.count; self.same = [:]; p.applyOwn(changed:true); Haptics.success() } label: {
                            Label("Share covers",systemImage:"photo.on.rectangle").font(.brew(15,"ExtraBold")).foregroundStyle(Color.rose)
                        }
                    } else { row("photo.on.rectangle",same == nil ? "Looking at your covers…" : shared > 0 ? "\(shared) covers now share a picture." : "Every cover is stored once",done:same != nil) }
                }.listRowBackground(Color.mocha)
                Section("Songs you have twice") {
                    if twins.isEmpty { row("checkmark.circle.fill","No duplicates",done:true) }
                    ForEach(twins,id:\.first!.id) { g in
                        VStack(alignment:.leading,spacing:8) {
                            Text(g[0].title).font(.brew(15,"Bold")).foregroundStyle(Color.cream)
                            Text(g[0].artist + " · \(g.count)×").font(.brew(13)).foregroundStyle(Color.latte)
                            Button("Keep the best copy") {
                                deleting = g
                            }.font(.brew(14,"ExtraBold")).foregroundStyle(Color.rose)
                        }
                    }
                }.listRowBackground(Color.mocha)
                Section("No cover") {
                    if bare.isEmpty { row("checkmark.circle.fill","Every song has a cover",done:true) }
                    else {
                        Button { Task { await covers(bare) } } label: {
                            Label(drawing ? "Looking… \(painted) found" : "Find covers for \(bare.count) songs",systemImage:"photo.badge.magnifyingglass").font(.brew(15,"ExtraBold")).foregroundStyle(Color.rose)
                        }.disabled(drawing)
                    }
                    ForEach(bare.prefix(60)) { s in Button { editing = s } label: { TrackLabel(song:s) } }
                }.listRowBackground(Color.mocha)
                Section("No lyrics") {
                    if mute.isEmpty { row("checkmark.circle.fill","Every song has lyrics",done:true) }
                    else {
                        Button { Task { await find(mute) } } label: {
                            Label(looking ? "Looking… \(found) found" : "Find lyrics for \(mute.count) songs",systemImage:"text.magnifyingglass").font(.brew(15,"ExtraBold")).foregroundStyle(Color.rose)
                        }.disabled(looking)
                        ForEach(mute.prefix(60)) { s in TrackLabel(song:s) }
                    }
                }.listRowBackground(Color.mocha)
            }
            .scrollContentBackground(.hidden).background(Color.roast).foregroundStyle(Color.cream)
            .navigationTitle("Library check").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(.rose)
        .task { same = await mine.sameCovers() }
        .sheet(item:$editing) { EditSongSheet(song:$0).environmentObject(p) }
        // shown by this sheet itself: the app's own question host is covered by it
        .alert("Delete the other copies?",isPresented:Binding(get:{ deleting != nil },set:{ if !$0 { deleting = nil } }),presenting:deleting) { g in
            Button("Delete",role:.destructive) { p.keepOne(g[0].id,of:g.map(\.id)); mine.remove(Set(g.dropFirst().map(\.id))); p.applyOwn(changed:true); Haptics.success() }
            Button("Cancel",role:.cancel) {}
        } message: { g in Text("“\(g[0].title)” stays once. \(g.count - 1) music files are deleted from this iPhone. If one is a clean and one an explicit version, listen first.") }
    }
    private func row(_ icon:String,_ text:LocalizedStringKey,done:Bool) -> some View {
        Label { Text(text).font(.brew(15)) } icon: { if done { Image(systemName:icon).foregroundStyle(Color.rose) } else { ProgressView().tint(.rose) } }
    }
    /// Titles and artists go to cukees.com, which asks Deezer; only a sure match is taken.
    private func covers(_ songs:[Song]) async {
        drawing = true; painted = 0
        let all = Array(songs.prefix(400))
        for start in stride(from:0,to:all.count,by:8) {
            if Task.isCancelled { break }
            let part = Array(all[start..<min(start + 8,all.count)])
            guard let data = try? await API.call("/api/covers",["items":part.map { ["title":$0.title,"artist":$0.artist] }]),
                  let j = try? JSONSerialization.jsonObject(with:data) as? [String:Any], let urls = j["covers"] as? [Any] else { break }
            for (s,u) in zip(part,urls) {
                guard let u = u as? String, let big = u.replacingOccurrences(of:"/[0-9]+x[0-9]+-",with:"/1000x1000-",options:.regularExpression).addingPercentEncoding(withAllowedCharacters:.alphanumerics),
                      let pic = try? await API.call("/api/cover-file?u=" + big), UIImage(data:pic) != nil else { continue }
                await mine.edit(s.id,title:s.title,artist:s.artist,album:s.m.album ?? "",picture:pic)
                painted += 1; p.applyOwn(changed:true)
            }
        }
        drawing = false
        p.note(String(localized:"\(painted) covers found"))
    }
    private func find(_ songs:[Song]) async {
        looking = true; found = 0
        for s in songs.prefix(200) {
            if Task.isCancelled { break }
            if await mine.fetchLyrics(s.id) { found += 1; p.applyOwn() }
            try? await Task.sleep(for:.milliseconds(350))   // kind to the lyric sites
        }
        looking = false
        p.note(String(localized:"\(found) lyrics found"))
    }
}

// (1.0.1) Change a song's title, artist, album or cover on the iPhone. Only Brew's library changes, never the file.
struct EditSongSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    let song:Song
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var item:PhotosPickerItem?
    @State private var picture:Data?
    @State private var saving = false
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    HStack { Spacer()
                        PhotosPicker(selection:$item,matching:.images) {
                            ZStack(alignment:.bottomTrailing) {
                                Group {
                                    if let picture, let img = UIImage(data:picture) { Image(uiImage:img).resizable().scaledToFill() } else { Cover(song:song,large:true,radius:14) }
                                }.frame(width:150,height:150).clipShape(RoundedRectangle(cornerRadius:14))
                                Image(systemName:"photo.badge.plus").font(.system(size:16,weight:.bold)).foregroundStyle(Color.ink).padding(9).background(Color.rose,in:Circle()).padding(8)
                            }
                        }.accessibilityLabel("Choose a cover")
                        Spacer() }
                }.listRowBackground(Color.clear)
                RightDetails(title:$title,artist:$artist,album:$album,picture:$picture)
                Section { field("Title",$title); field("Artist",$artist); field("Album",$album) } footer: {
                    Text("Brew matches songs between your devices by title and artist. If you change them here, change them on your PC too, so likes and lyrics stay together.").font(.brew(12)).foregroundStyle(Color.latte)
                }.listRowBackground(Color.mocha)
            }
            .scrollContentBackground(.hidden).background(Color.roast)
            .navigationTitle("Edit song").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Save") { save() }.disabled(saving || title.trimmingCharacters(in:.whitespaces).isEmpty) }
            }
        }.tint(.rose)
        .onAppear { title = song.title; artist = song.artist; album = song.m.album ?? "" }
        .onChange(of:item) { _, new in Task { picture = try? await new?.loadTransferable(type:Data.self) } }
    }
    private func field(_ name:LocalizedStringKey,_ text:Binding<String>) -> some View {
        HStack { Text(name).font(.brew(14)).foregroundStyle(Color.latte).frame(width:64,alignment:.leading); TextField(name,text:text).font(.brew(16)).foregroundStyle(Color.cream) }
    }
    private func save() {
        saving = true
        Task {
            await MyMusic.shared.edit(song.id,title:title,artist:artist,album:album,picture:picture)
            p.applyOwn(changed:true); Haptics.success(); dismiss()
        }
    }
}
extension Player {
    /// playlists and the queue point at the copy that stays
    func keepOne(_ keep:String,of ids:[String]) {
        let gone = Set(ids).subtracting([keep])
        if let now = current, gone.contains(now.id) { next() }
        let ahead = index + 1
        if ahead < queue.count { queue = Array(queue[..<ahead]) + queue[ahead...].filter { !gone.contains($0.id) } }
        reloadUpcoming()
    }
}
