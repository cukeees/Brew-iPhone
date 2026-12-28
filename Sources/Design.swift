import UIKit
import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import UIKit.UIGestureRecognizerSubclass

extension Color {
    init(brew hex: Int) {
        self.init(red:Double(hex >> 16)/255,green:Double((hex >> 8) & 255)/255,blue:Double(hex & 255)/255)
    }
    // (6.3) the colours follow the look picked in Settings (Brew's own coffee & pink by default)
    static var roast:Color { Color(brew:BrewLook.current.palette.roast) }
    static var rose:Color { Color(brew:BrewLook.current.palette.rose) }
    static var pale:Color { Color(brew:BrewLook.current.palette.pale) }
    static var cream:Color { Color(brew:BrewLook.current.palette.cream) }
    static var faded:Color { Color(brew:BrewLook.current.palette.faded) }
    static var latte:Color { Color(brew:BrewLook.current.palette.latte) }
    static var mocha:Color { Color(brew:BrewLook.current.palette.mocha) }
    /// (1.0.1) thin layers over the background: white on dark looks, dark on the light one
    static var veil:Color { BrewLook.current.light ? Color(brew:0x3a2418) : .white }
    static var ink:Color { Color(brew:BrewLook.current.palette.ink) }
}

// (6.3, 6.7) Looks: other colours and other things falling instead of cookies. Same eight as desktop Brew and cukees.com.
enum BrewLook:String,CaseIterable,Identifiable {
    case brew,midnight,matcha,ocean,mono,honey,sunset,arcade,milk
    /// (1.0.1) the first look with a light background
    var light:Bool { self == .milk }
    static let icons:[BrewLook] = [.brew,.midnight,.matcha,.ocean,.mono,.honey,.sunset,.arcade]
    var id:String { rawValue }
    static let key = "brewLook"            // what the picker shows (chosen)
    static let appliedKey = "brewLookApplied" // what every screen is drawn in: changes when Settings closes, so open sheets stay open (6.4)
    static var current:BrewLook {
        let d = UserDefaults.standard
        return BrewLook(rawValue:d.string(forKey:appliedKey) ?? d.string(forKey:key) ?? "") ?? .brew
    }
    // (6.5) synced with the account (free accounts): the newest pick wins on every device
    static let atKey = "brewLookAt", sentKey = "brewLookSentAt"
    static func picked(_ id:String) {
        let d = UserDefaults.standard
        d.set(id, forKey:key); d.set(Date().timeIntervalSince1970 * 1000, forKey:atKey)
    }
    static func toSync() -> [String:Any]? {
        let d = UserDefaults.standard, at = d.double(forKey:atKey)
        guard at > 0, at > d.double(forKey:sentKey) else { return nil }
        var out:[String:Any] = ["th":d.string(forKey:key) ?? "brew","at":at]
        if let sa = d.string(forKey:"brewSkyAmount") { out["sa"] = sa }
        return out
    }
    static func markSent(_ at:Double) { UserDefaults.standard.set(at, forKey:sentKey) }
    static func takeSynced(_ data:[String:Any]) {
        let d = UserDefaults.standard
        guard let th = data["th"] as? String, BrewLook(rawValue:th) != nil, let at = (data["at"] as? Double) ?? (data["at"] as? Int).map(Double.init),
              at > d.double(forKey:atKey) else { return }
        DispatchQueue.main.async {
            d.set(th, forKey:key); d.set(th, forKey:appliedKey); d.set(at, forKey:atKey); d.set(at, forKey:sentKey)
            if let sa = data["sa"] as? String { d.set(sa, forKey:"brewSkyAmount") }
        }
    }
    /// Apply the chosen look to the whole app (called when Settings closes).
    static func applyChosen() {
        let d = UserDefaults.standard
        let chosen = d.string(forKey:key) ?? "brew"
        if d.string(forKey:appliedKey) != chosen { d.set(chosen, forKey:appliedKey) }
    }
    struct Palette { let roast,rose,pale,cream,faded,latte,mocha,ink,glow,bit:Int }
    var palette:Palette {
        switch self {
        case .brew: return Palette(roast:0x110b08,rose:0xff7fb5,pale:0xffa6cb,cream:0xf6ebdf,faded:0x8f7767,latte:0xc8b2a0,mocha:0x2a1e18,ink:0x2a0f1c,glow:0x713646,bit:0xe8c39a)
        case .midnight: return Palette(roast:0x0a0c17,rose:0xa9b8ff,pale:0xc9d3ff,cream:0xeceeff,faded:0x8189b8,latte:0xb6bde6,mocha:0x1c2140,ink:0x0c1230,glow:0x2f3a7a,bit:0xffd88a)
        case .matcha: return Palette(roast:0x0a110c,rose:0xa8e07a,pale:0xc8efa6,cream:0xeef4e6,faded:0x85977d,latte:0xbdcdb4,mocha:0x1c2a20,ink:0x142208,glow:0x2f5a2a,bit:0xe9d8a6)
        case .ocean: return Palette(roast:0x061216,rose:0xff9f87,pale:0xffc2b3,cream:0xe6f7f9,faded:0x6f9fa6,latte:0xa9d3d9,mocha:0x133038,ink:0x2b0f08,glow:0x1f5a64,bit:0x7fe3e0)
        case .mono: return Palette(roast:0x0b0b0b,rose:0xf2f2f2,pale:0xffffff,cream:0xf4f4f4,faded:0x8c8c8c,latte:0xc4c4c4,mocha:0x202020,ink:0x111111,glow:0x3a3a3a,bit:0xbdbdbd)
        case .honey: return Palette(roast:0x140d05,rose:0xffc23d,pale:0xffd97a,cream:0xfff6e2,faded:0xa89270,latte:0xe3cfa6,mocha:0x2e200e,ink:0x2b1a02,glow:0x7a5214,bit:0xff9fc6)
        case .sunset: return Palette(roast:0x160a16,rose:0xff9d5c,pale:0xffc09a,cream:0xfff0e8,faded:0xa88a98,latte:0xe6c3c6,mocha:0x321737,ink:0x2e0f05,glow:0x7a3550,bit:0xc79bff)
        case .milk: return Palette(roast:0xfbf4ea,rose:0xc2336f,pale:0xa82a5e,cream:0x2f1d15,faded:0x86705f,latte:0x6a5445,mocha:0xf0e2d2,ink:0xfff7ef,glow:0xffd9e6,bit:0x96602f)
        case .arcade: return Palette(roast:0x08061a,rose:0x3df0ff,pale:0x9ef8ff,cream:0xecfcff,faded:0x7c8ab3,latte:0xb3c9e8,mocha:0x1a163f,ink:0x021c22,glow:0x2c2a7a,bit:0xff4fd8)
        }
    }
    var name:String { rawValue == "brew" ? "Brew" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var blurb:String {
        switch self {
        case .brew: return "Coffee & pink · cookies"
        case .midnight: return "Moons & stars"
        case .matcha: return "Leaves & blossoms"
        case .ocean: return "Fish & bubbles"
        case .mono: return "Rain & records"
        case .honey: return "Bees & honey"
        case .sunset: return "Planes & clouds"
        case .milk: return "Light · milk & cookies"
        case .arcade: return "Pixel hearts & coins"
        }
    }
    /// What falls instead of cookies: shapes drawn like the web version (FallShape). Brew itself draws its cookies.
    var falling:[FallShape] {
        switch self {
        case .brew,.milk: return []
        case .midnight: return [.moon,.star,.sparkle]
        case .matcha: return [.leaf,.blossom,.leaf]
        case .ocean: return [.fish,.shell,.starfish]
        case .mono: return [.drop,.record,.drop]
        case .honey: return [.bee,.drop,.flower]
        case .sunset: return [.plane,.sun,.cloud]
        case .arcade: return [.pixelHeart,.coin,.pixelStar]
        }
    }
    var fallColors:[Color] {
        switch self {
        case .brew,.milk: return [.latte]
        case .midnight: return [Color(brew:0xf6e7b4),Color(brew:0xffd88a),Color(brew:0xc9d3ff)]
        case .matcha: return [Color(brew:0x86c25e),Color(brew:0xf7f3e6),Color(brew:0x5f9e40)]
        case .ocean: return [Color(brew:0xff9f87),Color(brew:0xc8f4f2),Color(brew:0xffb36b)]
        case .mono: return [Color(brew:0xe9e9e9),Color(brew:0xbdbdbd),Color(brew:0xffffff)]
        case .honey: return [Color(brew:0xffc23d),Color(brew:0xffb52e),Color(brew:0xfff2cf)]
        case .sunset: return [Color(brew:0xfff4ec),Color(brew:0xff9d5c),Color(brew:0xf3d6ea)]
        case .arcade: return [Color(brew:0xff4fd8),Color(brew:0xffd23d),Color(brew:0x3df0ff)]
        }
    }
}

/// The look picker in Settings: five cards; picking one recolours the whole app.
struct LookPicker:View {
    @AppStorage(BrewLook.key) private var look = "brew"
    var body:some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:96),spacing:10)],spacing:10) {
            ForEach(BrewLook.allCases) { l in
                let on = (BrewLook(rawValue:look) ?? .brew) == l
                Button { BrewLook.picked(l.rawValue); look = l.rawValue; Haptics.tap() } label: {
                    VStack(alignment:.leading,spacing:0) {
                        HStack(spacing:6) {
                            if l.falling.isEmpty {
                                ForEach(0..<3,id:\.self) { i in Circle().fill(Color(brew:0xe8c39a)).frame(width:i == 1 ? 20 : 14,height:i == 1 ? 20 : 14) }
                            } else {
                                ForEach(Array(l.falling.enumerated()),id:\.offset) { i,shape in
                                    let d:CGFloat = i == 1 ? 22 : 16
                                    Canvas { c,size in
                                        c.translateBy(x:size.width/2,y:size.height/2); c.scaleBy(x:size.width/20,y:size.height/20)
                                        shape.draw(&c,color:l.fallColors[i % l.fallColors.count])
                                    }.frame(width:d,height:d)
                                }
                            }
                        }.frame(maxWidth:.infinity,minHeight:46)
                        .background(RadialGradient(colors:[Color(brew:l.palette.rose).opacity(0.35),Color(brew:l.palette.roast)],center:.bottom,startRadius:0,endRadius:90))
                        VStack(alignment:.leading,spacing:1) {
                            Text(l.name).font(.brew(14,"ExtraBold")).foregroundStyle(Color(brew:l.palette.rose))
                            Text(l.blurb).font(.brew(11)).foregroundStyle(Color(brew:l.palette.latte)).lineLimit(1).minimumScaleFactor(0.8)
                        }.padding(.horizontal,8).padding(.vertical,7).frame(maxWidth:.infinity,alignment:.leading)
                    }
                    .background(Color(brew:l.palette.mocha))
                    .clipShape(RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Color(brew:l.palette.rose) : Color.white.opacity(0.12),lineWidth:2))
                }.buttonStyle(BrewPress())
                .accessibilityLabel("\(l.name) look, \(l.blurb)")
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
    }
}
extension Font {
    static func brew(_ size: CGFloat, _ weight: String = "SemiBold") -> Font {
        .custom("Figtree-"+weight, size:size)
    }
}
struct Glyph: View {
    let name:String
    let size:CGFloat
    init(_ name:String,_ size:CGFloat = 22) { self.name = name; self.size = size }
    var body: some View {
        BrewArt.image(name).renderingMode(.template).resizable().frame(width:size,height:size)
    }
}

struct Cover: View {
    let song: Song?
    var large = false
    var radius: CGFloat = 5
    var liked = false
    var body: some View {
        Color.mocha.aspectRatio(1,contentMode:.fit).overlay {
            if liked {
                LinearGradient(colors:[.rose,.mocha],startPoint:.topLeading,endPoint:.bottomTrailing)
                GeometryReader { g in Glyph("heartFill",g.size.width*0.4).foregroundStyle(.white).frame(maxWidth:.infinity,maxHeight:.infinity) }
            } else if let song {
                CoverPicture(url:Cover.url(song,large:large),edge:large ? 1000 : 400) { CoverFallback(song:song) }
            } else { Glyph("music").foregroundStyle(Color.faded) }
        }.clipShape(RoundedRectangle(cornerRadius:radius))
    }
}

extension Cover {
    // Downloaded covers come from the iPhone; the big one falls back to the small one when offline.
    @MainActor static func url(_ song:Song,large:Bool) -> URL? {
        guard let key = song.cover else { return nil }
        if let local = Downloads.coverURL(key,large:large) { return local }
        if large {
            if Downloads.shared.offline, let thumb = Downloads.coverURL(key,large:false) { return thumb }
            return API.root.appendingPathComponent("m/c/"+key)
        }
        return song.art
    }
}

struct TrackLabel: View {
    let song: Song
    var active = false
    var detail: String? = nil
    var body: some View {
        HStack(spacing:12) {
            Cover(song:song).frame(width:48,height:48)
            VStack(alignment:.leading,spacing:3) {
                SongTitle(song:song,active:active).font(.brew(15))
                TrackTags(song:song,detail:detail)
            }.lineLimit(1)
            Spacer(minLength:0)
        }.contentShape(Rectangle())
    }
}
// The second line of a song row: LYRICS/VIDEO, downloaded, and the artist (or other detail).
struct TrackTags: View {
    let song: Song
    let detail: String?
    var body: some View {
        HStack(spacing:4) {
            if song.hasLyrics == true || song.video != nil {
                Text(song.video != nil ? "VIDEO" : "LYRICS")
                    .font(.brew(9,"ExtraBold")).foregroundStyle(Color.pale)
                    .padding(.horizontal,4).padding(.vertical,2).background(Color.rose.opacity(0.14),in:RoundedRectangle(cornerRadius:3))
                    .fixedSize()
            }
            DownloadMark(id:song.id)
            if song.shared == true {   // (build 48) the small ring: a song from a shared library
                Circle().strokeBorder(Color.latte,lineWidth:1.5).frame(width:7,height:7).accessibilityLabel("From a shared library")
            }
            Text(detail ?? song.artist).font(.brew(13,"Regular")).foregroundStyle(Color.faded)
        }
    }
}

struct Heart: View {
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var popped = false
    @EnvironmentObject var p: Player
    let song:Song
    var body: some View {
        let liked = p.likes.contains(song.id)
        if song.id.hasPrefix("tog:") { // (build 33) the host's copy isn't in your library: nothing to like or download
            Button { p.note("This is the host's copy. It plays for this session only.") } label: {
                Image(systemName:"person.2.fill").font(.system(size:16,weight:.semibold)).foregroundStyle(Color.rose).frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("The host's copy")
        } else {
        Button { Task { await p.like(song) } } label: {
            Glyph(liked ? "heartFill" : "heart",24).foregroundStyle(liked ? Color.rose : .cream)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.overlay { if popped && !reduce { HeartPop() } }
        .onChange(of:liked) { popped = liked }
        .accessibilityLabel(liked ? "Unlike" : "Like").sensoryFeedback(.selection,trigger:liked)
        }
    }
}
private struct BrewMixKey: EnvironmentKey { static let defaultValue:String? = nil }
extension EnvironmentValues {
    /// (build 32) the playlist a song row is shown in, so its menu can take it out again
    var brewMix:String? { get { self[BrewMixKey.self] } set { self[BrewMixKey.self] = newValue } }
}
struct SongMenu: View {
    @EnvironmentObject var p:Player
    @Environment(\.brewMix) private var inMix
    @Environment(\.brewPick) private var pickIn
    let song:Song
    @ObservedObject private var phoneMovies = PhoneVideos.shared
    @State private var pickMovie = false
    @State private var showVideos = false
    @State private var chosenMovie:PhotosPickerItem?
    @State private var movieTarget:(String,Int)?
    @State private var newList = false
    var body: some View {
        Menu {
            if song.id.hasPrefix("tog:") { // (build 33)
                Button("The host's copy: this session only",systemImage:"person.2.fill") { p.note("This is the host's copy. It plays for this session only.") }
            } else {
            if let account = p.accountID, !p.guest && !p.sample {
                let linked = phoneMovies.url(song.id,account) != nil
                Menu {
                    Button("Choose from Photos",systemImage:"photo.on.rectangle") {
                        movieTarget = (song.id,account)
                        showVideos = true
                    }
                    Button("Choose from Files",systemImage:"folder") {
                        movieTarget = (song.id,account)
                        pickMovie = true
                    }
                } label: { Label(linked ? "Replace music video" : "Link music video",systemImage:"film") }
                if linked {
                    Button("Unlink video",systemImage:"link.badge.minus") {
                        do { try PhoneVideos.shared.unlink(song.id,account); p.note("Video unlinked") }
                        catch { p.note("Couldn't unlink video") }
                    }
                }
            }
            if song.hasLyrics == true && !p.visitor { Button("Rhythm game",systemImage:"gamecontroller") { p.game = GameOpen(song:song) } }
            if song.hasLyrics == true && LyricFix.mine(song.id) && !p.guest && !p.sample { Button("Fix or remove lyrics",systemImage:"character.cursor.ibeam") { p.lyricFix = LyricJob(song:song) } } // (1.2)
            if song.hasLyrics == true { Button("Share lyrics as a picture",systemImage:"quote.bubble") { p.lyricCard = song } }
            if MyMusic.isLocal(song.id) { Button("Edit song",systemImage:"pencil") { p.editing = song } }
            if p.own && LyricFix.mine(song.id) { More(song:song) } // (1.2)
            if let pickIn { Button("Select",systemImage:"checkmark.circle") { PickList.shared.begin(pickIn,song.id) } }
            Button("Play next", systemImage:"text.insert") { p.playNext(song) }
            Button("Add to queue",systemImage:"text.append") { p.append(song); p.note("Added to queue") }
            // (build 32) playlists on the iPhone
            if !p.guest && !p.sample && !song.id.hasPrefix("tog:") {   // (build 49) shared songs too: the playlist is yours, the song stays as it is
                Menu {
                    Button("New playlist…",systemImage:"plus") { newList = true }
                    ForEach(p.mixes) { m in Button(m.name) { Task { await p.addToPlaylist(m.id,[song.id]) } } }
                } label: { Label("Add to playlist",systemImage:"text.badge.plus") }
                if let inMix, let m = p.mixes.first(where:{ $0.id == inMix }) {
                    Button("Remove from this playlist",systemImage:"minus.circle") { Task { await p.removeFromPlaylist(m.id,song.id) } }
                }
            }
            if MyMusic.isLocal(song.id) {
                Button("Remove from Brew",systemImage:"trash",role:.destructive) {
                    p.ask = Ask(title:"Remove \u{201C}\(song.title)\u{201D} from Brew?",text:"Only Brew's copy on this iPhone goes. The original file in the Files app stays.",button:"Remove") { [p] in p.removeOwn([song.id]) }
                }
            } else if song.shared == true {
                Button("From a shared library",systemImage:"circle") { p.note("This song is from a library that is shared with you. It streams, and it stays as it is.") }
            } else if !p.guest && Downloads.shared.has(song.id) {
                Button("Remove download",systemImage:"trash") { Downloads.shared.remove([song]) }
            } else if !p.guest {
                Button("Download",systemImage:"arrow.down.circle") { Downloads.shared.download([song]) }
            }
            Button(p.likes.contains(song.id) ? "Unlike" : "Like",systemImage:"heart") { Task { await p.like(song) } }
            if p.groupsVersions && p.versions(of:song).count > 1 && !p.isMain(song) {
                Button("Make this the main version",systemImage:"checkmark.circle") { p.makeMain(song) }
            }
            }
        } label: { Glyph("more").frame(width:44,height:44).contentShape(Rectangle()) }.accessibilityLabel("More for "+song.title)
        .photosPicker(isPresented:$showVideos,selection:$chosenMovie,matching:.videos,preferredItemEncoding:.current)
        .onChange(of:chosenMovie) { _, item in
            guard let item, let (id,account) = movieTarget, account == p.accountID else { return }
            chosenMovie = nil
            SongLinks.shared.pick(item,player:p,direct:id)
        }
        .fileImporter(isPresented:$pickMovie,allowedContentTypes:[.mpeg4Movie,.quickTimeMovie]) { result in
            guard let (id,account) = movieTarget, account == p.accountID, case .success(let file) = result else { return }
            Task {
                do {
                    try await PhoneVideos.shared.link(file,id,account)
                    UserDefaults.standard.set(true,forKey:"brewVideo")
                    p.note("Music video linked on this iPhone")
                } catch { p.note("Couldn't link video. Choose a playable MP4 or MOV and check free space.") }
            }
        }
        .sheet(isPresented:$newList) { NewPlaylistSheet(including:[song.id]).environmentObject(p) }
    }
}

struct SongRows: View {
    @EnvironmentObject var p:Player
    let tracks:[Song]
    let label:String
    var entrance = false
    var numbered = false
    // Long lists (an artist's songs) show this many first, with "Show all".
    var limit:Int? = nil
    @AppStorage("brewGroupVersions") private var grouping = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var open = Set<String>()
    @State private var all = false
    @ObservedObject private var pick = PickList.shared // (1.2)
    private var picking:Bool { pick.label == label }
    var body: some View {
        // Versions of a song share one row, like the web: "2 VERSIONS ⌄" opens them.
        let groups = grouping ? p.catalog.grouped(tracks,plays:p.plays,main:p.mainVersions)
                              : tracks.map { VersionGroup(key:$0.id,main:$0,members:[$0]) }
        let mains = groups.map(\.main)
        let cut = limit.map { !all && groups.count > $0 + 2 } ?? false
        let shown = cut ? Array(groups.prefix(limit ?? groups.count)) : groups
        LazyVStack(spacing:0) {
            if picking { Button { pick.all(groups.map(\.main.id)) } label: { Text(pick.ids.count == groups.count ? "Select none" : "Select all").font(.brew(14,"ExtraBold")).foregroundStyle(Color.rose).frame(maxWidth:.infinity,minHeight:40,alignment:.leading).contentShape(Rectangle()) } }
            ForEach(Array(shown.enumerated()),id:\.offset) { i,g in
                row(g,at:i,mains:mains)
                if open.contains(g.key) {
                    ForEach(g.members,id:\.id) { v in
                        versionRow(v,group:g,at:i,mains:mains)
                            .transition(.opacity.combined(with:.move(edge:.top)))
                    }
                }
            }
            if cut {
                Button { withAnimation(reduce ? nil : .easeOut(duration:0.25)) { all = true } } label: {
                    Text("Show all \(groups.count) songs").font(.brew(14,"ExtraBold"))
                        .padding(.horizontal,18).padding(.vertical,10).background(Color.rose.opacity(0.14),in:Capsule())
                }.padding(.top,10)
            }
        }
    }
    private func play(_ list:[Song],_ i:Int) {
        guard !p.justSwiped else { return }
        p.begin(list,at:i,from:label)
    }
    private func flip(_ key:String) {
        guard !p.justSwiped else { return }
        Haptics.tick()
        withAnimation(reduce ? nil : .snappy(duration:0.26)) {
            if open.contains(key) { open.remove(key) } else { open.insert(key) }
        }
    }
    @ViewBuilder private func row(_ g:VersionGroup,at i:Int,mains:[Song]) -> some View {
        let t = g.main
        let opened = open.contains(g.key)
        // Only light up the playing song in the list it is playing from (a playlist, not also its album).
        // A closed group lights up when any of its versions plays.
        let here = p.source == label && (p.current?.id == t.id || (!opened && g.members.contains { $0.id == p.current?.id }))
        HStack(spacing:4) {
            if g.members.count > 1 {
                // Separate buttons side by side: the versions pill opens the group, the rest plays the song.
                HStack(spacing:12) {
                    Button { play(mains,i) } label: { Cover(song:t).frame(width:48,height:48) }
                    VStack(alignment:.leading,spacing:3) {
                        Button { play(mains,i) } label: {
                            SongTitle(song:t,active:here).font(.brew(15)).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }
                        HStack(spacing:5) {
                            Button { flip(g.key) } label: {
                                HStack(spacing:3) {
                                    Text("\(g.members.count) VERSIONS").font(.brew(9,"ExtraBold"))
                                    Image(systemName:"chevron.down").font(.system(size:8,weight:.heavy))
                                        .rotationEffect(.degrees(opened ? 180 : 0))
                                }
                                .foregroundStyle(opened ? Color.ink : Color.pale)
                                .padding(.horizontal,6).padding(.vertical,3)
                                .background(opened ? Color.rose : Color.rose.opacity(0.16),in:Capsule())
                                .padding(.vertical,8).contentShape(Rectangle()).padding(.vertical,-8)
                                .fixedSize()
                            }.accessibilityLabel(opened ? "Hide versions" : "Show \(g.members.count) versions")
                            Button { play(mains,i) } label: {
                                TrackTags(song:t,detail:nil).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            }
                        }
                    }.lineLimit(1)
                }
            } else {
                Button { play(mains,i) } label: { TrackLabel(song:t,active:here) }
            }
            if here { Meter(playing:p.playing) }
            if p.likes.contains(t.id) { Glyph("heartFill",15).foregroundStyle(Color.rose) }
            SongMenu(song:t).foregroundStyle(Color.faded).environment(\.brewPick,label)
        }.frame(minHeight:62).padding(.leading,6)
        .allowsHitTesting(!picking)
        .background { if here { RoundedRectangle(cornerRadius:7).fill(Color.rose.opacity(0.12)) } }
        .overlay(alignment:.leading) { if here { Capsule().fill(Color.rose).frame(width:2,height:46) } }
        .modifier(SwipeToQueue(song:t))
        .overlay { if picking {
            let on = pick.ids.contains(t.id)
            Button { pick.flip(t.id) } label: {
                HStack { Spacer(); Image(systemName:on ? "checkmark.circle.fill" : "circle").font(.system(size:24,weight:.semibold)).foregroundStyle(on ? Color.rose : Color.faded).frame(width:44,height:44).background(Color.roast.opacity(0.85),in:Circle()) }
                    .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.rose.opacity(on ? 0.12 : 0.001),in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(t.title).accessibilityAddTraits(on ? .isSelected : [])
        } }
        .modifier(Rise(index:entrance ? i : 99))
    }
    // An opened version: "(v1.2)" big, then MAIN and the full title, on a thin line under the cover.
    @ViewBuilder private func versionRow(_ v:Song,group g:VersionGroup,at i:Int,mains:[Song]) -> some View {
        let here = p.source == label && p.current?.id == v.id
        HStack(spacing:4) {
            Button {
                var list = mains
                if list.indices.contains(i) { list[i] = v }
                play(list,i)
            } label: {
                HStack(spacing:12) {
                    Capsule().fill(Color.rose.opacity(0.4)).frame(width:2).frame(maxHeight:.infinity).frame(width:48)
                    VStack(alignment:.leading,spacing:3) {
                        Text(v.versionLabel).font(.brew(15,"Bold")).foregroundStyle(here ? Color.rose : Color.cream)
                        HStack(spacing:4) {
                            if v.id == g.main.id {
                                Text("MAIN").font(.brew(9,"ExtraBold")).foregroundStyle(Color.ink)
                                    .padding(.horizontal,5).padding(.vertical,2).background(Color.rose,in:RoundedRectangle(cornerRadius:3)).fixedSize()
                            }
                            TrackTags(song:v,detail:v.title)
                        }
                    }.lineLimit(1)
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }
            if here { Meter(playing:p.playing) }
            if p.likes.contains(v.id) { Glyph("heartFill",15).foregroundStyle(Color.rose) }
            SongMenu(song:v).foregroundStyle(Color.faded)
        }.frame(minHeight:52).padding(.leading,6)
        .background { RoundedRectangle(cornerRadius:7).fill(Color.rose.opacity(here ? 0.12 : 0.04)) }
        .modifier(SwipeToQueue(song:v))
    }
}
// Sideways swipes on song rows (0.7). On iOS 18+ a UIKit pan recognizer decides in the first few points
// whether a drag is sideways; if not, it steps aside at once so the list scrolls normally. When it does
// take a swipe it also cancels the touch for the row's button, so a swipe never plays the song.
final class SidewaysPan:UIPanGestureRecognizer,UIGestureRecognizerDelegate {
    var direction:CGFloat = 1
    private var start:CGPoint?
    // Gives up right away on an up/down drag, so the list scrolls with no wait. (Works even if SwiftUI
    // takes over the delegate below.)
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent) {
        start = touches.first?.location(in:view)
        super.touchesBegan(touches,with:event)
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent) {
        if state == .possible, let start, let now = touches.first?.location(in:view) {
            let dx = now.x - start.x, dy = now.y - start.y
            if hypot(dx,dy) > 6 && !(dx * direction > 0 && abs(dx) > abs(dy) * 1.4) { state = .failed; return }
        }
        super.touchesMoved(touches,with:event)
    }
    override func reset() {
        super.reset()
        start = nil
    }
    override func shouldBeRequiredToFail(by other:UIGestureRecognizer) -> Bool {
        other.view is UIScrollView || super.shouldBeRequiredToFail(by:other)
    }
    func gestureRecognizerShouldBegin(_ recognizer:UIGestureRecognizer) -> Bool {
        let v = velocity(in:view)
        return v.x * direction > 0 && abs(v.x) > abs(v.y) * 1.4
    }
    // The list's own scrolling waits only for this quick sideways check.
    func gestureRecognizer(_ recognizer:UIGestureRecognizer,shouldBeRequiredToFailBy other:UIGestureRecognizer) -> Bool {
        other.view is UIScrollView
    }
}
@available(iOS 18.0, *)
struct SidewaysSwipe:UIGestureRecognizerRepresentable {
    let direction:CGFloat
    let changed:(CGFloat) -> Void
    let finished:(Bool) -> Void
    func makeUIGestureRecognizer(context:Context) -> SidewaysPan {
        let pan = SidewaysPan(target:nil,action:nil)
        pan.direction = direction
        pan.delegate = pan
        return pan
    }
    func handleUIGestureRecognizerAction(_ pan:SidewaysPan,context:Context) {
        switch pan.state {
        case .began,.changed: changed(pan.translation(in:pan.view).x)
        case .ended: finished(true)
        case .cancelled,.failed: finished(false)
        default: break
        }
    }
}

// Shared by "swipe right to queue" and "swipe left to remove".
struct SwipeRow:ViewModifier {
    let direction:CGFloat
    let icon:String
    let label:String
    let action:() -> Void
    @EnvironmentObject var p:Player
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shift:CGFloat = 0
    @State private var armed = false
    @State private var tracking = false
    @State private var decided = false
    @GestureState private var dragging = false
    private var line:CGFloat { direction > 0 ? 76 : 86 }
    private func move(_ dx:CGFloat) {
        p.lastSwipe = Date()
        shift = direction > 0 ? max(0,min(120,dx * 0.8)) : min(0,max(-130,dx * 0.8))
        let ready = abs(shift) >= line
        if ready != armed { armed = ready }
    }
    private func settle(_ done:Bool) {
        let fire = done && armed
        if tracking || decided || shift != 0 { p.lastSwipe = Date() }
        tracking = false
        decided = false
        armed = false
        withAnimation(reduce ? nil : .spring(response:0.32,dampingFraction:0.78)) { shift = 0 }
        if fire { action() }
    }
    private var pill:some View {
        HStack(spacing:6) {
            Image(systemName:icon).font(.system(size:13,weight:.bold))
            Text(label).font(.brew(13,"ExtraBold"))
        }
        .foregroundStyle(armed ? Color.ink : Color.pale)
        .padding(.horizontal,12).padding(.vertical,7)
        .background(armed ? Color.rose : Color.rose.opacity(0.16),in:Capsule())
        .scaleEffect(armed && !reduce ? 1.06 : 1)
        .opacity(Double(min(1,abs(shift)/36)))
        .animation(reduce ? nil : .snappy(duration:0.18),value:armed)
    }
    @ViewBuilder func body(content:Content) -> some View {
        let base = content
            .offset(x:shift)
            .background(alignment:direction > 0 ? .leading : .trailing) {
                if abs(shift) > 2 { pill.padding(direction > 0 ? .leading : .trailing,8) }
            }
            .sensoryFeedback(.impact(weight:.medium),trigger:armed) { _,now in now }
        if #available(iOS 18.0, *) {
            base.gesture(SidewaysSwipe(direction:direction,changed:{ move($0) },finished:{ settle($0) }))
        } else {
            base.simultaneousGesture(
                DragGesture(minimumDistance:16)
                    .updating($dragging) { _,state,_ in state = true }
                    .onChanged { v in
                        let dx = v.translation.width, dy = v.translation.height
                        if !decided {
                            decided = true
                            tracking = dx * direction > 0 && abs(dx) > abs(dy) * 1.6
                        }
                        guard tracking else { return }
                        move(dx)
                    }
                    .onEnded { _ in settle(true) }
            )
            .onChange(of:dragging) { _,now in if !now && (tracking || decided) { settle(false) } }
        }
    }
}
struct SwipeToQueue:ViewModifier {
    @EnvironmentObject var p:Player
    let song:Song
    func body(content:Content) -> some View {
        content.modifier(SwipeRow(direction:1,icon:"text.append",label:"Queue") {
            let idle = !p.loaded
            p.append(song)
            p.note(idle ? "Playing " + song.title : "Added to queue")
        })
    }
}

struct ProgressLine: View {
    @ObservedObject var progress:PlaybackProgress
    let duration:Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Color.veil.opacity(0.15)).overlay(alignment:.leading) {
                Capsule().fill(Color.cream).frame(width:g.size.width * min(1,progress.time/max(1,duration)))
            }
        }.frame(height:2)
    }
}

enum BrewArt {
    private static let symbols = [
        "home":"house.fill", "search":"magnifyingglass", "library":"books.vertical.fill",
        "upload":"square.and.arrow.up", "settings":"gearshape", "heart":"heart",
        "heartFill":"heart.fill", "more":"ellipsis", "lyrics":"quote.bubble",
        "prev":"backward.end.fill", "next":"forward.end.fill", "play":"play.fill",
        "pause":"pause.fill", "queue":"list.bullet", "repeat":"repeat", "repeat1":"repeat.1",
        "chevDown":"chevron.down", "chevLeft":"chevron.left", "shuffle":"shuffle",
        "plus":"plus", "music":"music.note", "cup":"cup.and.saucer.fill", "vinyl":"opticaldisc"
    ]
    static func original(_ key:String) -> UIImage? {
        UIImage(named:"BrewArt-"+key) ?? UIImage(named:"brew-"+key+".png")
    }
    static func image(_ key:String) -> Image {
        if let asset = original(key) { return Image(uiImage:asset) }
        return Image(systemName:symbols[key] ?? "music.note")
    }
}


/// (6.4) The things that fall in each look, drawn in a 20 × 20 box around (0, 0), the same shapes as desktop Brew and cukees.com.
enum FallShape {
    case moon,star,sparkle,leaf,blossom,fish,shell,starfish,drop,record,bee,flower,plane,sun,cloud,pixelHeart,coin,pixelStar
    private static func starPath(_ n:Int,_ ro:CGFloat,_ ri:CGFloat) -> Path {
        var p = Path()
        for i in 0..<(n*2) {
            let r = i % 2 == 0 ? ro : ri, a = CGFloat(i) * .pi / CGFloat(n) - .pi/2
            let pt = CGPoint(x:cos(a)*r,y:sin(a)*r)
            if i == 0 { p.move(to:pt) } else { p.addLine(to:pt) }
        }
        p.closeSubpath(); return p
    }
    /// (6.7) pixel art for Arcade: each "#" is one square
    private static func pixels(_ rows:[String],_ c:inout GraphicsContext,_ color:Color,_ second:Color? = nil) {
        let p:CGFloat = 2.8, w = CGFloat(rows.first?.count ?? 0), h = CGFloat(rows.count)
        for (j,row) in rows.enumerated() { for (i,ch) in row.enumerated() where ch != "." {
            c.fill(Path(CGRect(x:(CGFloat(i) - w/2)*p,y:(CGFloat(j) - h/2)*p,width:p,height:p)),with:.color(ch == "y" ? (second ?? color) : color))
        } }
    }
    func draw(_ c:inout GraphicsContext,color:Color) {
        switch self {
        case .bee:
            c.fill(Path(ellipseIn:CGRect(x:-6,y:-9.5,width:6,height:8)),with:.color(.white.opacity(0.75)))
            c.fill(Path(ellipseIn:CGRect(x:0,y:-9.5,width:6,height:8)),with:.color(.white.opacity(0.75)))
            let body = Path(ellipseIn:CGRect(x:-8,y:-4,width:16,height:11))
            c.fill(body,with:.color(color))
            var cc = c; cc.clip(to:body)
            for sx in [-4.0,0.0,4.0] { cc.fill(Path(CGRect(x:sx,y:-5,width:2,height:14)),with:.color(Color(brew:0x3a2410))) }
            c.fill(Path(ellipseIn:CGRect(x:-10.5,y:-2.5,width:5,height:5)),with:.color(Color(brew:0x3a2410)))
        case .flower:
            for k in 0..<6 {
                var cc = c; cc.rotate(by:.radians(Double(k) * .pi / 3))
                cc.fill(Path(ellipseIn:CGRect(x:-2.8,y:-9.5,width:5.6,height:8)),with:.color(color))
            }
            c.fill(Path(ellipseIn:CGRect(x:-3,y:-3,width:6,height:6)),with:.color(Color(brew:0xffb52e)))
        case .plane:
            var cc = c; cc.rotate(by:.radians(-0.35))
            var a = Path(); a.move(to:CGPoint(x:10,y:0)); a.addLine(to:CGPoint(x:-9,y:-6)); a.addLine(to:CGPoint(x:-4.5,y:0)); a.closeSubpath()
            cc.fill(a,with:.color(color))
            var b = Path(); b.move(to:CGPoint(x:10,y:0)); b.addLine(to:CGPoint(x:-4.5,y:0)); b.addLine(to:CGPoint(x:-7.5,y:5.5)); b.closeSubpath()
            cc.fill(b,with:.color(Color(brew:0xe8cfe0)))
        case .sun:
            for k in 0..<10 {
                let a = Double(k) * .pi / 5
                var r = Path(); r.move(to:CGPoint(x:cos(a)*6.8,y:sin(a)*6.8)); r.addLine(to:CGPoint(x:cos(a)*10,y:sin(a)*10))
                c.stroke(r,with:.color(Color(brew:0xffb36b)),style:StrokeStyle(lineWidth:1.5,lineCap:.round))
            }
            c.fill(Path(ellipseIn:CGRect(x:-5.3,y:-5.3,width:10.6,height:10.6)),with:.color(color))
        case .cloud:
            var p = Path()
            p.addEllipse(in:CGRect(x:-9,y:-2.5,width:8.5,height:8.5)); p.addEllipse(in:CGRect(x:-5.3,y:-7,width:10.6,height:10.6)); p.addEllipse(in:CGRect(x:0.8,y:-3,width:8.5,height:8.5))
            p.addRect(CGRect(x:-4.5,y:1,width:9.5,height:4.5))
            c.fill(p,with:.color(color))
        case .pixelHeart: Self.pixels([".##.##.","#######","#######",".#####.","..###..","...#..."],&c,color)
        case .coin: Self.pixels(["..###..",".#yyy#.","#yy#yy#","#yy#yy#","#yy#yy#",".#yyy#.","..###.."],&c,Color(brew:0xb8860b),color)
        case .pixelStar: Self.pixels(["...#...","...#...",".#####.","#######",".#####.",".##.##.","#.....#"],&c,color)
        case .moon:
            var p = Path(ellipseIn:CGRect(x:-8,y:-8,width:16,height:16))
            p.addEllipse(in:CGRect(x:-3,y:-11,width:14,height:14))
            c.fill(p,with:.color(color),style:FillStyle(eoFill:true))
        case .star: c.fill(Self.starPath(5,9,3.8),with:.color(color))
        case .sparkle: c.fill(Self.starPath(4,9.5,2.6),with:.color(color))
        case .leaf:
            var p = Path()
            p.move(to:CGPoint(x:0,y:-10))
            p.addCurve(to:CGPoint(x:0,y:10),control1:CGPoint(x:7,y:-5),control2:CGPoint(x:6,y:5))
            p.addCurve(to:CGPoint(x:0,y:-10),control1:CGPoint(x:-6,y:5),control2:CGPoint(x:-7,y:-5))
            c.fill(p,with:.color(color))
            var v = Path(); v.move(to:CGPoint(x:0,y:-8)); v.addLine(to:CGPoint(x:0,y:9))
            c.stroke(v,with:.color(.black.opacity(0.3)),lineWidth:0.8)
        case .blossom:
            for k in 0..<5 {
                var cc = c; cc.rotate(by:.radians(Double(k) * 2 * .pi / 5))
                cc.fill(Path(ellipseIn:CGRect(x:-3.2,y:-9.5,width:6.4,height:9)),with:.color(color))
            }
            c.fill(Path(ellipseIn:CGRect(x:-2.3,y:-2.3,width:4.6,height:4.6)),with:.color(Color(brew:0xe9c45a)))
        case .fish:
            c.fill(Path(ellipseIn:CGRect(x:-8,y:-4.2,width:14,height:8.4)),with:.color(color))
            var t = Path(); t.move(to:CGPoint(x:5,y:0)); t.addLine(to:CGPoint(x:10,y:-4.5)); t.addLine(to:CGPoint(x:10,y:4.5)); t.closeSubpath()
            c.fill(t,with:.color(color))
            c.fill(Path(ellipseIn:CGRect(x:-6,y:-2,width:2,height:2)),with:.color(Color(brew:0x2b0f08)))
        case .shell:
            var p = Path(); p.move(to:CGPoint(x:0,y:8)); p.addLine(to:CGPoint(x:-9,y:-1.5)); p.addQuadCurve(to:CGPoint(x:9,y:-1.5),control:CGPoint(x:0,y:-11)); p.closeSubpath()
            c.fill(p,with:.color(color))
            for a in [-0.9,-0.45,0,0.45,0.9] {
                var r = Path(); r.move(to:CGPoint(x:0,y:7)); r.addLine(to:CGPoint(x:sin(a)*8.5,y:-cos(a)*6.5-0.8))
                c.stroke(r,with:.color(.black.opacity(0.18)),lineWidth:0.8)
            }
        case .starfish:
            c.fill(Self.starPath(5,9.5,4.2),with:.color(color))
        case .drop:
            var p = Path(); p.move(to:CGPoint(x:0,y:-10))
            p.addCurve(to:CGPoint(x:6,y:4),control1:CGPoint(x:4,y:-3),control2:CGPoint(x:6,y:1))
            p.addArc(center:CGPoint(x:0,y:4),radius:6,startAngle:.degrees(0),endAngle:.degrees(180),clockwise:false)
            p.addCurve(to:CGPoint(x:0,y:-10),control1:CGPoint(x:-6,y:1),control2:CGPoint(x:-4,y:-3))
            c.fill(p,with:.color(color))
        case .record:
            c.fill(Path(ellipseIn:CGRect(x:-9.5,y:-9.5,width:19,height:19)),with:.color(Color(brew:0x1b1b1b)))
            c.stroke(Path(ellipseIn:CGRect(x:-9.5,y:-9.5,width:19,height:19)),with:.color(.white.opacity(0.45)),lineWidth:0.8)
            for r in [7.5,6.0,4.6] { c.stroke(Path(ellipseIn:CGRect(x:-r,y:-r,width:r*2,height:r*2)),with:.color(.white.opacity(0.14)),lineWidth:0.5) }
            c.fill(Path(ellipseIn:CGRect(x:-2.7,y:-2.7,width:5.4,height:5.4)),with:.color(color))
        }
    }
}
