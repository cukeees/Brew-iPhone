import SwiftUI

// Charts (0.9): your top songs, artists and albums, like Charts in desktop Brew.
// The plays come from cukees.com (every device counts), the maths is ChartsData in Listening.swift.
struct ChartsPage:View {
    @EnvironmentObject var p:Player
    @Binding var detail:CollectionCard?
    @AppStorage("brewChartRange") private var rangeRaw = ChartRange.month.rawValue
    @AppStorage("brewGroupVersions") private var grouping = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var pill
    @State private var log:ChartLog?
    @State private var errorText:String?
    @State private var grown = false
    private var range:ChartRange { ChartRange(rawValue:rangeRaw) ?? .month }
    // A new play anywhere in the library (this phone) reloads the charts.
    private var playCount:Int { p.plays.values.reduce(0,+) }

    private var data:ChartsData? {
        guard let log else { return nil }
        let catalog = p.catalog, pref = p.mainVersions
        let byVersion:(Song) -> String = { catalog.versionKeys[$0.id] ?? $0.versionKey }
        let pick:(String,[Song],[String:Int]) -> Song = { key,list,counts in
            if let chosen = list.first(where:{ $0.id == pref[key] }) { return chosen }
            let best = list.max { a,b in
                let x = counts[a.id,default:0], y = counts[b.id,default:0]
                if x != y { return x < y }
                return (a.addedAt ?? 0) > (b.addedAt ?? 0)
            }
            return best ?? list[0]
        }
        return ChartsData.make(log,range:p.own ? .all : range,lookup:catalog.lookup,versionKey:grouping ? byVersion : nil,main:pick)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            OfflineNote(text:"Charts come from cukees.com, so new plays show up once you're back online.").padding(.bottom,12) // (build 31)
            if !p.preview && !p.visitor { FriendsLink() } // (6.7) friends and their charts replace the community chart
            if p.own { SectionTitle(title:"All time") } else { ranges }
            if let data {
                if data.songs.isEmpty { empty; calendar } else { charts(data) }
            } else if let errorText {
                VStack(spacing:12) {
                    Text(errorText).multilineTextAlignment(.center).foregroundStyle(Color.latte)
                    Button { Task { await load() } } label: { Text("Try again").font(.brew(15,"ExtraBold")).foregroundStyle(Color.ink).padding(.horizontal,20).padding(.vertical,11).background(Color.rose,in:Capsule()) }
                }.frame(maxWidth:.infinity).padding(.top,40)
            } else {
                ProgressView().frame(maxWidth:.infinity).padding(60)
            }
        }
        .task(id:playCount) { await load() }
        .onChange(of:rangeRaw) { regrow() }
    }

    private func load() async {
        #if DEBUG
        if p.preview {
            let now = Date().timeIntervalSince1970*1000
            var rows = [[Any]]()
            for (i,s) in p.songs.enumerated() {
                var times = [Double]()
                for d in 0..<330 where (d*7 + i*5) % (4 + i) == 0 { times.append(now - Double(d)*86400000.0) }
                rows.append([s.id,times.count,times])
            }
            if let raw = try? JSONSerialization.data(withJSONObject:["id":0,"rows":rows] as [String:Any]) { log = try? JSONDecoder().decode(ChartLog.self,from:raw); regrow() }
            return
        }
        #endif
        guard let id = p.accountID else { errorText = "Sign in and refresh your library to see your charts."; return }
        do {
            let raw:Data
            if p.own {
                let rows:[[Any]] = p.plays.compactMap { pair -> [Any]? in
                    guard pair.value > 0 else { return nil }
                    return [pair.key,pair.value,[Double]()]
                }
                raw = try JSONSerialization.data(withJSONObject:["id":id,"rows":rows] as [String:Any])
            } else { raw = try await API.call("/api/charts/"+String(id)) }
            let fresh = try JSONDecoder().decode(ChartLog.self,from:raw)
            guard !Task.isCancelled, fresh.id == String(id) else { return }
            errorText = nil
            let first = log == nil
            log = fresh
            if first { regrow() }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            if log == nil { errorText = "Couldn't load your charts. "+error.localizedDescription }
        }
    }
    // The bars grow in from the left each time the range changes.
    private func regrow() {
        grown = false
        withAnimation(reduce ? nil : .spring(duration:0.7,bounce:0.2).delay(0.08)) { grown = true }
    }

    private var ranges:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:8) {
                ForEach(ChartRange.allCases) { r in
                    Button {
                        withAnimation(reduce ? nil : .snappy(duration:0.25)) { rangeRaw = r.rawValue }
                        Haptics.tap(0.4)
                    } label: {
                        Text(r.label).font(.brew(14)).padding(.horizontal,14).frame(height:34)
                            .foregroundStyle(range == r ? Color.ink : .latte)
                            .background {
                                if range == r { Capsule().fill(Color.rose).matchedGeometryEffect(id:"range",in:pill) }
                                else { Capsule().fill(Color.mocha) }
                            }
                    }
                }
            }
        }.padding(.bottom,16)
    }

    // (1.0.1) the year as squares; plays without a date (counted before Brew kept dates) aren't in it
    @ViewBuilder private var calendar:some View {
        let days = log.map(ListenCalendar.days) ?? [:]
        if !days.isEmpty { SectionTitle(title:"Your year of listening"); ListenCalendar(days:days) }
    }

    private var empty:some View {
        BearEmpty(title:p.own || range == .all ? "No plays yet" : "No plays in this period",text:"A play counts once you've listened for 30 seconds (or half the song, if it's shorter).")
    }

    @ViewBuilder private func charts(_ d:ChartsData) -> some View {
        stats(d)
        calendar
        SectionTitle(title:"Top 10 songs")
        let top = d.songs.map(\.song)
        let most = max(1,d.songs.first?.plays ?? 1)
        VStack(spacing:0) {
            ForEach(Array(d.songs.enumerated()),id:\.element.id) { i,row in
                Button { p.begin(top,at:i,from:"Your top songs") } label: { songRow(row,rank:i+1,share:Double(row.plays)/Double(most)) }
            }
        }
        if !d.artists.isEmpty {
            SectionTitle(title:"Top artists")
            groupShelf(d.artists,round:true)
        }
        if !d.albums.isEmpty {
            SectionTitle(title:"Top albums")
            groupShelf(d.albums,round:false)
        }
    }

    private func stats(_ d:ChartsData) -> some View {
        let hours = d.seconds/3600
        let listened = hours >= 1 ? (hours < 10 ? String(format:"%.1f h",hours) : "\(Int(hours.rounded())) h") : "\(Int((d.seconds/60).rounded())) min"
        let cells:[(String,String)] = [(d.plays.formatted(),"plays"),(listened,"listened"),(d.unique.formatted(),"different songs"),(d.artists.first?.name ?? "–","top artist")]
        return LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible())],spacing:10) {
            ForEach(cells.indices,id:\.self) { i in
                let (value,label) = cells[i]
                VStack(alignment:.leading,spacing:3) {
                    Text(value).font(.brew(22,"ExtraBold")).foregroundStyle(Color.cream).lineLimit(1).minimumScaleFactor(0.55)
                        .contentTransition(.numericText())
                    Text(L(label)).font(.brew(13)).foregroundStyle(Color.latte)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
                .background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            }
        }.animation(reduce ? nil : .snappy,value:d.plays)
    }

    private func songRow(_ row:ChartSong,rank:Int,share:Double) -> some View {
        let playing = p.current?.id == row.song.id
        return HStack(spacing:12) {
            Text("\(rank)").font(.custom("BagelFatOne-Regular",size:rank < 4 ? 26 : 21))
                .foregroundStyle(rank < 4 ? Color.rose : .latte).frame(width:30)
            Cover(song:row.song).frame(width:48,height:48)
            VStack(alignment:.leading,spacing:5) {
                Text(grouping ? Song.baseTitle(row.song.title) : row.song.title).font(.brew(15,"Bold"))
                    .foregroundStyle(playing ? Color.rose : .cream).lineLimit(1)
                HStack(spacing:6) {
                    if row.versions > 1 {
                        Text("\(row.versions) VERSIONS").font(.brew(10,"ExtraBold")).foregroundStyle(Color.pale)
                            .padding(.horizontal,6).padding(.vertical,2).background(Color.rose.opacity(0.14),in:Capsule())
                    }
                    Text(row.song.artist).font(.brew(13,"Regular")).foregroundStyle(Color.faded).lineLimit(1)
                }
                GeometryReader { g in
                    Capsule().fill(Color.mocha).overlay(alignment:.leading) {
                        Capsule().fill(LinearGradient(colors:[Color.rose,Color.pale],startPoint:.leading,endPoint:.trailing))
                            .frame(width:max(6,g.size.width * (grown ? share : 0)))
                    }
                }.frame(height:5)
            }
            Text(row.plays == 1 ? "1 play" : "\(row.plays) plays").font(.brew(12.5)).foregroundStyle(Color.latte)
                .frame(minWidth:58,alignment:.trailing)
        }.padding(.vertical,7).contentShape(Rectangle())
    }

    private func groupShelf(_ groups:[ChartGroup],round:Bool) -> some View {
        ScrollView(.horizontal,showsIndicators:false) {
            LazyHStack(alignment:.top,spacing:14) {
                ForEach(Array(groups.enumerated()),id:\.element.id) { i,g in
                    Button { open(g) } label: {
                        let plays = g.plays == 1 ? "1 play" : "\(g.plays) plays"
                        Tile(song:card(g)?.faceSong ?? g.face,name:"\(i+1). \(g.name)",
                             subtitle:g.detail.isEmpty ? plays : g.detail + " · " + plays,round:round).frame(width:128)
                    }
                }
            }.padding(.horizontal,16)
        }.padding(.horizontal,-16)
    }
    private func card(_ g:ChartGroup) -> CollectionCard? {
        g.id.hasPrefix("artist:") ? p.catalog.artists.first { $0.id == g.id } : p.catalog.albums.first { $0.id == g.id }
    }
    private func open(_ g:ChartGroup) {
        if let c = card(g) { detail = c }
        else if let song = g.face { p.begin([song],at:0,from:g.name) }   // a single: just play it
    }
}
