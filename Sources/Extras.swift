import SwiftUI
import UIKit

// Brew iPhone 0.9 extras: practice loop, nightstand clock, vinyl cover, what's new, handoff from your PC.

// ---------------- practice loop ----------------
// Long-press a lyric line → "Practice this line" (or the next one too). The song keeps jumping back to the
// start of the line, a little before it, until you stop. Speed 0.5× / 0.75× / 1× in the banner.
@MainActor final class BrewPractice:ObservableObject {
    static let shared = BrewPractice()
    @Published private(set) var range:ClosedRange<Double>?
    @Published private(set) var lines:ClosedRange<Int>?
    private var song = ""
    func start(_ p:Player,song id:String,from:Double,to:Double,lines:ClosedRange<Int>) {
        song = id
        range = max(0,from - 0.25)...max(from + 0.5,to)
        self.lines = lines
        Haptics.tap(0.6)
        p.seek(range!.lowerBound)
        if !p.playing { p.toggle() }
    }
    /// (1.2) a part of the song, from the Beat corner
    func part(_ p:Player,from:Double,to:Double) {
        guard let id = p.current?.id, to > from + 0.2 else { return }
        song = id; range = max(0,from)...to; lines = nil; Haptics.tap(0.6); p.seek(max(0,from)); if !p.playing { p.toggle() }
    }
    func stop(_ p:Player?) {
        guard range != nil else { return }
        range = nil; lines = nil; song = ""
        if let p, p.speed != 1 { p.changeSpeed(1) }
    }
    // from the player's clock (BrewSocial.observe)
    func check(_ p:Player) {
        guard let r = range else { return }
        guard p.current?.id == song else { stop(p); return }
        if p.playing && (p.seconds > r.upperBound || p.seconds < r.lowerBound - 2) { p.seek(r.lowerBound) }
    }
}

struct PracticeBanner:View {
    @EnvironmentObject var p:Player
    @ObservedObject private var practice = BrewPractice.shared
    var body:some View {
        if let lines = practice.lines {
            HStack(spacing:10) {
                Image(systemName:"repeat").foregroundStyle(Color.rose).symbolEffect(.pulse)
                Text(lines.lowerBound == lines.upperBound ? "Practising line \(lines.lowerBound + 1)" : "Practising lines \(lines.lowerBound + 1)–\(lines.upperBound + 1)")
                    .font(.brew(13.5,"Bold")).lineLimit(1)
                Spacer(minLength:4)
                ForEach([Float(0.5),0.75,1],id:\.self) { v in
                    Button { p.changeSpeed(v) } label: { Text(String(format:"%g×",v)).font(.brew(12.5,"ExtraBold")).frame(minWidth:38,minHeight:32).foregroundStyle(p.speed == v ? Color.ink : .latte).background(p.speed == v ? Color.rose : .clear,in:Capsule()) }
                }
                Button { withAnimation(.snappy) { practice.stop(p) } } label: { Image(systemName:"xmark").font(.system(size:13,weight:.bold)).frame(width:32,height:32) }
                    .accessibilityLabel("Stop practising")
            }
            .padding(.leading,14).padding(.trailing,6).padding(.vertical,6)
            .background(Color.mocha.opacity(0.94),in:Capsule())
            .overlay(Capsule().stroke(Color.rose.opacity(0.3)))
            .shadow(color:.black.opacity(0.35),radius:12,y:6)
            .transition(.move(edge:.top).combined(with:.opacity))
        }
    }
}

// ---------------- nightstand ----------------
// A big calm clock for the bedside: the time, the date, the song and the line being sung. The screen stays on
// while it's open (and dims itself after a while). Tap to leave.
struct Nightstand:View {
    @EnvironmentObject var p:Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var dim = false
    @State private var breathe = false
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) { context in
            ZStack {
                Color(brew:0x070403).ignoresSafeArea()
                RadialGradient(colors:[Color.rose.opacity(0.12),.clear],center:.init(x:0.5,y:0.38),startRadius:10,endRadius:320)
                    .scaleEffect(breathe ? 1.08 : 0.96).ignoresSafeArea()
                VStack(spacing:10) {
                    Spacer()
                    Text(context.date.formatted(date:.omitted,time:.shortened))
                        .font(.custom("BagelFatOne-Regular",size:92)).minimumScaleFactor(0.4).lineLimit(1)
                        .foregroundStyle(Color(brew:0xffd6e7)).shadow(color:Color.rose.opacity(0.3),radius:30)
                        .contentTransition(.numericText()).animation(reduce ? nil : .snappy,value:context.date.formatted(date:.omitted,time:.shortened))
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.brew(19,"Bold")).foregroundStyle(Color.latte)
                    Spacer().frame(height:28)
                    if let t = p.current {
                        HStack(spacing:12) {
                            Cover(song:t,radius:8).frame(width:54,height:54)
                            VStack(alignment:.leading,spacing:2) {
                                Text(t.title).font(.brew(17,"Bold")).lineLimit(1)
                                Text((p.playing ? "" : "Paused · ") + t.artist).font(.brew(14)).foregroundStyle(Color.faded).lineLimit(1)
                            }
                        }.padding(.horizontal,30)
                        Text(p.lockLine ?? " ").font(.brew(22,"ExtraBold")).foregroundStyle(Color.pale)
                            .multilineTextAlignment(.center).padding(.horizontal,26).frame(minHeight:64)
                            .id(p.lockLine ?? "").transition(.opacity.combined(with:.offset(y:8)))
                            .animation(reduce ? nil : .easeOut(duration:0.4),value:p.lockLine)
                    }
                    Spacer()
                    Text("Tap to leave").font(.brew(12)).foregroundStyle(Color.faded.opacity(0.7)).padding(.bottom,10)
                }
            }
            .brightness(dim ? -0.45 : 0).animation(.easeInOut(duration:2),value:dim)
        }
        .foregroundStyle(Color.cream).contentShape(Rectangle())
        .onTapGesture { if dim { dim = false } else { dismiss() } }
        .statusBarHidden()
        .task {
            UIApplication.shared.isIdleTimerDisabled = true
            if !reduce { withAnimation(.easeInOut(duration:8).repeatForever()) { breathe = true } }
            try? await Task.sleep(for:.seconds(45))
            dim = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

// ---------------- vinyl ----------------
// Settings → Vinyl cover: the player's cover becomes a record label on a spinning disc (spins only while playing).
struct VinylCover:View {
    let song:Song
    let playing:Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var offset = 0.0   // so the record carries on from where it stopped
    @State private var frozen = 0.0   // the angle while paused
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/60,paused:!playing || reduce)) { context in
            GeometryReader { g in
                let w = min(g.size.width,g.size.height)
                ZStack {
                    Circle().fill(RadialGradient(colors:[Color(brew:0x241915),Color(brew:0x0b0706)],center:.center,startRadius:1,endRadius:w/2))
                    ForEach(0..<8,id:\.self) { i in
                        Circle().stroke(Color.white.opacity(i % 3 == 0 ? 0.07 : 0.035),lineWidth:0.8)
                            .frame(width:w*(0.76+CGFloat(i)*0.031),height:w*(0.76+CGFloat(i)*0.031))
                    }
                    Cover(song:song,large:true,radius:w).frame(width:w*0.72,height:w*0.72)
                        .overlay(Circle().stroke(Color.rose.opacity(0.4),lineWidth:2))
                    Circle().fill(Color(brew:0x0b0706)).frame(width:w*0.035,height:w*0.035)
                }
                .frame(width:w,height:w)
                .rotationEffect(.degrees(playing && !reduce ? (Self.turn(context.date) + offset).truncatingRemainder(dividingBy:360) : frozen))
                .overlay {   // the light on the record doesn't turn with it
                    Circle().fill(AngularGradient(colors:[.clear,.white.opacity(0.08),.clear,.clear,.white.opacity(0.05),.clear],center:.center))
                        .frame(width:w,height:w).allowsHitTesting(false)
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .aspectRatio(1,contentMode:.fit)
        .shadow(color:.black.opacity(0.55),radius:24,y:14)
        .onChange(of:playing,initial:true) {
            if playing { offset = frozen - Self.turn(Date()) }
            else { frozen = (Self.turn(Date()) + offset).truncatingRemainder(dividingBy:360) }
        }
    }
    // 33⅓ rpm would be dizzying on a phone: one turn every 5.5 s.
    static func turn(_ d:Date) -> Double { (d.timeIntervalSinceReferenceDate * 360 / 5.5).truncatingRemainder(dividingBy:360) }
}

// ---------------- what's new ----------------
struct WhatsNew:View {
    static let version = "1.2"
    /// someone who had Brew already sees what changed; a new person sees what Brew is
    static var updating:Bool { UserDefaults.standard.string(forKey:"brewNews") != nil }
    @State private var update = WhatsNew.updating
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var p:Player
    @State private var shown = false
    // 6.0 / iOS 1.0: Brew is a player for your own music files, the same app as cukees.com.
    private var items:[(String,LocalizedStringKey,LocalizedStringKey)] {
        if update {
            return [
                ("ipad.and.iphone","Brew on the iPad","A sidebar with your playlists, and the lyrics next to the song."),
                ("questionmark.circle.fill","Guess the song","One second of your own music, four titles. On the Home page."),
                ("gamecontroller.fill","A better rhythm game","The line being sung lights up as you hit it. After a song you see if you tap early or late, and one tap fixes it."),
                ("character.cursor.ibeam","Fix lyrics","In the lyrics: tap the pen, or hold a line. Change a word, move a line, or remove wrong lyrics."),
                ("wand.and.stars","Playlists that fill themselves","Library → Playlists → Smart playlist. Or make one from a file, and drag them into your own order."),
                ("arrowshape.up.fill","What plays next?","In a listening session everybody votes, or wishes a song."),
                ("lock.fill","Lyrics that fit the Lock Screen","Long lines come in pieces, each when it's sung."),
                ("trash.fill","Recently deleted","Songs and playlists you delete wait 30 days in Settings."),
                ("person.crop.square","Your own banner","Your picture, banner, animal and pinned songs: Friends → Customize. Profile pictures can move."),
                ("infinity","No silence between songs","Brew skips silence at the start and end of a song."),
                ("checkmark.circle.fill","Several songs at once","••• → Select, then play, like, add or remove them together."),
                ("slider.vertical.3","Your own sound","Settings → Sound → My own: five sliders."),
                ("bubble.left.and.bubble.right.fill","Join the Discord","The server is one tap away: in Friends and in Settings.")
            ]
        }
        var list:[(String,LocalizedStringKey,LocalizedStringKey)] = [
            ("folder.fill","Your music, your files","Brew plays the songs you own. Add files or whole folders from the Files app: MP3, M4A, FLAC, WAV and more."),
            ("text.quote","Lyrics that follow along",".lrc files with the same name come along and light up line by line. Synced lyrics from your PC show up here too."),
            ("arrow.triangle.2.circlepath","Synced across devices","Likes, plays, playlists and lyrics sync with your cukees.com account. The music itself stays on your devices, unless you host a listening session."),
            ("desktopcomputer","Brew everywhere","The same Brew on Windows (cukees.com/download/windows) and in any browser at cukees.com.")
        ]
        if !p.own {
            list = [("sparkles","Brew is cukees.com","One app on iPhone, Windows and the web. Sign in with your @username from now on.")] + list.suffix(1)
        }
        list += [
            ("person.2.wave.2.fill","Discord from your iPhone","Settings → Discord. Your song on your profile, no PC needed."),
            ("clock.fill","Nightstand","In the player: the clock button. A big calm clock with the line being sung."),
            ("opticaldisc.fill","Vinyl","Settings → Vinyl cover. The cover spins like a record.")
        ]
        return list
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                BrewArt.image("cup").resizable().scaledToFit().frame(width:58,height:58)
                    .rotationEffect(.degrees(shown ? -5 : 5)).animation(.easeInOut(duration:1.2).repeatForever(),value:shown)
                VStack(alignment:.leading,spacing:0) {
                    Text(update ? "New in Brew" : "Welcome to Brew").font(.custom("BagelFatOne-Regular",size:34)).foregroundStyle(Color.rose)
                    Link("cukees.com",destination:API.root).font(.brew(13,"ExtraBold")).tracking(2.2).foregroundStyle(Color.latte)
                }
                ForEach(Array(items.enumerated()),id:\.offset) { i,item in
                    HStack(alignment:.top,spacing:13) {
                        Image(systemName:item.0).font(.system(size:16,weight:.semibold)).foregroundStyle(Color.rose)
                            .frame(width:36,height:36).background(Color.rose.opacity(0.14),in:RoundedRectangle(cornerRadius:11))
                        VStack(alignment:.leading,spacing:3) {
                            Text(item.1).font(.brew(16,"Bold"))
                            Text(item.2).font(.brew(14)).foregroundStyle(Color.latte).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    .opacity(shown ? 1 : 0).offset(y:shown ? 0 : 12)
                    .animation(.spring(duration:0.5,bounce:0.25).delay(0.08 + Double(i) * 0.06),value:shown)
                }
                Button { dismiss() } label: {
                    Text("Let's brew").font(.brew(17,"ExtraBold")).frame(maxWidth:.infinity).padding()
                        .background(Color.rose,in:Capsule()).foregroundStyle(Color.roast)
                }.padding(.top,8)
            }.padding(24)
        }
        .background(Color.roast.ignoresSafeArea()).foregroundStyle(Color.cream)
        .presentationDetents([.large]).presentationCornerRadius(28)
        .onAppear { shown = true; UserDefaults.standard.set(Self.version,forKey:"brewNews") }
    }
    static var due:Bool { UserDefaults.standard.string(forKey:"brewNews") != version }
}

// ---------------- handoff ----------------
// Home shows "Playing on your PC" (or paused there in the last half hour) while this iPhone isn't playing.
// Tap → the same song at the same spot, with what your PC had coming up next.
@MainActor final class BrewHandoff:ObservableObject {
    static let shared = BrewHandoff()
    struct Remote:Decodable { let id:String; let pos:Double; let paused:Bool; let at:Double; let dev:String; let queue:[String]? }
    private struct Answer:Decodable { let now:Remote? }
    @Published private(set) var remote:Remote?
    private var dismissed = ""
    func check(_ p:Player) async {
        guard p.signedIn, !p.preview, !p.sample, !p.visitor, !p.own, !p.playing else { remote = nil; return }
        guard let raw = try? await API.call("/api/now/mine?c=" + BrewSocial.shared.client),
              let answer = try? JSONDecoder().decode(Answer.self,from:raw) else { return }
        if let r = answer.now, p.catalog.lookup[r.id] != nil, dismissed != r.id + "\(r.at)", !(p.current?.id == r.id && abs(p.seconds - r.pos) < 20) {
            remote = r
        } else { remote = nil }
    }
    func take(_ p:Player) {
        guard let r = remote else { return }
        var ids = (r.queue ?? []).filter { p.catalog.lookup[$0] != nil }
        if !ids.contains(r.id) { ids.insert(r.id,at:0) }
        let songs = ids.compactMap { p.catalog.lookup[$0] }
        let i = songs.firstIndex { $0.id == r.id } ?? 0
        p.begin(songs,at:i,from:r.dev == "ph" ? "From your other iPhone" : "From your PC",position:max(0,r.pos))
        remote = nil
        Haptics.success()
    }
    func dismiss() { if let r = remote { dismissed = r.id + "\(r.at)" }; remote = nil }
}

struct HandoffBanner:View {
    @EnvironmentObject var p:Player
    @ObservedObject private var handoff = BrewHandoff.shared
    @Environment(\.scenePhase) private var phase
    var body:some View {
        Group {
            if let r = handoff.remote, let t = p.catalog.lookup[r.id] {
                HStack(spacing:12) {
                    Cover(song:t,radius:8).frame(width:50,height:50)
                    VStack(alignment:.leading,spacing:2) {
                        Text((r.paused ? "PAUSED ON " : "PLAYING ON ") + (r.dev == "ph" ? "ANOTHER PHONE" : "YOUR PC")).font(.brew(10.5,"ExtraBold")).tracking(0.8).foregroundStyle(Color.pale)
                        Text(t.title).font(.brew(15,"Bold")).lineLimit(1)
                        Text(t.artist).font(.brew(12.5)).foregroundStyle(Color.faded).lineLimit(1)
                    }
                    Spacer(minLength:4)
                    Button { handoff.take(p) } label: {
                        Label("Continue",systemImage:"play.fill").font(.brew(13.5,"ExtraBold")).padding(.horizontal,13).padding(.vertical,9)
                            .background(Color.rose,in:Capsule()).foregroundStyle(Color.ink)
                    }
                    Button { withAnimation(.snappy) { handoff.dismiss() } } label: { Image(systemName:"xmark").font(.system(size:12,weight:.bold)).frame(width:30,height:30) }
                        .accessibilityLabel("Not now")
                }
                .padding(10).background(Color.mocha,in:RoundedRectangle(cornerRadius:18))
                .overlay(RoundedRectangle(cornerRadius:18).stroke(Color.rose.opacity(0.3)))
                .padding(.bottom,16)
                .transition(.move(edge:.top).combined(with:.opacity))
            }
        }
        .animation(.snappy(duration:0.3),value:handoff.remote?.id)
        .task(id:phase == .active && !p.playing) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await handoff.check(p)
                do { try await Task.sleep(for:.seconds(p.playing ? 60 : 15)) } catch { return }
            }
        }
    }
}
