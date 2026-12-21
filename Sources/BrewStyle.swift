import SwiftUI

// Keep the desktop's word colours stable as tracks move between screens.
struct Sprinkles {
    private var h:UInt32 = 1
    private var remaining = 0
    init(_ key:String) {
        h = 2166136261
        for u in key.unicodeScalars {
            let value:UInt32 = u.value > 65535 ? 0xD800 + ((u.value-65536) >> 10) : u.value
            h = (h ^ value) &* 16777619
        }
        if h == 0 { h = 1 }
        remaining = 1 + Int(random()*3)
    }
    private mutating func random() -> Double {
        h ^= h << 13
        h ^= h >> 17
        h ^= h << 5
        return Double(h)/4294967296
    }
    mutating func next(_ word:String) -> Color? {
        guard word.contains(where:{ $0.isNumber || $0.isLetter }) else { return nil }
        remaining -= 1
        guard remaining <= 0 else { return nil }
        remaining = 2 + Int(random()*2)
        return random() < 0.5 ? .pale : Color(brew:0xd7a98a)
    }
}
struct SongTitle:View {
    let song:Song
    var active = false
    @AppStorage("titleSprinkles") private var enabled = true
    private var title:Text {
        var seed = Sprinkles(song.id)
        var text = Text("")
        var depth = 0
        for (i,word) in song.title.components(separatedBy:" ").enumerated() {
            // Version parts like "(v1.2)" or "[Sonic Master]" are softer, like on the web.
            let opens = word.filter { $0 == "(" || $0 == "[" }.count, closes = word.filter { $0 == ")" || $0 == "]" }.count
            let tagged = depth > 0 || word.hasPrefix("(") || word.hasPrefix("[")
            depth = max(0,depth + opens - closes)
            let color:Color = tagged ? Color.latte : active ? .rose : enabled ? (seed.next(word) ?? .cream) : .cream
            text = text + Text(verbatim:(i == 0 ? "" : " ")+word).foregroundColor(color)
        }
        return text
    }
    var body:some View { title.accessibilityLabel(song.title) }
}

struct WrappedBanner:View {
    let year:Int
    let hide:()->Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var floating = false
    @EnvironmentObject private var p:Player
    var body:some View {
        HStack(spacing:0) {
            Button { p.recapOpen = true } label: {
                HStack(spacing:12) {
                    BrewArt.image("cup").resizable().scaledToFit().frame(width:46,height:46)
                        .shadow(color:.black.opacity(0.2),radius:4,y:6)
                        .offset(y:!reduce && floating ? -3 : 2)
                        .animation(reduce ? nil : .easeInOut(duration:1.2).repeatForever(),value:floating)
                    VStack(alignment:.leading,spacing:3) {
                        Text("IT'S HERE").tracking(1.2).font(.brew(12,"ExtraBold")).opacity(0.7)
                        Text(verbatim:"your \(year) in Brew").font(.custom("BagelFatOne-Regular",size:22)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("top songs, favorite artist and a picture to share").font(.brew(13.5)).opacity(0.8).fixedSize(horizontal:false,vertical:true)
                    }.multilineTextAlignment(.leading)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,16).contentShape(Rectangle())
            }
            Button(action:hide) {
                Image(systemName:"xmark").font(.system(size:11,weight:.bold)).frame(width:26,height:26)
                    .background(Color.ink.opacity(0.13),in:Circle()).frame(width:42,height:44)
            }.accessibilityLabel("Hide Wrapped")
        }.foregroundStyle(Color.ink).padding(.leading,16)
        .background {
            ZStack {
                LinearGradient(colors:[Color(brew:0xff8fc0),Color(brew:0xffb3d4),Color(brew:0xe8c39a)],startPoint:.topLeading,endPoint:.bottomTrailing)
                GeometryReader { g in
                    ForEach(0..<16,id:\.self) { n in
                        RoundedRectangle(cornerRadius:1.5).fill([Color.yellow,.white,.rose,.mint][n%4].opacity(0.44))
                            .frame(width:5,height:8).rotationEffect(.degrees(Double(n*41)))
                            .position(x:g.size.width * CGFloat(n*37%100)/100,y:g.size.height * CGFloat(n*59%100)/100)
                    }
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:22)).shadow(color:Color.rose.opacity(0.22),radius:15,y:10)
            .padding(.bottom,18).onAppear { floating = true }
    }
}

struct CoverFallback:View {
    let song:Song
    var body:some View {
        let index = song.id.utf8.reduce(0) { ($0*31 + Int($1))%6 }
        let tint = Color(brew:[0x934764,0xb76b4a,0x585276,0x4d7067,0x804b41,0x704154][index])
        GeometryReader { g in
            let width = min(g.size.width,g.size.height)
            ZStack {
                LinearGradient(colors:[tint,Color.roast],startPoint:.topLeading,endPoint:.bottomTrailing)
                Circle().fill(.black.opacity(0.24)).frame(width:width*0.84,height:width*0.84)
                ForEach(0..<5,id:\.self) { i in
                    Circle().stroke(.white.opacity(0.11),lineWidth:max(0.5,width/400)).frame(width:width*(0.48+CGFloat(i)*0.07))
                }
                Circle().fill(tint).frame(width:width*0.39,height:width*0.39)
                Glyph("music",width*0.21).foregroundStyle(Color.cream)
            }.frame(width:g.size.width,height:g.size.height)
        }
    }
}

struct Meter:View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    let playing:Bool
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/24,paused:reduce || !playing)) { context in
            let t = reduce || !playing ? 0 : context.date.timeIntervalSinceReferenceDate
            HStack(alignment:.bottom,spacing:2) {
                ForEach(0..<4,id:\.self) { n in
                    Capsule().fill(Color.rose).frame(width:2.5,height:CGFloat(9+6*sin(t*Double(n+6)+Double(n)*2)))
                }
            }.frame(width:18,height:17,alignment:.bottom)
        }.accessibilityHidden(true)
    }
}

struct ListeningSettings:View {
    @EnvironmentObject var p:Player
    @AppStorage("titleSprinkles") private var sprinkles = true
    @AppStorage("lyricSize") private var size = 30
    @AppStorage("lyricPink") private var pink = false
    @AppStorage("artBackdrop") private var backdrop = true
    @AppStorage("brewGroupVersions") private var versions = true
    @AppStorage("brewVinyl") private var vinyl = false
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                BrewArt.image("cup").resizable().scaledToFit().frame(width:55,height:55)
                VStack(alignment:.leading,spacing:4) {
                    Text(p.name).font(.brew(22,"ExtraBold"))
                    if p.sample { Text(p.visitor ? "Samples · Temporary session" : "Sample collection").font(.brew(13)).foregroundStyle(Color.rose) }
                    else if let user = p.username { Text("@" + user).font(.brew(13)).foregroundStyle(Color.rose) }
                    Text(CollectionCard.count(p.songs.count)+" · \(p.mixes.count) \(p.mixes.count == 1 ? "playlist" : "playlists")").font(.brew(14)).foregroundStyle(Color.latte)
                }
                Spacer()
                Button { Task { await p.refresh() } } label: {
                    Image(systemName:"arrow.clockwise").frame(width:44,height:44)
                }.accessibilityLabel("Refresh library").disabled(p.busy)
            }
            // (6.6) Sign out where you can see it, right under your name
            Button {
                let guest = p.visitor
                p.ask = Ask(title:guest ? "Leave the samples?" : "Sign out of Brew?",
                            text:guest ? nil : "Your music stays on this iPhone. Likes, playlists and lyrics are kept in your account.",
                            button:guest ? "Leave" : "Sign out") { [p] in Task { await p.logout() } }
            } label: {
                Label(p.visitor ? "Leave the samples" : "Sign out",systemImage:"rectangle.portrait.and.arrow.right")
                    .font(.brew(15,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,11)
                    .overlay(Capsule().stroke(Color.rose.opacity(0.55),lineWidth:1.5))
            }.foregroundStyle(Color.rose)
            // (1.0.1) the question is shown by the top of the app, never from inside this lazy list (see Ask.swift)
            Text("Appearance").font(.brew(20,"ExtraBold"))
            VStack(spacing:14) {
                Toggle("Pink and latte titles",isOn:$sprinkles)
                Toggle("Artwork background",isOn:$backdrop)
                Toggle("Vinyl cover",isOn:$vinyl)
                Toggle("Group versions",isOn:$versions)
                Text("Songs that only differ by (…) or […] in the title, like (v1) or [Sessions], show as one song. Tap \u{201C}versions\u{201D} to see them all.").font(.brew(13)).foregroundStyle(Color.latte)
                if let song = p.current ?? p.songs.first { Divider(); TrackLabel(song:song) }
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            Text("Sound").font(.brew(20,"ExtraBold"))
            SoundSettings()
            Text("Lyrics").font(.brew(20,"ExtraBold"))
            VStack(alignment:.leading,spacing:14) {
                Picker("Size",selection:$size) {
                    Text("Small").tag(24)
                    Text("Medium").tag(30)
                    Text("Large").tag(38)
                }.pickerStyle(.segmented)
                Toggle("Pink highlighting",isOn:$pink)
                LyricInk(Lyrics.Line(start:nil,text:"Watch the sky turn pink"),index:2)
                    .text(active:true,past:false,plain:false,time:0,pink:pink,reduced:true)
                    .font(.brew(CGFloat(size),"ExtraBold"))
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            if !p.visitor { DiscordSettings() }
            RecapShortcut()
            if p.own { CloudPanel(); MyMusicPanel() } else if !p.guest { DownloadSettings() }
            AccountSettings()
            BrewExtras()
            Link("Brew on the web · cukees.com ↗",destination:URL(string:"https://cukees.com/app")!).foregroundStyle(Color.pale)
            Link("Brew for Windows ↗",destination:URL(string:"https://cukees.com/download/windows")!).foregroundStyle(Color.pale)
            Color.clear.frame(height:1)
        }.tint(.rose)
    }
}
