import SwiftUI

struct SectionTitle:View {
    let title:String
    var showAll:(() -> Void)? = nil
    var body:some View {
        HStack {
            Text(L(title)).font(.brew(20,"ExtraBold")).tracking(-0.2)
            Spacer()
            if let showAll { Button("Show all",action:showAll).font(.brew(13)).foregroundStyle(Color.faded) }
        }.padding(.top,26).padding(.bottom,12)
    }
}
struct Tile:View {
    let song:Song?
    let name,subtitle:String
    var round = false
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Cover(song:song,radius:round ? 200 : 8).shadow(color:.black.opacity(0.3),radius:10,y:8)
            Text(name).font(.brew(14,"Bold")).padding(.top,8)
            Text(subtitle).font(.brew(12.5,"Regular")).foregroundStyle(Color.faded)
        }.lineLimit(1).contentShape(Rectangle())
    }
}
struct CardShelf:View {
    let cards:[CollectionCard]
    @Binding var detail:CollectionCard?
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            LazyHStack(spacing:14) {
                ForEach(cards) { c in
                    Button { detail = c } label: {
                        Tile(song:c.faceSong,name:c.name,subtitle:c.subtitle,round:c.round).frame(width:138)
                    }
                }
            }.padding(.horizontal,16)
        }.padding(.horizontal,-16)
    }
}
struct LibraryPage:View {
    @EnvironmentObject var p:Player
    @Binding var category:String
    let playlists:[CollectionCard]
    @Binding var detail:CollectionCard?
    @AppStorage("brewAlbumSort") private var albumSort = "Recently added"
    private var albums:[CollectionCard] {
        let list = p.catalog.albums
        switch albumSort {
        case "A–Z": return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case "Artist": return list.sorted { $0.subtitle.localizedStandardCompare($1.subtitle) == .orderedAscending }
        case "Release year": return list.sorted { ($0.tracks.first?.m.year ?? "") > ($1.tracks.first?.m.year ?? "") }
        case "Oldest first": return list.sorted { a,b in   // albums without a year go last
            let x = a.tracks.first?.m.year ?? "", y = b.tracks.first?.m.year ?? ""
            if x.isEmpty != y.isEmpty { return !x.isEmpty }
            return x == y ? a.name.localizedStandardCompare(b.name) == .orderedAscending : x < y
        }
        default: return list
        }
    }
    @AppStorage("brewSongSort") private var sort = "Recently added"
    @State private var creating = false
    @State private var smart = false
    @State private var importing = false
    @State private var ordering = false
    private func plus(_ icon:String,_ a:LocalizedStringKey,_ b:LocalizedStringKey,_ go:@escaping () -> Void) -> some View {
        Button(action:go) {
            HStack(spacing:12) {
                Image(systemName:icon).font(.system(size:18,weight:.semibold)).frame(width:48,height:48).background(Color.mocha,in:RoundedRectangle(cornerRadius:5))
                VStack(alignment:.leading,spacing:3) { Text(a); Text(b).font(.brew(13,"Regular")).foregroundStyle(Color.faded) }
                Spacer()
            }.frame(height:62).contentShape(Rectangle())
        }
    }
    @State private var title = ""
    var sorted:[Song] {
        switch sort {
        case "A–Z": return p.songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "Most played": return p.songs.sorted { p.plays[$0.id,default:0] > p.plays[$1.id,default:0] }
        default:return p.songs
        }
    }
    var body:some View {
        ScrollViewReader { tabs in ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:8) {
                ForEach((p.guest || (p.own && !p.hasCloud) ? ["Playlists","Albums","Artists","Songs"] : ["Playlists","Albums","Artists","Songs","Downloads"]) + (p.sample ? [] : ["Charts"]),id:\.self) { name in
                    Button { if category != name { Haptics.tick() }; withAnimation(.snappy(duration:0.2)) { category = name } } label: { Text(L(name)).font(.brew(14)).padding(.horizontal,14).frame(height:34).foregroundStyle(category == name ? Color.ink : .latte).background(category == name ? Color.rose : .mocha,in:Capsule()) }.id(name)
                }
            }
        }.onChange(of:category,initial:true) { withAnimation(.snappy(duration:0.25)) { tabs.scrollTo(category,anchor:.center) } } }.padding(.bottom,16)
        if category == "Playlists" {
            ForEach(playlists) { card in
                Button { detail = card } label: {
                    HStack(spacing:12) {
                        Cover(song:card.faceSong,liked:card.id == "liked").frame(width:48,height:48)
                        VStack(alignment:.leading,spacing:3) {
                            Text(card.name).lineLimit(1)
                            Text(card.subtitle).font(.brew(13,"Regular")).foregroundStyle(Color.faded)
                        }
                        Spacer()
                    }.frame(height:62).contentShape(Rectangle())
                }
            }
            Button { title = ""; creating = true } label: {
                HStack(spacing:12) {
                    Glyph("plus").frame(width:48,height:48).background(Color.mocha,in:RoundedRectangle(cornerRadius:5))
                    Text("New playlist")
                }.frame(height:62)
            }
            if p.mixes.count > 1 {
                plus("arrow.up.arrow.down","Reorder playlists","Drag them into your own order") { ordering = true }.accessibilityIdentifier("OrderLists")
                    .sheet(isPresented:$ordering) { ReorderLists().environmentObject(p) }
            }
            if !p.guest && !p.sample && !p.visitor { // (1.2)
                plus("wand.and.stars","Smart playlist","Fills itself by your rules") { smart = true }.accessibilityIdentifier("NewSmart")
                    .sheet(isPresented:$smart) { SmartListSheet(list:SmartList(),new:true).environmentObject(p) }
                plus("doc.text","Playlist from a file","M3U, CSV or pasted lines") { importing = true }.accessibilityIdentifier("ImportList")
                    .sheet(isPresented:$importing) { ListImportSheet().environmentObject(p) }
            }
            Color.clear.frame(height:0)
            .sheet(isPresented:$creating) { NewPlaylistSheet().environmentObject(p) } // (build 32) a sheet: the old text alert didn't open from the list
        } else if category == "Charts" && !p.sample {
            ChartsPage(detail:$detail)
        } else if category == "Downloads" && !p.guest {
            DownloadsPage()
        } else if category == "Songs" {
            let tracks = sorted
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:2) {
                    ForEach(["Recently added","A–Z","Most played"],id:\.self) { name in
                        Button { sort = name } label: { Text(L(name)).font(.brew(13)).padding(.horizontal,12).padding(.vertical,7).foregroundStyle(sort == name ? Color.cream : .faded).background(sort == name ? Color.rose.opacity(0.16) : .clear,in:RoundedRectangle(cornerRadius:8)) }
                    }
                    Button { p.begin(tracks,at:0,from:"Songs",shuffle:true) } label: { Glyph("shuffle").frame(width:44,height:44) }
                        .accessibilityLabel("Shuffle songs")
                }
            }
            SongRows(tracks:tracks,label:"Songs")
        } else {
            if category == "Albums" {
                Menu {
                    Picker("Album order",selection:$albumSort) {
                        ForEach(["Recently added","A–Z","Artist","Release year","Oldest first"],id:\.self) { Text($0) }
                    }
                } label: {
                    Label(albumSort,systemImage:"arrow.up.arrow.down").font(.brew(13)).foregroundStyle(Color.pale)
                        .frame(height:40)
                }
            }
            let cards = category == "Artists" ? p.catalog.artists : albums
            if cards.isEmpty { BearEmpty(title:category == "Artists" ? "No artists yet" : "No albums yet",text:"They show up here as soon as you add songs.") }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:136),spacing:14)],spacing:18) {
                ForEach(cards) { card in
                    Button { detail = card } label: { Tile(song:card.faceSong,name:card.name,subtitle:card.subtitle,round:card.round) }
                }
            }
        }
    }
}

struct SearchPage:View {
    @EnvironmentObject var p:Player
    @Binding var detail:CollectionCard?
    let recent:[Song]
    @State private var query = ""
    @State private var hits = [LyricHit]()
    @State private var searching = false
    @State private var failed = false
    private var term:String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    var body:some View {
        HStack(spacing:10) {
            Glyph("search")
            TextField("",text:$query,prompt:Text("What do you want to hear?").foregroundColor(Color(brew:0x8a7060)))
                .font(.brew(16)).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
            if !query.isEmpty { Button { query = "" } label: { Image(systemName:"xmark.circle.fill") }.accessibilityLabel("Clear search") }
        }.padding(.horizontal,14).frame(height:46).foregroundStyle(Color(brew:0x2a170d)).background(Color.cream,in:RoundedRectangle(cornerRadius:10))
        .onChange(of:query) { old,new in p.sound(new.count < old.count ? "untick" : "tick") }
        .task(id:term) { await searchLyrics(term) }
        if term.isEmpty { browse } else { results }
    }
    @ViewBuilder var browse:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:8) {
                Text("BREW  /  SEARCH").font(.brew(9,"ExtraBold")).tracking(1.8).foregroundStyle(Color.pale)
                Text("What's on repeat?").font(.brew(22,"ExtraBold")).tracking(-0.9).minimumScaleFactor(0.8)
                Text("Find a song, artist, album or even a line of lyrics.").font(.brew(13,"Regular")).foregroundStyle(Color(brew:0xf0c9bc))
            }.frame(maxWidth:.infinity,alignment:.leading)
            BrewArt.image("vinyl").resizable().scaledToFit().frame(maxWidth:112).rotationEffect(.degrees(-6))
        }.padding(16).frame(minHeight:140)
        .background(LinearGradient(colors:[Color.mocha,Color(brew:BrewLook.current.palette.glow),Color.rose.opacity(0.55)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:17))
        .overlay(RoundedRectangle(cornerRadius:17).stroke(Color.pale.opacity(0.22))).padding(.vertical,18)
        FlowChips {
            ForEach(p.catalog.picks,id:\.self) { pick in
                Button { query = pick } label: { Text(pick).font(.brew(13,"Bold")).foregroundStyle(Color.pale).lineLimit(1).padding(.horizontal,13).frame(height:40).background(Color.rose.opacity(0.07),in:Capsule()).overlay(Capsule().stroke(Color.rose.opacity(0.26))) }
            }
        }
        let heading = recent.isEmpty ? "Recently added" : "Recently played"
        SectionTitle(title:heading)
        SongRows(tracks:Array((recent.isEmpty ? p.songs : recent).prefix(6)),label:heading)
        WorldTop() // (1.1)
    }
    @ViewBuilder var results:some View {
        let q = term
        // 0.9: exact matches first, then near ones ("juise wrld", "lucid dremas", "wrld lucid": words in any field)
        let albums = BrewFind.rank(p.catalog.albums,q) { $0.name + " " + $0.subtitle }
        let artists = BrewFind.rank(p.catalog.artists,q) { $0.name }
        let songs = BrewFind.rank(p.songs,q) { [$0.title,$0.artist,$0.m.album ?? "",$0.m.genre ?? ""].joined(separator:" ") }
        if !albums.isEmpty { SectionTitle(title:"Albums"); CardShelf(cards:albums,detail:$detail) }
        if !artists.isEmpty { SectionTitle(title:"Artists"); CardShelf(cards:artists,detail:$detail) }
        if !songs.isEmpty { SectionTitle(title:"Songs"); SongRows(tracks:songs,label:"Search") }
        if searching { ProgressView().padding() }
        if failed { Text("Lyric search unavailable").foregroundStyle(Color.latte).padding(.vertical) }
        if !hits.isEmpty {
            SectionTitle(title:"Lyrics")
            ForEach(hits) { hit in
                if let song = p.catalog.lookup[hit.id] {
                    Button {
                        let start = hit.start.map { $0 + (song.m.lyricsOffset ?? 0) - 1 } ?? 0
                        p.begin([song],at:0,from:"Lyrics",position:start)
                    } label: { TrackLabel(song:song,detail:hit.line).frame(height:62) }
                }
            }
        } else if !searching && songs.isEmpty && artists.isEmpty && albums.isEmpty {
            BearEmpty(title:"Nothing found",text:"Try fewer letters, or another spelling.")
        }
    }
    func searchLyrics(_ q:String) async {
        hits = []; failed = false; searching = false
        guard q.count >= 3, !p.preview else { return }
        searching = true
        defer { if !Task.isCancelled { searching = false } }
        do {
            try await Task.sleep(for:.milliseconds(350))
            var parts = URLComponents()
            parts.path = "/api/search-lyrics"; parts.queryItems = [URLQueryItem(name:"q",value:q)]
            guard let path = parts.string else { return }
            let data = try await API.call(path.replacingOccurrences(of:"+",with:"%2B"))
            try Task.checkCancellation()
            hits = try JSONDecoder().decode([LyricHit].self,from:data)
        } catch { if !Task.isCancelled { failed = true } }
    }
}

struct FlowChips:Layout {
    func measure(_ width:CGFloat,_ views:Subviews) -> ([CGPoint],CGFloat) {
        var x:CGFloat = 0, y:CGFloat = 0
        var points = [CGPoint]()
        for view in views {
            let w = min(width,view.sizeThatFits(.unspecified).width)
            if x > 0 && x+w > width { x = 0; y += 48 }
            points.append(CGPoint(x:x,y:y)); x += w+8
        }
        return (points,views.isEmpty ? 0 : y+40)
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width:width,height:measure(width,subviews).1)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        for (v,pt) in zip(subviews,measure(bounds.width,subviews).0) {
            v.place(at:CGPoint(x:bounds.minX+pt.x,y:bounds.minY+pt.y),anchor:.topLeading,proposal:ProposedViewSize(width:min(bounds.width,v.sizeThatFits(.unspecified).width),height:40))
        }
    }
}
