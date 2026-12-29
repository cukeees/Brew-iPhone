import SwiftUI

enum BrewTab: String, CaseIterable {
    case home, search, friends, library, upload, settings // (build 34) Friends is a tab; Settings sits behind your letter at the top right
}

struct Shelf: View {
    @EnvironmentObject var p:Player
    @ObservedObject private var pics = PhonePictures.shared // (build 32)
    @ObservedObject private var together = Together.shared // (build 33) the session bar
    @State private var renaming:Mix?
    @State private var reordering:ReorderJob?
    @ObservedObject private var smart = SmartLists.shared // (1.2)
    @State private var editSmart:SmartList?
    @State private var guess = false
    @SceneStorage("brewTab") private var tab = BrewTab.home // (6.4) kept when a new look redraws the app
    @State private var category = "Playlists"
    @State private var detail:CollectionCard?
    // Pages you came through (artist → album), so Back returns to the artist instead of Home.
    @State private var trail = [CollectionCard]()
    @State private var expanded = false
    @AppStorage("brewWrappedHidden") private var hiddenYear = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var nav
    @AppStorage("brewIntros") private var intros = true
    @State private var welcome = true
    @State private var flash:Song?
    @State private var flashID = UUID()
    @State private var news = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    private var pad:Bool { width == .regular } // (1.2) an iPad with room for a sidebar
    private var ambient:some View {
        BrewSky(song:detail?.tracks.first ?? p.current,playing:p.playing,celebration:p.celebration,aura:p.aura,
                level:{ [p] in p.bass(at:p.lyricTime) })
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    @ViewBuilder private var entrance:some View {
        if intros && !reduce && !expanded {
            if welcome { BrewIntro(name:p.name) }
            else if let flash { SongFlash(song:flash).id(flashID) }
        }
    }
    var playlists:[CollectionCard] {
        let liked = p.songs.filter { p.likes.contains($0.id) }.sorted { p.likedAt[$0.id,default:0] > p.likedAt[$1.id,default:0] }
        return [CollectionCard(id:"liked",name:L("Liked Songs"),subtitle:CollectionCard.count(liked.count),tracks:liked)] + p.mixes.map { mix in
            let songs = mix.ids.compactMap { p.catalog.lookup[$0] }
            // the playlist's own picture (uploaded on the PC or the web) instead of its first song's cover
            var face = songs.first
            if let art = mix.picture, !art.isEmpty { face?.cover = art }
            // (build 32) a picture chosen on this iPhone, even before the playlist has songs
            if let mine = pics.map["mix:" + mix.id] { face = face.map { $0.pictured(mine) } ?? Song.picture(mine,title:mix.name) }
            return CollectionCard(id:"mix:"+mix.id,name:mix.name,subtitle:"Playlist · "+CollectionCard.count(songs.count),tracks:songs,face:face)
        } + p.smartCards // (1.2)
    }
    var recent:[Song] {
        p.recent.keys.sorted { p.recent[$0,default:0] > p.recent[$1,default:0] }.prefix(20).compactMap { p.catalog.lookup[$0] }
    }
    private var shelves:some View {
        HStack(spacing:0) {
            if pad { sidebar }
            page
        }.animation(.snappy(duration:0.25),value:p.current != nil).animation(.snappy(duration:0.25),value:together.id != nil).buttonStyle(BrewPress()).background { ambient }
        .overlay(alignment:.top) { Garland().offset(y:-8) }
        .overlay(alignment:.bottom) {
            if let notice = p.notice {
                Text(L(notice)).font(.brew(14,"Bold")).foregroundStyle(Color.ink)
                    .padding(.horizontal,16).padding(.vertical,10)
                    .background(Color.cream,in:Capsule())
                    .shadow(color:.black.opacity(0.35),radius:12,y:6)
                    .padding(.bottom,p.current == nil ? 80 : 150)
                    .transition(.move(edge:.bottom).combined(with:.opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(reduce ? nil : .snappy(duration:0.25),value:p.notice)
    }
    private var page:some View {
        VStack(spacing:0) {
            if detail == nil && tab == .friends && friendsTab {
                FriendsScreen(embedded:true).environmentObject(p).transition(.opacity) // (build 34) Friends as its own tab
            } else {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if let selected = detail {
                        detailView(playlists.first { $0.id == selected.id } ?? selected)
                    } else {
                        header
                        switch tab {
                        case .home: home
                        case .library: LibraryPage(category:$category,playlists:playlists,detail:$detail)
                        case .search: SearchPage(detail:$detail,recent:recent)
                        case .friends: EmptyView()
                        case .settings: ListeningSettings().onDisappear { BrewLook.applyChosen() }
                        case .upload: if p.own { MyMusicPanel(big:true) } else { upload }
                        }
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
                    .frame(maxWidth:pad && detail == nil && (tab == .settings || tab == .upload) ? 720 : .infinity).frame(maxWidth:.infinity)
            }.id(detail?.id ?? (tab == .library ? "library:" + category : tab.rawValue)) // (build 46) a new category is a new list: the lazy list kept showing the old one until you left and came back
                .transition(reduce ? .opacity : .opacity.combined(with:.offset(y:8)))
                .scrollDismissesKeyboard(.immediately)
                .refreshable {
                    await Task { await p.refresh() }.value
                    await MainActor.run { Haptics.success() }
                }
            }
            if together.id != nil { SessionBar { p.sessionOpen = true }.transition(.move(edge:.bottom).combined(with:.opacity)) } // (build 33)
            PickBar()
            if let t = p.current { mini(t).transition(.move(edge:.bottom).combined(with:.opacity)) }
            if !pad { bar }
        }
    }
    /// (1.2) on the iPad: the pages and your playlists at the side
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:10) {
                BrewArt.image("cup").resizable().scaledToFit().frame(width:38,height:38)
                Text("brew").font(.custom("BagelFatOne-Regular",size:32)).foregroundStyle(Color.rose)
            }.padding(.horizontal,12).padding(.top,12).padding(.bottom,14).accessibilityHidden(true)
            ForEach(BrewTab.allCases.filter { ($0 != .upload || !p.guest) && ($0 != .friends || friendsTab) },id:\.self) { item in
                Button { detail = nil; tab = item } label: {
                    HStack(spacing:13) {
                        Group {
                            if item == .friends { Image(systemName:"person.2.fill").font(.system(size:18,weight:.semibold)) }
                            else if item == .settings { Image(systemName:"gearshape.fill").font(.system(size:18,weight:.semibold)) }
                            else { Glyph(item.rawValue) }
                        }.frame(width:26,height:26).foregroundStyle(tab == item ? Color.rose : .faded)
                        Text(L(item == .upload && p.own ? "Add" : item.rawValue.capitalized)).font(.brew(16,"ExtraBold")).foregroundStyle(tab == item ? Color.cream : .latte)
                        Spacer(minLength:0)
                    }.padding(.horizontal,12).frame(height:46).background(Color.rose.opacity(tab == item ? 0.16 : 0),in:RoundedRectangle(cornerRadius:14,style:.continuous)).contentShape(Rectangle())
                }.accessibilityAddTraits(item == tab ? .isSelected : []).accessibilityIdentifier("Side-" + item.rawValue)
            }
            Text("Playlists").font(.brew(13,"ExtraBold")).foregroundStyle(Color.faded).padding(.horizontal,12).padding(.top,18).padding(.bottom,4)
            ScrollView(showsIndicators:false) {
                LazyVStack(spacing:2) {
                    ForEach(playlists) { card in
                        Button { detail = card } label: {
                            HStack(spacing:11) {
                                Cover(song:card.faceSong,liked:card.id == "liked").frame(width:38,height:38)
                                Text(verbatim:card.name).font(.brew(14.5,"Bold")).foregroundStyle(detail?.id == card.id ? Color.rose : .cream).lineLimit(1)
                                Spacer(minLength:0)
                            }.padding(.horizontal,12).frame(height:48).contentShape(Rectangle())
                        }
                    }
                }.padding(.bottom,20)
            }
        }.padding(.horizontal,10).frame(width:250).background(Color.mocha.opacity(0.5).ignoresSafeArea()).sensoryFeedback(.selection,trigger:tab)
    }
    var body: some View {
        presentedShelf
            .onChange(of: welcome, initial: true) { scheduleNews() }
            .onChange(of: p.route, initial: true) { handleRoute() }
            .onAppear { configurePreview() }
            .onChange(of: p.accountID, initial: true) { smart.open(p.accountID) }
            .sheet(item: $p.library) { $0.page.environmentObject(p) } // (1.2) never from a row of the lazy list: iOS sometimes opened nothing
            .sheet(item: $editSmart) { SmartListSheet(list: $0).environmentObject(p) }
            .fullScreenCover(isPresented: $guess) { GuessGame().environmentObject(p) }
            #if DEBUG
            .modifier(DemoSheets())
            #endif
    }

    private var presentedShelf: some View {
        animatedShelf
            .askHost(active: !expanded) // (1.0.1) every "Are you sure?"
            .modifier(SongLinkPresenter())
            .fullScreenCover(isPresented: $expanded, onDismiss: { p.showLyrics = false }) {
                NowPlaying().environmentObject(p)
            }
            .modifier(ListSheets()) // (1.0.1) shared song lists
            .sheet(isPresented: $p.checkup) { CheckupSheet().environmentObject(p) } // (1.0.1)
            .sheet(isPresented: $news) { WhatsNew().environmentObject(p) }
            .onChange(of: p.friendsOpen) { if p.friendsOpen { p.friendsOpen = false; detail = nil; tab = .friends } } // (build 34) "Friends" anywhere goes to the tab
            .sheet(isPresented: $p.sessionOpen) { SessionSheet().environmentObject(p) }
            .sheet(isPresented: $p.wifiOpen) { WiFiReceiveSheet().environmentObject(p) } // (build 39)
            .sheet(isPresented: $p.recapOpen) { BrewRecap(year: RecapShortcut.year).environmentObject(p) } // (build 44)
    }

    private var animatedShelf: some View {
        let animation: Animation? = reduce ? nil : Animation.easeOut(duration: 0.16)
        let page: String = detail?.id ?? tab.rawValue
        return navigationShelf
            .onChange(of: p.current?.id) { updateSongFlash() }
            .onChange(of: expanded) { flash = nil }
            .onChange(of: intros) { flash = nil }
            .animation(animation, value: page)
    }

    private var navigationShelf: some View {
        shelves.overlay { entrance }
            .task { await runEntrance() }
            .onChange(of: tab) { p.sound("whoosh"); PickList.shared.end() }
            .onChange(of: category) { PickList.shared.end() }
            .onChange(of: detail?.id) { detailChanged() }
    }

    private func detailChanged() {
        p.sound(detail == nil ? "whoosh" : "sparkle"); PickList.shared.end()
        if detail == nil { trail.removeAll() }
    }

    private func updateSongFlash() {
        guard phase == .active, !expanded, !welcome, intros, !reduce, p.loaded else {
            flash = nil
            return
        }
        flashID = UUID()
        flash = p.current
    }

    private func scheduleNews() {
        guard !welcome, !p.preview, !p.visitor, WhatsNew.due else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            if !expanded { news = true }
        }
    }

    @MainActor private func runEntrance() async {
        #if DEBUG
        if p.preview && ProcessInfo.processInfo.arguments.contains("-motion") {
            do {
                try await Task.sleep(for:.milliseconds(1600))
                welcome = false
                detail = p.catalog.albums.first
                try await Task.sleep(for:.milliseconds(1400))
                if let album = detail, let first = album.tracks.first {
                    p.begin(album.tracks,at:0,from:album.name)
                    try await Task.sleep(for:.milliseconds(1700))
                    await p.like(first)
                }
                try await Task.sleep(for:.milliseconds(1500))
                expanded = true
            } catch { return }
            return
        }
        #endif
        if p.preview || reduce || !intros { welcome = false }
        else {
            try? await Task.sleep(for:.milliseconds(1550))
            welcome = false
        }
    }

    private func configurePreview() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard p.preview || FakeBrew.on else { return }
        if args.contains("-mini") { p.begin(p.songs,at:1,from:"Recently played") }
        if args.contains("-album") { detail = p.catalog.albums.first }
        if args.contains("-songs") { tab = .library; category = "Songs" }
        if args.contains("-charts") { tab = .library; category = "Charts" }
        if args.contains("-settings") { tab = .settings }
        if args.contains("-search") { tab = .search }
        if args.contains("-guess") { guess = true }
        if args.contains("-friends") { p.friendsOpen = true }
        if args.contains("-checkup") { tab = .settings; p.checkup = true }
        if args.contains("-library") { tab = .library }
        if args.contains("-game") { p.game = GameOpen(song:p.songs[0]) }
        if args.contains("-player") { p.begin(p.songs,at:0,from:"New in Brew"); expanded = true }
        #endif
    }
    private func handleRoute() {
        guard let key = p.route else { return }
        p.route = nil
        if key.hasPrefix("play:") {
            let id = String(key.dropFirst(5))
            let list = recent.contains { $0.id == id } ? recent : p.songs
            if let i = list.firstIndex(where:{ $0.id == id }) { p.begin(list,at:i,from:"Recently played") }
            return
        }
        // From the player: tap the title for the album, the artist for the artist page.
        if key.hasPrefix("card:") {
            let id = String(key.dropFirst(5))
            if let card = p.catalog.albums.first(where:{ $0.id == id }) ?? p.catalog.artists.first(where:{ $0.id == id }) ?? playlists.first(where:{ $0.id == id }) {
                expanded = false
                if let now = detail, now.id != card.id { trail.append(now) }
                detail = card
            }
            return
        }
        if key == "lyrics" && p.current != nil {
            p.showLyrics = true; expanded = true
            return
        }
        expanded = false
        detail = nil
        tab = .home
        switch key {
        case "liked": tab = .library; category = "Playlists"; detail = playlists.first
        case "search": tab = .search
        case "shuffle": p.begin(p.songs,at:0,from:"Brew",shuffle:true)
        case "lyrics": p.message = "Play a song first, then open Lyrics."
        default: break
        }
    }
    var greeting:String {
        let h = Calendar.current.component(.hour,from:Date())
        return L(h < 5 ? "up late" : h < 12 ? "morning" : h < 18 ? "afternoon" : "evening") + ", " + p.name
    }
    var header:some View {
        HStack {
            Text(tab == .home ? greeting : L(tab == .upload && p.own ? "Your music" : tab.rawValue.capitalized)).font(.brew(28,"ExtraBold")).tracking(-0.55).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if tab != .settings && !pad {
                Button { tab = .settings } label: {
                    Text(String(p.name.prefix(1)).uppercased()).font(.brew(16,"ExtraBold")).foregroundStyle(Color.pale)
                        .frame(width:36,height:36).background(Color.mocha,in:Circle())
                }.accessibilityLabel("Settings")
            }
        }.frame(minHeight:36).padding(.top,6).padding(.bottom,18)
    }
    private var friendsTab:Bool { !p.preview && !p.visitor && !p.sample && !p.guest }
    var bar: some View {
        HStack(spacing:0) {
            ForEach(BrewTab.allCases.filter { ($0 != .upload || !p.guest) && $0 != .settings && ($0 != .friends || friendsTab) },id:\.self) { item in
                Button {
                    detail = nil
                    tab = item
                } label: {
                    VStack(spacing:3) {
                        Group {
                            if item == .friends { Image(systemName:"person.2.fill").font(.system(size:18,weight:.semibold)).frame(width:22,height:22) }
                            else { Glyph(item.rawValue) }
                        }.symbolEffect(.bounce,value:!reduce && tab == item).foregroundStyle(tab == item ? Color.rose : .faded)
                        .overlay(alignment:.topTrailing) { if item == .friends && together.id != nil { Circle().fill(Color.rose).frame(width:8,height:8).offset(x:6,y:-3) } }
                        Text(L(item == .upload && p.own ? "Add" : item.rawValue.capitalized)).font(.brew(11)).foregroundStyle(tab == item ? Color.cream : .faded)
                    }.frame(maxWidth:.infinity).frame(height:62).contentShape(Rectangle())
                    .background {
                        if item == tab {
                            RadialGradient(colors:[Color.rose.opacity(0.26),.clear],center:UnitPoint(x:0.5,y:0.36),startRadius:0,endRadius:34)
                                .matchedGeometryEffect(id:"glow",in:nav)
                        }
                    }
                }.accessibilityAddTraits(item == tab ? .isSelected : [])
            }
        }.animation(.snappy(duration:0.24),value:tab).sensoryFeedback(.selection,trigger:tab)
    }
    func mini(_ t:Song) -> some View {
        HStack(spacing:0) {
            Button { expanded = true } label: { TrackLabel(song:t).id(t.id).transition(.opacity.combined(with:.offset(y:6))) }.animation(reduce ? nil : .snappy(duration:0.32),value:t.id)
            Heart(song:t)
            if !together.following { // (build 33) the host controls the music: no dead button
            Button { p.toggle() } label: { Glyph(p.playing ? "pause" : "play").frame(width:44,height:44) }
                .accessibilityLabel(p.playing ? "Pause" : "Play")
            }
        }.padding(8).background { MiniBackground(song:t) }
            .overlay(alignment:.bottom) { ProgressLine(progress:p.progress,duration:p.duration).padding(.horizontal,10).padding(.bottom,2) }
            .padding(.horizontal,8).padding(.bottom,4)
            .simultaneousGesture(DragGesture(minimumDistance:30).onEnded { gesture in
                if gesture.translation.height < -36 { expanded = true }
                else if gesture.translation.width < -48 { p.next() }
                else if gesture.translation.width > 48 { p.previous() }
            })
    }
    private var quick: [CollectionCard] {
        var played: [(card: CollectionCard, date: Double)] = []
        for album in p.catalog.albums {
            let dates: [Double] = album.tracks.compactMap { p.recent[$0.id] }
            if let last = dates.max() { played.append((album, last)) }
        }
        played.sort { $0.date > $1.date }
        var cards = Array(playlists.prefix(4))
        let albums: [CollectionCard] = played.isEmpty ? p.catalog.albums : played.map { $0.card }
        cards.append(contentsOf: albums.prefix(8 - cards.count))
        return cards
    }

    private var featuredArtists: [CollectionCard] {
        var scores: [(card: CollectionCard, plays: Int)] = []
        for artist in p.catalog.artists {
            var total = 0
            for song in artist.tracks { total += p.plays[song.id] ?? 0 }
            scores.append((artist, total))
        }
        scores.sort { lhs, rhs in
            if lhs.plays != rhs.plays { return lhs.plays > rhs.plays }
            return lhs.card.tracks.count > rhs.card.tracks.count
        }
        return scores.prefix(12).map { $0.card }
    }

    private var wrappedYear: Int? {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        guard month == 12 || (month == 1 && day <= 7) else { return nil }
        let season = month == 1 ? year - 1 : year
        return season == hiddenYear ? nil : season
    }

    @ViewBuilder private var home: some View {
        OfflineBanner()
        ContinuePlayback(relay:p.relay)
        if let year = wrappedYear {
            WrappedBanner(year: year, hide: { withAnimation { hiddenYear = year } })
        }
        // (build 43) Charts and the recap were there but hard to find (last chip in Library, a line in Settings)
        if !p.sample && !p.guest && !p.visitor && !p.preview {
            // (build 44) the same size and shape as the tiles under them
            HStack(spacing:8) {
                Button { Haptics.tap(); category = "Charts"; tab = .library } label: { HomeShortcut(icon:"chart.bar.fill",title:"Charts",detail:"Your top songs") }
                Button { Haptics.tap(); p.recapOpen = true } label: { HomeShortcut(icon:"sparkles",title:"Brew Recap",detail:"Your month and year") }
            }.padding(.bottom,8)
        }
        if p.own && !p.songs.isEmpty {
            GetStarted { step in
                switch step {
                case .music: tab = .upload
                case .playlist: tab = .library; category = "Playlists"
                case .look: tab = .settings
                case .lyrics: p.route = "lyrics"
                case .like: p.note("Tap the heart next to a song")
                case .friends: break
                }
            }
        }
        if p.songs.isEmpty && p.own {
            MyMusicPanel(big: true)
        } else if p.songs.isEmpty {
            BearEmpty(title:"Nothing brewing yet",text:"Add songs in Brew on the web or your computer, then pull down here.")
        } else {
            quickGrid
            if !p.autoMixes.isEmpty { autoShelf(p.autoMixes) }
            // (build 34) Friends has its own tab now
            historyShelf(recent)
            GuessTile { guess = true }
            NewReleases(artists: featuredArtists.map(\.name)) // (1.2)
            Rediscover()
            newSongs
            collectionShelves
        }
    }

    private func autoShelf(_ cards:[CollectionCard]) -> some View {
        VStack(spacing:0) { SectionTitle(title:String(localized:"Made for you")); CardShelf(cards:cards,detail:$detail) }
    }
    private var quickGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: pad ? 4 : 2)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(quick) { card in
                Button { detail = card } label: { quickLabel(card) }
            }
        }
    }

    private func quickLabel(_ card: CollectionCard) -> some View {
        HStack(spacing: 10) {
            Cover(song: card.faceSong, radius: 0, liked: card.id == "liked")
                .frame(width: 56, height: 56)
            Text(card.name).font(.brew(13.5, "Bold")).lineLimit(2)
                .multilineTextAlignment(.leading).padding(.trailing, 6)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .background(Color.mocha)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private func historyShelf(_ history: [Song]) -> some View {
        if !history.isEmpty {
            SectionTitle(title: "Jump back in")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(0..<min(history.count, 12), id: \.self) { index in
                        historyButton(history, index)
                    }
                }.padding(.horizontal, 16)
            }.padding(.horizontal, -16)
        }
    }

    private func historyButton(_ history: [Song], _ index: Int) -> some View {
        let song = history[index]
        return Button {
            p.begin(history, at: index, from: "Recently played")
        } label: {
            Tile(song: song, name: song.title, subtitle: song.artist).frame(width: 138)
        }
    }

    @ViewBuilder private var newSongs: some View {
        SectionTitle(title: "New in Brew")
        SongRows(tracks: Array(p.songs.prefix(8)), label: "New in Brew")
    }

    @ViewBuilder private var collectionShelves: some View {
        if !p.catalog.albums.isEmpty {
            shelf("Albums", Array(p.catalog.albums.prefix(14)))
        }
        shelf("Artists", featuredArtists)
    }

    func shelf(_ title:String,_ cards:[CollectionCard]) -> some View {
        VStack(spacing:0) {
            SectionTitle(title:title,showAll:{ category = title; tab = .library })
            CardShelf(cards:cards,detail:$detail)
        }
    }
    // Opening a page from inside a page remembers where you were.
    private var deeper:Binding<CollectionCard?> {
        Binding(get:{ detail },set:{ next in
            if let now = detail, let next, now.id != next.id { trail.append(now) }
            detail = next
        })
    }
    func detailView(_ card:CollectionCard) -> some View {
        let artist = card.round
        let key = artist ? String(card.id.dropFirst("artist:".count)) : ""
        let mine = Set(card.tracks.map(\.id))
        // An artist page: their albums first (newest first), then their most played songs, then albums they're on.
        var own = [CollectionCard](), guest = [CollectionCard](), songs = card.tracks
        if artist {
            own = p.catalog.albums.filter { Song.key($0.subtitle) == key }
            own.sort { a,b in
                let ya = a.tracks.compactMap { $0.m.year }.max() ?? "", yb = b.tracks.compactMap { $0.m.year }.max() ?? ""
                if ya != yb { return ya > yb }
                return (a.tracks.compactMap { $0.addedAt }.max() ?? 0) > (b.tracks.compactMap { $0.addedAt }.max() ?? 0)
            }
            guest = p.catalog.albums.filter { Song.key($0.subtitle) != key && $0.tracks.contains { mine.contains($0.id) } }
            let plays = p.plays
            songs.sort { a,b in
                let pa = plays[a.id] ?? 0, pb = plays[b.id] ?? 0
                if pa != pb { return pa > pb }
                return (a.addedAt ?? 0) > (b.addedAt ?? 0)
            }
        }
        let queue = p.mains(songs)
        return VStack(alignment:.leading,spacing:14) {
            Button { detail = trail.popLast() } label: { Glyph("chevLeft").frame(width:44,height:44) }.accessibilityLabel("Back")
            HStack(spacing:16) {
                Sleeve(card:card,spinning:p.playing && p.source == card.name)
                VStack(alignment:.leading,spacing:5) {
                    Group {
                        if card.round { ArtistReveal(name:card.name) }
                        else { Text(card.name) }
                    }.font(.brew(22,"ExtraBold")).lineLimit(2)
                    Text(artist && !own.isEmpty ? card.subtitle + " · " + (own.count == 1 ? "1 album" : "\(own.count) albums") : card.subtitle)
                        .font(.brew(14)).foregroundStyle(Color.latte)
                    if card.id.hasPrefix("album:") {
                        Text(card.albumInfo).font(.brew(12)).foregroundStyle(Color.latte)
                    }
                    HStack {
                        Button { p.begin(queue,at:0,from:card.name) } label: { Glyph("play").foregroundStyle(Color.ink).frame(width:44,height:44).background(Color.rose,in:Circle()) }.accessibilityLabel("Play")
                        Button { p.begin(queue,at:0,from:card.name,shuffle:true) } label: { Glyph("shuffle").frame(width:44,height:44) }.accessibilityLabel("Shuffle")
                        if !p.guest && (!p.own || p.hasCloud) { DownloadButton(tracks:card.tracks).disabled(card.tracks.isEmpty) }
                        // (build 32) pictures, renaming and deleting, on the iPhone too
                        if !p.guest && !p.sample && (card.id.hasPrefix("mix:") || artist) {
                            PictureButton(card:card.id,name:card.name)
                        }
                        if !p.guest && !p.sample, card.id.hasPrefix("mix:"), let mix = p.mixes.first(where:{ "mix:" + $0.id == card.id }) {
                            Menu {
                                Button("Rename",systemImage:"pencil") { renaming = mix }
                                if !card.tracks.isEmpty { Button("Share as a song list",systemImage:"link") { Task { await SongLists.shared.share(mix,songs:card.tracks,player:p) } } }
                                if card.tracks.count > 1 {   // (build 48)
                                    Button("Reorder songs",systemImage:"arrow.up.arrow.down") {
                                        let shown = card.tracks.map(\.id)
                                        reordering = ReorderJob(id:card.id,title:mix.name,songs:card.tracks) { ids in
                                            let rest = mix.ids.filter { !shown.contains($0) }   // songs that aren't on this iPhone keep their place at the end
                                            Task { await p.editPlaylist(mix.id,ids:ids + rest) }
                                        }
                                    }
                                }
                                Button("Delete playlist",systemImage:"trash",role:.destructive) {
                                    p.ask = Ask(title:"Delete \u{201C}\(mix.name)\u{201D}?",text:"The songs stay in your library.",button:"Delete playlist") { [p] in detail = nil; Task { await p.deletePlaylist(mix.id) } }
                                }
                            } label: { Glyph("more").frame(width:44,height:44).contentShape(Rectangle()) }.accessibilityLabel("More for this playlist")
                        }
                        if card.id.hasPrefix("smart:"), let l = smart.lists.first(where:{ "smart:" + $0.id.uuidString == card.id }) { // (1.2)
                            Menu {
                                Button("Change the rules",systemImage:"slider.horizontal.3") { editSmart = l }
                                Button("Keep as a normal playlist",systemImage:"music.note.list") { Task { if await p.createPlaylist(l.name,including:card.tracks.map(\.id)) != nil { p.note("Playlist \u{201C}\(l.name)\u{201D} made") } } }
                                Button("Delete playlist",systemImage:"trash",role:.destructive) { p.ask = Ask(title:"Delete \u{201C}\(l.name)\u{201D}?",text:"The songs stay in your library.",button:"Delete playlist") { detail = nil; smart.drop(l.id) } }
                            } label: { Glyph("more").frame(width:44,height:44).contentShape(Rectangle()) }.accessibilityLabel("More for this playlist")
                        }
                        // (build 48) an album of your own files: put its songs in your order
                        if p.own && card.id.hasPrefix("album:") && card.tracks.count > 1 && card.tracks.allSatisfy({ MyMusic.isLocal($0.id) }) {
                            Menu {
                                Button("Reorder songs",systemImage:"arrow.up.arrow.down") {
                                    reordering = ReorderJob(id:card.id,title:card.name,songs:card.tracks) { ids in p.reorderAlbum(ids) }
                                }
                            } label: { Glyph("more").frame(width:44,height:44).contentShape(Rectangle()) }.accessibilityLabel("More for this album")
                        }
                    }
                }
            }
            if artist {
                if !own.isEmpty {
                    VStack(alignment:.leading,spacing:0) {
                        SectionTitle(title:own.count == 1 ? "Album" : "Albums")
                        CardShelf(cards:own,detail:deeper)
                    }
                }
                VStack(alignment:.leading,spacing:0) {
                    SectionTitle(title:"Most played by you")
                    SongRows(tracks:Array(songs.prefix(5)),label:card.name,entrance:true,limit:5)
                    if songs.count > 5 {
                        SectionTitle(title:"More songs")
                        SongRows(tracks:Array(songs.dropFirst(5)),label:card.name)
                    }
                }
                WorldTop(artist:card.name) // (1.1)
                if !guest.isEmpty {
                    VStack(alignment:.leading,spacing:0) {
                        SectionTitle(title:"Appears on")
                        CardShelf(cards:guest,detail:deeper)
                    }
                }
            } else {
                if card.tracks.isEmpty && card.id.hasPrefix("smart:") { BearEmpty(title:"No song fits yet",text:"Songs show up here by themselves as soon as they fit your rules.") }
                if card.tracks.isEmpty && card.id.hasPrefix("mix:") {
                    BearEmpty(title:"No songs yet",text:"Tap ••• next to any song and choose Add to playlist.")
                }
                SongRows(tracks:card.tracks,label:card.name,entrance:true,numbered:card.id.hasPrefix("album:"))
                    .environment(\.brewMix,card.id.hasPrefix("mix:") ? String(card.id.dropFirst(4)) : nil)
            }
        }
        .sheet(item:$renaming) { m in RenamePlaylistSheet(id:m.id,name:m.name).environmentObject(p) }
        .sheet(item:$reordering) { job in ReorderSheet(job:job) }
    }
    var upload:some View {
        VStack(spacing:16) {
            BrewArt.image("cup").resizable().scaledToFit().frame(width:106)
            Text("Upload music").font(.brew(22,"ExtraBold"))
            Text("Add songs, lyrics and videos in Brew on the web, then pull down to refresh your library here.").foregroundStyle(Color.latte).multilineTextAlignment(.center)
            Link("Open Brew uploads",destination:URL(string:"https://cukees.com/app#/upload")!)
                .padding().background(Color.rose,in:Capsule()).foregroundStyle(Color.ink)
        }.padding(.vertical,44).frame(maxWidth:.infinity)
    }
}
