import SwiftUI

// (6.9) Your cloud on the iPhone.
// Songs you sent up from Brew on your computer join the library here: they stream, and you can download them to
// play with no internet. Likes, plays, playlists and lyrics are shared with your computer by the song's fingerprint.
// This screen only shows what the account already has. Nothing is sold or advertised inside the app.
struct CloudPanel:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var mine = MyMusic.shared
    @ObservedObject private var dl = Downloads.shared
    @AppStorage("brewWifiOnly") private var wifiOnly = false
    private func size(_ n:Int64) -> String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
    var body:some View {
        let room = mine.room
        if mine.cloudCount > 0 || room?.running == true {
            let songs = p.songs.filter { BrewFiles.isCloud($0.id) }
            let here = songs.filter { dl.has($0.id) }
            let hereBytes = dl.cloudIDs.compactMap { id in dl.entries[id]?.bytes }.reduce(Int64(0),+)
            VStack(alignment:.leading,spacing:14) {
                Text("Your cloud").font(.brew(20,"ExtraBold"))
                VStack(alignment:.leading,spacing:12) {
                    HStack(alignment:.firstTextBaseline) {
                        Image(systemName:"cloud.fill").foregroundStyle(Color.rose)
                        Text("\(mine.cloudCount) \(mine.cloudCount == 1 ? "song" : "songs") in your cloud").font(.brew(16,"ExtraBold"))
                        Spacer()
                        if dl.active { ProgressView().tint(Color.rose) }
                    }
                    if let room, room.limit > 0 {
                        // how full the cloud is
                        GeometryReader { geo in
                            ZStack(alignment:.leading) {
                                Capsule().fill(Color.ink.opacity(0.25))
                                Capsule().fill(Color.rose).frame(width:max(room.used > 0 ? 6 : 0,geo.size.width * CGFloat(min(1,Double(room.used) / Double(room.limit)))))
                            }
                        }.frame(height:8)
                        Text("\(size(room.used)) of \(size(room.limit)) used · \(size(max(0,room.limit - room.used))) free")
                            .font(.brew(13)).foregroundStyle(Color.latte)
                        if room.ending && room.until > 0 {
                            let last = Date(timeIntervalSince1970:room.until / 1000).addingTimeInterval(30 * 86400)
                            Text("Your cloud songs stay until \(last.formatted(date:.abbreviated,time:.omitted)). Download the ones you want to keep on this iPhone.")
                                .font(.brew(13,"Bold")).foregroundStyle(Color.rose)
                        }
                    }
                    if !songs.isEmpty {
                        Text("\(here.count) of \(songs.count) on this iPhone" + (hereBytes > 0 ? " · " + size(hereBytes) : ""))
                            .font(.brew(14))
                        Button {
                            if dl.active { dl.cancelAll() } else { dl.download(songs); Haptics.tap() }
                        } label: {
                            Label(dl.active ? "Stop downloading" : here.count == songs.count ? "Everything is downloaded" : "Download all cloud songs",
                                  systemImage:dl.active ? "stop.circle" : "arrow.down.circle")
                                .font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,12)
                                .background(Color.rose,in:Capsule()).foregroundStyle(Color.roast)
                        }.disabled(!dl.active && here.count == songs.count)
                        Toggle("Download on Wi-Fi only",isOn:$wifiOnly)
                        if !here.isEmpty {
                            Button("Remove downloads from this iPhone",role:.destructive) {
                                p.ask = Ask(title:"Remove \(here.count) downloaded songs?",text:"They stay in your cloud and keep streaming.",button:"Remove downloads") { Downloads.shared.removeCloud() }
                            }
                        }
                    }
                    Text("Cloud songs stream without taking space here. Tap ⬇︎ on an album or playlist, or Download in a song's ⋯ menu, to play them with no internet. To add songs to your cloud, use Brew on your computer.")
                        .font(.brew(13)).foregroundStyle(Color.latte)
                }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            }
        }
    }
}

// (6.9) The first steps, on Home, until they're done or put away. Each row says what Brew can do and takes you there.
struct GetStarted:View {
    enum Step:String,CaseIterable { case music, like, playlist, lyrics, friends, look }
    @EnvironmentObject private var p:Player
    @AppStorage("brewStartHidden") private var hidden = false
    @AppStorage("brewStartSeen") private var seen = ""      // steps opened from here: "lyrics,friends,look"
    @State private var friends = false
    var open:(Step) -> Void = { _ in }
    private func done(_ step:Step) -> Bool {
        switch step {
        case .music: return !p.songs.isEmpty
        case .like: return !p.likes.isEmpty
        case .playlist: return !p.mixes.isEmpty
        default: return seen.split(separator:",").contains(Substring(step.rawValue))
        }
    }
    private func text(_ step:Step) -> (String,String,String) {
        switch step {
        case .music: return ("folder.badge.plus","Add your music","From Files, over Wi-Fi from your computer, or with a cable")
        case .like: return ("heart","Like a song","Likes follow you to Brew on your computer and the web")
        case .playlist: return ("music.note.list","Make a playlist","Library → Playlists → New playlist")
        case .lyrics: return ("quote.bubble","Follow the lyrics","Play a song and tap the lyrics button. Brew looks them up")
        case .friends: return ("person.2","Add a friend","See what friends play, compare charts and listen together")
        case .look: return ("paintpalette","Pick a look","Settings → Look: other colours and other things falling")
        }
    }
    var body:some View {
        let steps = Step.allCases
        let left = steps.filter { !done($0) }
        if !hidden && !left.isEmpty && !p.preview {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Text("Get started").font(.brew(18,"ExtraBold"))
                    Text("\(steps.count - left.count) of \(steps.count)").font(.brew(13,"Bold")).foregroundStyle(Color.rose)
                    Spacer()
                    Button { withAnimation { hidden = true } } label: {
                        Image(systemName:"xmark").font(.system(size:11,weight:.bold)).frame(width:26,height:26)
                            .background(Color.ink.opacity(0.13),in:Circle()).frame(width:44,height:36)
                    }.accessibilityLabel("Hide Get started")
                }
                ForEach(steps,id:\.self) { step in
                    let t = text(step), ok = done(step)
                    Button {
                        if !ok && [Step.lyrics,Step.friends,Step.look].contains(step) { seen = (seen.isEmpty ? "" : seen + ",") + step.rawValue }
                        if step == .friends { friends = true } else { open(step) }
                    } label: {
                        HStack(spacing:12) {
                            Image(systemName:ok ? "checkmark.circle.fill" : t.0).font(.system(size:18,weight:.semibold))
                                .foregroundStyle(ok ? Color.rose : Color.pale).frame(width:28)
                            VStack(alignment:.leading,spacing:2) {
                                Text(t.1).font(.brew(15,"ExtraBold")).strikethrough(ok).foregroundStyle(ok ? Color.faded : Color.cream)
                                if !ok { Text(t.2).font(.brew(12.5)).foregroundStyle(Color.latte).fixedSize(horizontal:false,vertical:true) }
                            }.multilineTextAlignment(.leading)
                            Spacer(minLength:0)
                            if !ok { Image(systemName:"chevron.right").font(.system(size:12,weight:.bold)).foregroundStyle(Color.faded) }
                        }.frame(minHeight:ok ? 30 : 44).contentShape(Rectangle())
                    }.buttonStyle(BrewPress())
                }
            }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:16)).padding(.bottom,14)
            .sheet(isPresented:$friends) { FriendsScreen().environmentObject(p) }
        }
    }
}

// Badges on a profile, all eighteen of the computer (1.2): the word with a small flat drawing in one colour. The special ones shine a little.
struct BadgeRow:View {
    let ids:[String]
    static let all:[String:(name:String,icon:String,hex:UInt32)] = [
        "staff":("Staff","cup.and.saucer",0xff8fbb), "plus":("PLUS member","sparkle",0xffc23d), "bestie":("Bear's bestie","pawprint",0xdba878),
        "helper":("Helper","lifepreserver",0x5fdcaa), "donator":("Donator","heart",0xff9d5c), "nitro":("Discord booster","diamond",0xc9a0ff),
        "goldbug":("Golden bug hunter","ladybug",0xffd65a), "bughunter":("Bug hunter","ladybug",0xa8e07a), "alpha":("Alpha tester","flask",0x5fe3f5),
        "ideas":("Idea maker","lightbulb",0xffe07a), "artist":("Artist","paintpalette",0xff8a96), "beats":("Beat maker","waveform",0xdc9bff),
        "lyrics":("Lyric smith","pencil.line",0x6fe0d2), "translator":("Translator","globe",0x8fb6ff), "champ":("Rhythm champ","arrowshape.up",0xff8fd0),
        "event":("Party winner","crown",0xffa8c8), "top10":("Top 10","trophy",0xf2f2f2), "og":("Early bird","sunrise",0xffbe8a)
    ]
    static let shine:Set<String> = ["staff","plus","bestie","goldbug","top10"]
    static func color(_ hex:UInt32) -> Color {
        Color(red:Double((hex >> 16) & 255) / 255,green:Double((hex >> 8) & 255) / 255,blue:Double(hex & 255) / 255)
    }
    // "#a9b8ff" → that colour; no colour picked → Brew's pink
    static func tint(_ text:String?) -> Color {
        guard let text, text.count == 7, text.hasPrefix("#"), let hex = UInt32(text.dropFirst(),radix:16) else { return Color.rose }
        return color(hex)
    }
    var body:some View {
        let known = ids.filter { BadgeRow.all[$0] != nil }
        if !known.isEmpty {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:7) {
                    ForEach(known,id:\.self) { id in
                        let badge = BadgeRow.all[id] ?? (name:id,icon:"star",hex:UInt32(0xf2f2f2))
                        let c = BadgeRow.color(badge.hex)
                        HStack(spacing:5) {
                            Image(systemName:badge.icon).font(.system(size:12,weight:.bold))
                            Text(L(badge.name)).font(.brew(12.5,"ExtraBold"))
                        }
                        .foregroundStyle(c).padding(.horizontal,10).padding(.vertical,5)
                        .background(c.opacity(0.16),in:Capsule()).overlay(Capsule().stroke(c.opacity(0.45),lineWidth:1))
                        .shadow(color:c.opacity(BadgeRow.shine.contains(id) ? 0.55 : 0),radius:6)
                    }
                }
            }
        }
    }
}

// The profile header: the top half stays Brew's brown, the bottom half is two slow waves in the profile colour.
struct WaveShape:Shape {
    var phase:CGFloat
    var animatableData:CGFloat { get { phase } set { phase = newValue } }
    func path(in r:CGRect) -> Path {
        var p = Path()
        let amp = r.height * 0.16, mid = r.height * 0.26
        p.move(to:CGPoint(x:0,y:mid + sin(phase) * amp))
        var x:CGFloat = 0
        while x <= r.width {
            let angle = (x / max(1,r.width)) * CGFloat.pi * 3 + phase
            p.addLine(to:CGPoint(x:x,y:mid + sin(angle) * amp))
            x += 4
        }
        p.addLine(to:CGPoint(x:r.width,y:r.height)); p.addLine(to:CGPoint(x:0,y:r.height)); p.closeSubpath()
        return p
    }
}
struct ProfileWaves:View {
    let tint:Color
    @State private var move = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View {
        GeometryReader { geo in
            ZStack(alignment:.bottom) {
                Color.mocha
                WaveShape(phase:move ? CGFloat.pi * 2 : 0).fill(tint.opacity(0.30)).frame(height:geo.size.height * 0.5)
                WaveShape(phase:move ? CGFloat.pi : CGFloat.pi * 3).fill(tint.opacity(0.42)).frame(height:geo.size.height * 0.38)
            }
        }
        .onAppear { if !reduce { withAnimation(.linear(duration:9).repeatForever(autoreverses:false)) { move = true } } }
    }
}
