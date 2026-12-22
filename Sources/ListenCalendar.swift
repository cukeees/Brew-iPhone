import SwiftUI

/// (1.0.1) A year of listening, one square per day: the more you played, the pinker. Tap a day to see and play its songs.
struct ListenDay:Identifiable,Equatable {
    let id:Date
    let songs:[(song:Song,plays:Int)]
    var plays:Int { songs.reduce(0) { $0 + $1.plays } }
    static func == (a:ListenDay,b:ListenDay) -> Bool { a.id == b.id && a.plays == b.plays }
}

struct ListenCalendar:View {
    let days:[Date:[String:Int]]
    @EnvironmentObject private var p:Player
    @State private var open:ListenDay?
    private static var cal:Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }

    static func days(_ log:ChartLog) -> [Date:[String:Int]] {
        let from = Date().addingTimeInterval(-372*86400).timeIntervalSince1970*1000
        var out = [Date:[String:Int]]()
        for row in log.rows { for t in row.times where t > from { out[cal.startOfDay(for:Date(timeIntervalSince1970:t/1000)),default:[:]][row.key,default:0] += 1 } }
        return out
    }
    private func total(_ d:Date) -> Int { days[d]?.values.reduce(0,+) ?? 0 }
    var body:some View {
        let cal = Self.cal, today = cal.startOfDay(for:Date())
        let first = cal.dateInterval(of:.weekOfYear,for:cal.date(byAdding:.day,value:-364,to:today) ?? today)?.start ?? today
        let weeks = (0..<54).compactMap { cal.date(byAdding:.day,value:$0*7,to:first) }.filter { $0 <= today }
        let counts = days.keys.map(total).sorted()
        let steps = [0.25,0.5,0.8].map { counts[min(counts.count-1,Int(Double(counts.count)*$0))] }
        let best = days.keys.max { (total($0),$0) < (total($1),$1) }
        VStack(alignment:.leading,spacing:12) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(alignment:.top,spacing:3) {
                    ForEach(weeks,id:\.self) { w in
                        VStack(spacing:3) {
                            Text(monthStarts(w,cal) ? w.formatted(.dateTime.month(.abbreviated)) : " ").font(.brew(10.5)).foregroundStyle(Color.latte).fixedSize().frame(width:14,height:14,alignment:.leading)
                            ForEach(0..<7,id:\.self) { i in
                                let d = cal.startOfDay(for:cal.date(byAdding:.day,value:i,to:w) ?? w), n = total(d)
                                RoundedRectangle(cornerRadius:4).fill(n == 0 ? Color.cream.opacity(d > today ? 0 : 0.07) : Color.rose.opacity(n <= steps[0] ? 0.3 : n <= steps[1] ? 0.5 : n <= steps[2] ? 0.75 : 1)).frame(width:14,height:14)
                                    .onTapGesture { if n > 0 { Haptics.tap(0.4); open = day(d) } }
                                    .accessibilityHidden(n == 0).accessibilityLabel(Text("\(n) plays") + Text(verbatim:", " + d.formatted(date:.abbreviated,time:.omitted))).accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                }
            }.defaultScrollAnchor(.trailing)
            HStack(alignment:.top,spacing:22) {
                fact(days.count.formatted(),"days with music")
                fact(streak(today,cal).formatted(),"days in a row")
                if let best { fact(best.formatted(.dateTime.day().month(.abbreviated)),"best day") }
            }
        }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
        .sheet(item:$open) { d in DaySheet(day:d).environmentObject(p) }
    }
    private func monthStarts(_ w:Date,_ cal:Calendar) -> Bool { cal.component(.day,from:w) <= 7 }
    private func streak(_ today:Date,_ cal:Calendar) -> Int {
        var d = total(today) > 0 ? today : cal.date(byAdding:.day,value:-1,to:today) ?? today, n = 0
        while total(d) > 0 { n += 1; d = cal.date(byAdding:.day,value:-1,to:d) ?? .distantPast }
        return n
    }
    private func day(_ d:Date) -> ListenDay? {
        let list = (days[d] ?? [:]).compactMap { k,n in p.catalog.lookup[k].map { (song:$0,plays:n) } }.sorted { ($0.plays,$1.song.title) > ($1.plays,$0.song.title) }
        return list.isEmpty ? nil : ListenDay(id:d,songs:list)
    }
    private func fact(_ value:String,_ label:LocalizedStringKey) -> some View {
        VStack(alignment:.leading,spacing:1) {
            Text(value).font(.brew(18,"ExtraBold")).foregroundStyle(Color.cream)
            Text(label).font(.brew(12)).foregroundStyle(Color.latte)
        }
    }
    private struct DaySheet:View {
        let day:ListenDay
        @EnvironmentObject var p:Player
        @Environment(\.dismiss) private var dismiss
        var body:some View {
            let name = day.id.formatted(.dateTime.weekday(.wide).day().month(.wide)), songs = day.songs.map(\.song)
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text(name).font(.brew(20,"ExtraBold")).foregroundStyle(Color.cream)
                    Spacer()
                    Button { p.begin(songs,at:0,from:name); dismiss() } label: { Image(systemName:"play.fill").font(.system(size:18,weight:.bold)).foregroundStyle(Color.ink).frame(width:46,height:46).background(Color.rose,in:Circle()) }.accessibilityLabel("Play this day")
                }
                ScrollView {
                    LazyVStack(spacing:4) {
                        ForEach(Array(day.songs.enumerated()),id:\.element.song.id) { i,row in
                            Button { p.begin(songs,at:i,from:name); dismiss() } label: {
                                HStack { TrackLabel(song:row.song); Spacer(minLength:8); if row.plays > 1 { Text(verbatim:"\(row.plays)×").font(.brew(13)).foregroundStyle(Color.latte) } }.frame(height:60).contentShape(Rectangle())
                            }
                        }
                    }
                }
            }.padding(20).presentationDetents([.medium,.large]).presentationDragIndicator(.visible).presentationBackground(Color.roast)
        }
    }
}
