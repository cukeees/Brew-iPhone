import SwiftUI
import UIKit

struct BrewPress:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle().inset(by:-6)) // (build 39) the whole button takes the tap, and a little around it: no more "only the letters react"
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.965 : 1)
            .animation(reduce ? nil : .snappy(duration:0.16),value:configuration.isPressed)
    }
}

/// (build 39) A filled pill whose whole shape is the button. Before, the padding and the colour sat around the button,
/// so only the word in the middle reacted (Join, Send, Accept, Leave).
struct BrewPill:ButtonStyle {
    var h:CGFloat = 16, v:CGFloat = 9, fill:Color = .rose
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .padding(.horizontal,h).padding(.vertical,v)
            .background(fill,in:Capsule()).contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.965 : 1)
            .animation(reduce ? nil : .snappy(duration:0.16),value:configuration.isPressed)
    }
}

struct Rediscover:View {
    @EnvironmentObject private var p:Player
    @State private var mix = [Song]()
    @State private var turn = 0
    private func draw() {
        let cutoff = Date().addingTimeInterval(-14*86400).timeIntervalSince1970*1000
        let pool = p.songs.filter { p.likes.contains($0.id) && p.recent[$0.id,default:0] < cutoff }
        mix = Array(pool.shuffled().prefix(20))
    }
    var body:some View {
        Group {
            if let first = mix.first {
                SectionTitle(title:"Back on rotation")
                HStack(spacing:12) {
                    Button { p.begin(mix,at:0,from:"Back on rotation") } label: {
                        HStack(spacing:12) {
                            Cover(song:first,radius:8).frame(width:54,height:54)
                                .overlay { Image(systemName:"play.fill").foregroundStyle(.white).shadow(radius:3) }
                            VStack(alignment:.leading,spacing:3) {
                                Text(first.title).font(.brew(15,"Bold")).lineLimit(1)
                                Text("Likes you haven’t played in 2 weeks").font(.brew(12,"Regular")).foregroundStyle(Color.latte)
                            }.multilineTextAlignment(.leading)
                            Spacer(minLength:0)
                        }.contentShape(Rectangle())
                    }
                    if mix.count > 1 {
                        Button {
                            withAnimation(.snappy(duration:0.22)) {
                                let song = mix.removeFirst()
                                mix.append(song)
                                turn += 1
                            }
                            p.sound("tick")
                        } label: {
                            Image(systemName:"arrow.triangle.2.circlepath").foregroundStyle(Color.pale)
                                .rotationEffect(.degrees(Double(turn)*180)).frame(width:40,height:44)
                        }.accessibilityLabel("Another pick")
                    }
                }.padding(10).background(Color.mocha,in:RoundedRectangle(cornerRadius:14))
            }
        }
        .onAppear { draw() }
        .onChange(of:p.likes) { draw() }
        .onChange(of:p.recent) { draw() }
        .onChange(of:p.songs.count) { draw() }
    }
}

private let recapPanel = Color(brew:0x211712)
private let recapPlum = Color(brew:0x6b3a52)
private let recapCaramel = Color(brew:0x5a3a26)

// The warm plum + caramel glow the web Wrapped uses behind its big numbers.
private struct RecapGlow:View {
    var base = recapPanel
    var reach:CGFloat = 340
    var body:some View {
        ZStack {
            base
            RadialGradient(colors:[recapPlum,.clear],center:.topLeading,startRadius:0,endRadius:reach)
            RadialGradient(colors:[recapCaramel,.clear],center:.bottomTrailing,startRadius:0,endRadius:reach)
        }
    }
}

// The picture you share: one clean dark card (no covers, so it renders instantly and sharp).
private struct RecapPoster:View {
    let data:RecapData
    let name:String
    var body:some View {
        VStack(alignment:.leading,spacing:20) {
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:-4) {
                    Text("brew").font(.custom("BagelFatOne-Regular",size:30)).foregroundStyle(Color.rose)
                    Link("cukees.com",destination:API.root).font(.brew(10,"ExtraBold")).tracking(1.8).foregroundStyle(Color.latte)
                }
                Spacer()
                BrewArt.image("cup").resizable().scaledToFit().frame(width:36,height:36)
            }
            VStack(alignment:.leading,spacing:6) {
                Text(verbatim:name + " · " + data.title).font(.brew(15,"ExtraBold")).foregroundStyle(Color.pale)
                Text(verbatim:RecapData.timeText(data.seconds)).font(.custom("BagelFatOne-Regular",size:56))
                    .foregroundStyle(Color.cream).lineLimit(1).minimumScaleFactor(0.5)
                Text(verbatim:"\(data.total.formatted()) plays · \(data.days) \(data.days == 1 ? "day" : "days")")
                    .font(.brew(16,"Bold")).foregroundStyle(Color.latte)
            }
            VStack(alignment:.leading,spacing:11) {
                Text("TOP SONGS").font(.brew(12,"ExtraBold")).tracking(2).foregroundStyle(Color.pale)
                ForEach(Array(data.songs.prefix(5).enumerated()),id:\.offset) { pair in
                    HStack(spacing:12) {
                        Text(String(pair.offset+1)).font(.custom("BagelFatOne-Regular",size:24))
                            .foregroundStyle(Color.rose).frame(width:26)
                        VStack(alignment:.leading,spacing:1) {
                            Text(verbatim:pair.element.title).font(.brew(17,"ExtraBold")).foregroundStyle(Color.cream).lineLimit(1)
                            Text(verbatim:pair.element.artist).font(.brew(13,"Regular")).foregroundStyle(Color.latte).lineLimit(1)
                        }
                        Spacer(minLength:6)
                        Text(verbatim:"\(data.counts[pair.element.id,default:0])×").font(.brew(14,"ExtraBold")).foregroundStyle(Color.latte)
                    }
                }
            }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:20))
            HStack(alignment:.top,spacing:12) {
                stat("TOP ARTIST",data.artist)
                stat("MOSTLY A",data.mood.isEmpty ? "music lover" : data.mood + " listener")
            }
            Link("cukees.com",destination:API.root).font(.brew(13,"Bold")).foregroundStyle(Color.faded).frame(maxWidth:.infinity)
        }
        .padding(24)
        .background { RecapGlow(base:Color.roast,reach:430) }
    }
    private func stat(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.brew(11,"ExtraBold")).tracking(1.6).foregroundStyle(Color.ink.opacity(0.65))
            Text(verbatim:value).font(.brew(17,"ExtraBold")).foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
        .background(Color.pale,in:RoundedRectangle(cornerRadius:16))
    }
}

// One rounded panel with a small grey heading, like the cards on the web Wrapped.
private struct RecapCard<Content:View>:View {
    let title:String
    var fill:Color = recapPanel
    var tint:Color = Color.faded
    @ViewBuilder let content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.brew(14,"ExtraBold")).foregroundStyle(tint)
            content
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(18)
        .background(fill,in:RoundedRectangle(cornerRadius:22))
    }
}

private struct RecapRow:View {
    let rank:Int
    let song:Song?
    let title:String
    let subtitle:String
    let trailing:String
    var round = false
    var body:some View {
        HStack(spacing:12) {
            Text(String(rank)).font(.custom("BagelFatOne-Regular",size:22)).foregroundStyle(Color.rose).frame(width:26)
            Cover(song:song,radius:round ? 24 : 8).frame(width:48,height:48)
            VStack(alignment:.leading,spacing:2) {
                Text(verbatim:title).font(.brew(15,"Bold")).foregroundStyle(Color.cream).lineLimit(1)
                Text(verbatim:subtitle).font(.brew(13,"Regular")).foregroundStyle(Color.faded).lineLimit(1)
            }
            Spacer(minLength:4)
            Text(verbatim:trailing).font(.brew(14,"ExtraBold")).foregroundStyle(Color.latte)
        }
    }
}

// Plays per month (a year) or per day (a month); the biggest one is pink.
private struct RecapBars:View {
    let values:[Int]
    let monthly:Bool
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private static let months = ["J","F","M","A","M","J","J","A","S","O","N","D"]
    var body:some View {
        let top = max(1,values.max() ?? 1)
        let peak = values.firstIndex(of:values.max() ?? 0) ?? -1
        let gap:CGFloat = monthly ? 5 : 2
        VStack(spacing:6) {
            HStack(alignment:.bottom,spacing:gap) {
                ForEach(values.indices,id:\.self) { i in
                    RoundedRectangle(cornerRadius:monthly ? 4 : 2)
                        .fill(i == peak ? Color.rose : Color.latte.opacity(0.5))
                        .frame(height:grown || reduce ? max(3,96 * CGFloat(values[i]) / CGFloat(top)) : 3)
                        .frame(maxWidth:.infinity)
                }
            }.frame(height:96,alignment:.bottom)
            HStack(spacing:gap) {
                ForEach(values.indices,id:\.self) { i in
                    Color.clear.frame(maxWidth:.infinity).frame(height:14).overlay {
                        Text(verbatim:label(i)).font(.brew(11,"Bold")).foregroundStyle(Color.faded).fixedSize()
                    }
                }
            }
        }
        .onAppear { withAnimation(reduce ? nil : .spring(response:0.7,dampingFraction:0.72).delay(0.15)) { grown = true } }
    }
    private func label(_ i:Int) -> String {
        if monthly { return i < RecapBars.months.count ? RecapBars.months[i] : "" }
        return i % 7 == 0 ? String(i+1) : ""
    }
}

struct RecapShortcut:View {
    @EnvironmentObject private var p:Player
    static var year:Int {
        let cal = Calendar(identifier:.gregorian)
        let today = Date()
        return cal.component(.year,from:today) - (cal.component(.month,from:today) == 12 ? 0 : 1)
    }
    var body:some View {
        Button { p.recapOpen = true } label: {
            Label("Your month & year in Brew",systemImage:"sparkles").foregroundStyle(Color.pale).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        }
    }
}

// (build 43) the two doors on Home; (build 44) built like the quick tiles: 56 pt high, a square at the left
struct HomeShortcut:View {
    let icon:String, title:String, detail:String
    var body:some View {
        HStack(spacing:10) {
            Image(systemName:icon).font(.system(size:20,weight:.bold)).foregroundStyle(Color.rose)
                .frame(width:56,height:56).background(LinearGradient(colors:[Color.rose.opacity(0.30),Color.rose.opacity(0.08)],startPoint:.topLeading,endPoint:.bottomTrailing))
            VStack(alignment:.leading,spacing:1) {
                Text(L(title)).font(.brew(13.5,"Bold")).foregroundStyle(Color.cream).lineLimit(1)
                Text(L(detail)).font(.brew(11)).foregroundStyle(Color.latte).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(.trailing,6)
            Spacer(minLength:0)
        }
        .frame(maxWidth:.infinity)
        .background(Color.mocha)
        .clipShape(RoundedRectangle(cornerRadius:8))
    }
}

struct BrewRecap:View {
    let year:Int
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var result:RecapData?
    @State private var errorText:String?
    @State private var retry = 0
    @State private var poster:Image?
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:14) {
                    periods
                    if let data = result {
                        if data.total == 0 {
                            BearEmpty(title:"No plays in this period",text:"A play counts once you've listened for 30 seconds (or half the song, if it's shorter).").padding(.top,20)
                        } else {
                            story(data).transition(.opacity.combined(with:.offset(y:reduce ? 0 : 12)))
                        }
                    } else if let errorText {
                        VStack(spacing:12) {
                            Text(errorText).multilineTextAlignment(.center).foregroundStyle(Color.latte)
                            Button { retry += 1 } label: { Text("Try again").font(.brew(15,"ExtraBold")).foregroundStyle(Color.ink).padding(.horizontal,20).padding(.vertical,11).background(Color.rose,in:Capsule()) }
                        }.padding(.top,40)
                    } else {
                        ProgressView().padding(60)
                    }
                }.padding(16)
            }.background(Color.roast).navigationTitle("Wrapped").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(.dark).tint(.rose)
        .task(id:page+retry*3) { await fetch() }
    }
    private var unit:String { page == 0 ? "year" : "month" }
    private func periodName(_ i:Int) -> String { i == 0 ? String(year) : i == 1 ? "This month" : "Last month" }
    // year / this month / last month, with a pink pill that slides between them
    private var periods:some View {
        HStack(spacing:4) {
            ForEach(0..<3,id:\.self) { i in
                Button {
                    guard page != i else { return }
                    p.sound("tick")
                    withAnimation(reduce ? nil : .snappy(duration:0.3)) { page = i }
                } label: {
                    Text(verbatim:periodName(i)).font(.brew(14,"ExtraBold"))
                        .foregroundStyle(page == i ? Color.ink : Color.latte)
                        .frame(maxWidth:.infinity).frame(height:38)
                        .background {
                            if page == i { Capsule().fill(Color.rose).matchedGeometryEffect(id:"period",in:pill) }
                        }
                        .contentShape(Capsule())
                }.buttonStyle(BrewPress())
            }
        }.padding(4).background(Color.mocha,in:Capsule())
    }
    @ViewBuilder private func story(_ data:RecapData) -> some View {
        VStack(spacing:12) {
            hero(data).modifier(Rise(index:0))
            if let top = data.songs.first {
                RecapCard(title:"Song of the "+unit) {
                    HStack(spacing:16) {
                        Cover(song:top,large:true,radius:14).frame(width:112,height:112)
                            .shadow(color:.black.opacity(0.45),radius:16,y:10)
                        VStack(alignment:.leading,spacing:5) {
                            Text(verbatim:top.title).font(.brew(20,"ExtraBold")).foregroundStyle(Color.cream).lineLimit(2)
                            Text(verbatim:top.artist).font(.brew(15)).foregroundStyle(Color.latte).lineLimit(1)
                            Text(verbatim:plays(data.counts[top.id,default:0])).font(.brew(14,"Bold")).foregroundStyle(Color.pale)
                        }
                        Spacer(minLength:0)
                    }
                }.modifier(Rise(index:1))
            }
            RecapCard(title:"Top songs") {
                VStack(spacing:12) {
                    ForEach(Array(data.songs.prefix(5).enumerated()),id:\.offset) { pair in
                        RecapRow(rank:pair.offset+1,song:pair.element,title:pair.element.title,
                                 subtitle:pair.element.artist,trailing:"\(data.counts[pair.element.id,default:0])×")
                    }
                }
            }.modifier(Rise(index:2))
            if !data.artists.isEmpty {
                RecapCard(title:"Top artists") {
                    VStack(spacing:12) {
                        ForEach(Array(data.artists.prefix(5).enumerated()),id:\.offset) { pair in
                            RecapRow(rank:pair.offset+1,song:pair.element.song,title:pair.element.name,
                                     subtitle:plays(pair.element.plays),trailing:"",round:true)
                        }
                    }
                }.modifier(Rise(index:3))
            }
            HStack(alignment:.top,spacing:12) {
                RecapCard(title:"Mostly a",fill:Color.rose,tint:Color.ink.opacity(0.65)) {
                    VStack(alignment:.leading,spacing:4) {
                        Text(verbatim:data.mood.isEmpty ? "music" : data.mood).font(.custom("BagelFatOne-Regular",size:30))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(verbatim:"listener · \(data.moodShare)% of your plays").font(.brew(13,"Bold")).opacity(0.75)
                            .fixedSize(horizontal:false,vertical:true)
                    }.foregroundStyle(Color.ink)
                }
                RecapCard(title:"Busiest hour") {
                    VStack(alignment:.leading,spacing:4) {
                        Text(verbatim:data.peak).font(.custom("BagelFatOne-Regular",size:30)).foregroundStyle(Color.cream)
                        Text(verbatim:"\(data.days) \(data.days == 1 ? "day" : "days") with music").font(.brew(13,"Bold")).foregroundStyle(Color.latte)
                    }
                }
            }.modifier(Rise(index:4))
            if data.buckets.contains(where: { $0 > 0 }) {
                RecapCard(title:page == 0 ? "Month by month" : "Day by day") {
                    VStack(alignment:.leading,spacing:10) {
                        RecapBars(values:data.buckets,monthly:page == 0)
                        Text(verbatim:busiest(data)).font(.brew(13,"Bold")).foregroundStyle(Color.latte)
                    }
                }.modifier(Rise(index:5))
            }
            actions(data).padding(.top,4)
            Text("Minutes are estimated from logged plays and song lengths.").font(.brew(12)).foregroundStyle(Color.faded)
                .frame(maxWidth:.infinity)
        }
    }
    private func hero(_ data:RecapData) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(verbatim:p.name + " · " + data.title).font(.brew(14,"ExtraBold")).foregroundStyle(Color.pale)
            Text(verbatim:RecapData.timeText(data.seconds)).font(.custom("BagelFatOne-Regular",size:50))
                .foregroundStyle(Color.cream).lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim:"of music in \(data.title) — \(data.total.formatted()) plays across \(data.days) \(data.days == 1 ? "day" : "days").")
                .font(.brew(16)).foregroundStyle(Color.latte).fixedSize(horizontal:false,vertical:true)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(.horizontal,22).padding(.vertical,28)
        .background { RecapGlow() }
        .clipShape(RoundedRectangle(cornerRadius:26))
    }
    private func actions(_ data:RecapData) -> some View {
        HStack(spacing:10) {
            Button {
                p.begin(Array(data.songs.prefix(25)),at:0,from:data.title+" in Brew")
                dismiss()
            } label: {
                Label("Play top songs",systemImage:"play.fill").font(.brew(15,"ExtraBold"))
                    .frame(maxWidth:.infinity).frame(height:48)
                    .foregroundStyle(Color.ink).background(Color.rose,in:Capsule())
            }
            if let poster {
                ShareLink(item:poster,preview:SharePreview(data.title+" in Brew",image:poster)) {
                    Label("Share",systemImage:"square.and.arrow.up").font(.brew(15,"ExtraBold"))
                        .frame(maxWidth:.infinity).frame(height:48)
                        .foregroundStyle(Color.cream).background(Color.mocha,in:Capsule())
                }
            }
        }
    }
    private func plays(_ n:Int) -> String { n == 1 ? "1 play" : "\(n.formatted()) plays" }
    private func busiest(_ data:RecapData) -> String {
        guard let most = data.buckets.max(), most > 0, let i = data.buckets.firstIndex(of:most) else { return "" }
        if page == 0 {
            let names = Calendar(identifier:.gregorian).monthSymbols
            return "Biggest month: " + (names.indices.contains(i) ? names[i] : "")
        }
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return "Biggest day: the " + (f.string(from:NSNumber(value:i+1)) ?? String(i+1))
    }
    @MainActor private func fetch() async {
        errorText = nil; result = nil; poster = nil
        guard let id = p.accountID else { errorText = "Sign in and refresh your library to see your plays."; return }
        let cal = Calendar(identifier:.gregorian)
        let date = cal.date(byAdding:.month,value:page == 2 ? -1 : 0,to:Date()) ?? Date()
        do {
            let data = try await RecapData.read(id,year:page == 0 ? year : cal.component(.year,from:date),
                                                month:page == 0 ? nil : cal.component(.month,from:date),lookup:p.catalog.lookup)
            guard !Task.isCancelled, id == p.accountID else { return }
            withAnimation(reduce ? nil : .easeOut(duration:0.25)) { result = data }
            if data.total > 0 {
                let renderer = ImageRenderer(content:RecapPoster(data:data,name:p.name).frame(width:390))
                renderer.scale = 3
                if let image = renderer.uiImage { poster = Image(uiImage:image) }
            }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            errorText = "Couldn't load your listening history. "+error.localizedDescription
        }
    }
}

struct BearPick:View {
    @EnvironmentObject private var p:Player
    @AppStorage("musicBear") private var enabled = true
    @State private var pick:Song?
    var body:some View {
        if enabled {
            Button {
                guard let song = p.songs.randomElement() else { return }
                p.sound("sparkle")
                pick = song
            } label: {
                Image("WelcomeBear").resizable().scaledToFit().frame(width:40,height:40).clipShape(RoundedRectangle(cornerRadius:11)).contentShape(Rectangle())
            }.accessibilityLabel("Let the bear pick a song")
            .sheet(item:$pick) { song in
                VStack(spacing:16) {
                    Text("Bear’s pick").font(.custom("BagelFatOne-Regular",size:26)).foregroundStyle(Color.pale)
                    Cover(song:song,radius:14).frame(width:134,height:134)
                        .shadow(color:Color.rose.opacity(0.24),radius:21)
                    VStack(spacing:4) {
                        SongTitle(song:song).font(.brew(21,"ExtraBold")).lineLimit(2)
                        Text(song.artist).font(.brew(15)).foregroundStyle(Color.latte).lineLimit(1)
                    }.multilineTextAlignment(.center)
                    HStack(spacing:22) {
                        Button {
                            pick = nil
                            p.begin([song],at:0,from:"Bear’s pick")
                        } label: { Text("Play now").foregroundStyle(Color.ink).padding(13).background(Color.rose,in:Capsule()) }
                        Button("Play next") { pick = nil; p.playNext(song) }.foregroundStyle(Color.pale)
                    }
                    if p.songs.count > 1 {
                        Button {
                            p.sound("tick")
                            pick = p.songs.filter { $0.id != song.id }.randomElement()
                        } label: { Label("Pick again",systemImage:"dice").foregroundStyle(Color.latte) }
                    }
                }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Color.roast).presentationDetents([.height(425),.large])
                .presentationDragIndicator(.visible)
            }
        }
    }
}
