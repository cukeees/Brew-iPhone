import SwiftUI

struct BrewIntro:View {
    let name:String
    @State private var full = false
    @State private var hello = false
    @State private var gone = false
    var body:some View {
        if !gone {
            ZStack {
                Color.roast.ignoresSafeArea()
                VStack(spacing:12) {
                    Text("hi, "+name).font(.custom("BagelFatOne-Regular",size:34)).foregroundStyle(Color.pale)
                        .opacity(hello ? 1 : 0).offset(y:hello ? 0 : 22).blur(radius:hello ? 0 : 6)
                    Image(systemName:"cup.and.saucer.fill").resizable().scaledToFit().frame(width:86,height:70)
                        .foregroundStyle(Color.mocha)
                        .overlay(alignment:.bottom) {
                            Image(systemName:"cup.and.saucer.fill").resizable().scaledToFit().frame(width:86,height:70)
                                .foregroundStyle(LinearGradient(colors:[Color.pale,Color.rose],startPoint:.top,endPoint:.bottom))
                                .mask(alignment:.bottom) { Rectangle().frame(height:full ? 70 : 0) }
                        }
                    Capsule().fill(Color.rose.opacity(0.18)).frame(width:full ? 100 : 30,height:5)
                }
            }.transition(.scale(scale:1.14).combined(with:.opacity))
            .task {
                withAnimation(.easeInOut(duration:0.63)) { full = true }
                try? await Task.sleep(for:.milliseconds(320))
                withAnimation(.easeOut(duration:0.5)) { hello = true }
                try? await Task.sleep(for:.milliseconds(830))
                withAnimation(.easeInOut(duration:0.32)) { gone = true }
            }.onTapGesture { gone = true }
        }
    }
}

struct SongFlash:View {
    let song:Song
    @State private var progress:CGFloat = 0
    @State private var title = ""
    @State private var done = false
    var body:some View {
        if !done {
            GeometryReader { box in
                let side = min(204,box.size.width*0.52)
                let x = box.size.width/2
                let y = box.size.height*0.44
                ZStack {
                    Color.roast.opacity(0.74).ignoresSafeArea().opacity(Double(1-progress))
                    Cover(song:song,radius:12).frame(width:side,height:side)
                        .shadow(color:.rose.opacity(0.32),radius:24)
                        .scaleEffect(1-progress*(1-48/side))
                        .position(x:x+(40-x)*progress,y:y+(box.size.height-98-y)*progress)
                    VStack(spacing:6) {
                        Text(verbatim:title).font(.brew(23,"ExtraBold")).lineLimit(2).multilineTextAlignment(.center)
                        Text(song.artist).font(.brew(15)).foregroundStyle(Color.pale).lineLimit(1)
                    }.frame(width:box.size.width*0.84,height:86,alignment:.top)
                    .opacity(Double(1-progress)).position(x:x,y:y+side/2+60)
                }
            }.transition(.opacity)
            .task {
                let text = String(song.title.prefix(48))
                let delay = min(22,320/max(1,text.count))
                for c in text {
                    guard !Task.isCancelled else { return }
                    title.append(c)
                    try? await Task.sleep(for:.milliseconds(delay))
                }
                try? await Task.sleep(for:.milliseconds(160))
                withAnimation(.easeInOut(duration:0.31)) { progress = 1 }
                try? await Task.sleep(for:.milliseconds(320))
                done = true
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct Sleeve:View {
    let card:CollectionCard
    let spinning:Bool
    @AppStorage("brewIntros") var intros = true
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var shown = false
    var record:Bool { card.id.hasPrefix("album:") }
    var body:some View {
        ZStack(alignment:.leading) {
            if record {
                TimelineView(.animation(minimumInterval:1.0/24,paused:reduce || !spinning || !intros || ProcessInfo.processInfo.isLowPowerModeEnabled)) { tick in
                    ZStack {
                        Circle().fill(AngularGradient(colors:[.black,Color(white:0.22),.black,.black,Color(white:0.15),.black],center:.center))
                        ForEach(0..<7,id:\.self) { i in Circle().stroke(Color.white.opacity(0.09),lineWidth:0.5).padding(CGFloat(i*4+3)) }
                        Circle().fill(Color.rose).frame(width:34)
                        Circle().fill(Color.roast).frame(width:6)
                    }.frame(width:106,height:106)
                    .rotationEffect(.degrees(tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:6)*60))
                }.offset(x:shown ? 43 : 3)
            }
            Cover(song:card.faceSong,radius:card.round ? 80 : 9,liked:card.id == "liked").frame(width:114,height:114)
                .shadow(color:.black.opacity(0.4),radius:9,y:6)
                .blur(radius:card.round && !shown ? 12 : 0)
                .scaleEffect(shown ? 1 : 0.87)
        }.frame(width:record ? 149 : 114,height:114,alignment:.leading)
        .onAppear { withAnimation(reduce || !intros ? nil : .snappy(duration:0.4)) { shown = true } }
    }
}

struct Rise:ViewModifier {
    let index:Int
    @State private var ready = false
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("brewIntros") var intros = true
    func body(content:Content) -> some View {
        content.opacity(ready || reduce || !intros ? 1 : 0.65).offset(y:ready || reduce || !intros ? 0 : 7)
            .onAppear {
                let animate = !reduce && intros && index < 10
                withAnimation(animate ? .easeOut(duration:0.21).delay(Double(index)*0.012) : nil) { ready = true }
            }
    }
}

struct BrewExtras:View {
    @EnvironmentObject private var p:Player
    @AppStorage("interfaceSounds") var sounds = true
    @AppStorage("fallingSky") var sky = true
    @AppStorage("seasonDecor") var seasons = true
    @AppStorage("musicBear") var bear = true
    @AppStorage("brewIntros") var intros = true
    @AppStorage("brewVideo") var video = true
    @AppStorage("lockLyrics") var lockLyrics = true
    @AppStorage("songAura") var aura = true
    @AppStorage("brewHaptics") var haptics = true
    @AppStorage("brewBeat") var beat = true
    @AppStorage("brewTilt") var tilt = true
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Look").font(.brew(20,"ExtraBold"))
            VStack(alignment:.leading,spacing:10) {
                LookPicker()
                Text("App icon").font(.brew(15,"Bold")).padding(.top,6)
                IconPicker()
                Text("Colours for the whole app and what falls behind it. Same looks as Brew on your computer. Your pick is used when you close Settings.").font(.brew(13)).foregroundStyle(Color.latte)
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            Text("Lock Screen").font(.brew(20,"ExtraBold"))
            VStack(alignment:.leading,spacing:12) {
                Toggle("Lyrics on the Lock Screen",isOn:$lockLyrics)
                Text("The line being sung shows big on the Lock Screen player, in Control Center, in the car and on your Apple Watch, with the song and artist underneath. Works with songs that have timed lyrics.").font(.brew(13)).foregroundStyle(Color.latte)
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            .onChange(of:lockLyrics) { p.liveUpdate() }
            Text("Sounds & motion").font(.brew(20,"ExtraBold"))
            VStack(alignment:.leading,spacing:12) {
                Picker("Crossfade",selection:$p.crossfade) {
                    Text("Off").tag(0)
                    ForEach([1,2,3,4,6],id:\.self) { n in Text("\(n) seconds").tag(n) }
                }.pickerStyle(.menu)
                Text("Off: each song starts the moment the last one ends, with no gap. On: the next song fades in over the end of this one (uses more data).").font(.brew(13)).foregroundStyle(Color.latte)
                Toggle("Haptics",isOn:$haptics)
                Toggle("Feel the beat",isOn:$beat)
                Toggle("Tilt the cover",isOn:$tilt)
                Text("Haptics are the little taps you feel from the phone. Feel the beat knocks along with the kick drum while the player is open (songs with a bass map from Brew on your PC). Tilt the cover makes the player cover lean gently when you tilt the phone.").font(.brew(13)).foregroundStyle(Color.latte)
                Toggle("Interface sounds",isOn:$sounds)
                Text("Soft taps and chimes while music is paused.").font(.brew(13)).foregroundStyle(Color.latte)
                Toggle("Opening animations",isOn:$intros)
                Toggle("Falling things",isOn:$sky)
                Toggle("Song aura",isOn:$aura)
                Text("The sky takes each cover's colour, and what falls matches it: hearts, stars, petals, snow, bubbles or notes.").font(.brew(13)).foregroundStyle(Color.latte)
                Toggle("Seasonal decorations",isOn:$seasons)
                Toggle("Music bear",isOn:$bear)
                Group {
                Toggle("Play linked music videos",isOn:$video)
                Text("Videos use extra data. Switch back to the cover from the player.").font(.brew(13)).foregroundStyle(Color.latte)
                }
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
        }
    }
}

struct ArtistReveal:View {
    let name:String
    @AppStorage("brewIntros") private var intros = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var count = 0
    var body:some View {
        let prefix = String(name.prefix(count))
        let suffix = String(name.dropFirst(count))
        return (Text(verbatim:prefix) + Text(verbatim:suffix).foregroundColor(.clear))
            .accessibilityLabel(name)
            .task(id:name) {
                if reduce || !intros { count = name.count; return }
                count = 0
                for _ in name.prefix(36) {
                    if Task.isCancelled { return }
                    count += 1
                    try? await Task.sleep(for:.milliseconds(15))
                }
                count = name.count
            }
    }
}
