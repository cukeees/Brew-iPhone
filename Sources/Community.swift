import SwiftUI

struct CommunityCharts: View {
    @EnvironmentObject var p:Player
    struct Listener:Decodable,Identifiable { let id:Int; let name:String }
    struct Directory:Decodable { let people:[Listener]; let sharing:Bool; let me:Int }
    struct Track:Decodable { let title,artist:String; let plays:Int }
    struct Chart:Decodable { let songs:[Track]; let latest:Track?; let current:Track? }
    struct SafetyList:Decodable { let blocked:[Listener] }
    @State private var blocked:[Listener] = []
    @State private var me = -1
    @State private var reporting = false
    @State private var blockTarget:Listener?
    @State private var reason = "Harassment"
    @State private var detail = ""
    @State private var notice = ""
    @State private var people:[Listener] = []
    @State private var sharing = false
    @State private var more = false
    @State private var selected:Listener?
    @State private var chart:Chart?
    @State private var busy = false
    @State private var error = ""
    @State private var expanded = false
    private func tag(_ s:String) -> String {
        let base = s.lowercased().replacingOccurrences(of:#"\s*[(\[]?\b(feat\.?|ft\.?|featuring)\s+.*$"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"[\[(](official (music )?(audio|video)|lyrics?|explicit)[\])]"#,with:"",options:.regularExpression)
        return String(base.folding(options:.diacriticInsensitive,locale:Locale(identifier:"en_US_POSIX")).filter { $0.isLetter || $0.isNumber })
    }
    private func key(_ artist:String,_ title:String) -> String { tag(artist)+"|"+tag(title) }
    @MainActor private func load(after:Int = 0,change:Bool = false) async {
        guard !busy else { return }
        busy = true; error = ""
        defer { busy = false }
        do {
            if change { _ = try await API.call("/api/community",["sharing":!sharing]) }
            let raw = try await API.call("/api/community?after=\(after)")
            let page = try JSONDecoder().decode(Directory.self,from:raw)
            if after == 0 { people = []; selected = nil; chart = nil }
            me = page.me
            if after == 0 {
                let safety = try await API.call("/api/safety")
                blocked = try JSONDecoder().decode(SafetyList.self,from:safety).blocked
            }
            people += page.people; sharing = page.sharing; more = page.people.count == 50
        } catch { self.error = error.localizedDescription }
    }
    @MainActor private func choose(_ person:Listener) async {
        selected = person; chart = nil; error = ""; reporting = false; notice = ""; detail = ""
        do {
            let raw = try await API.call("/api/community/\(person.id)")
            if selected?.id == person.id { chart = try JSONDecoder().decode(Chart.self,from:raw) }
        } catch { self.error = error.localizedDescription }
    }
    @MainActor private func safety(_ action:String,_ person:Listener) async {
        guard !busy else { return }
        busy = true
        do {
            _ = try await API.call("/api/safety",["target":person.id,"action":action,"reason":reason,"detail":action=="report" ? detail : ""])
            busy = false
            reporting = false; detail = ""
            if action == "report" { notice = "Report sent to Brew for review." }
            else { selected = nil; chart = nil; notice = action=="block" ? "Listener blocked." : "Listener unblocked."; await load() }
        } catch { busy = false; self.error = error.localizedDescription }
    }
    @ViewBuilder private func safetyButtons(_ person:Listener) -> some View {
        HStack {
            Button("Report") { reporting.toggle() }
            Button("Block",role:.destructive) { blockTarget = person }
        }.disabled(busy)
        if reporting {
            Picker("Reason",selection:$reason) {
                ForEach(["Harassment","Inappropriate content","Spam","Other"],id:\.self) { value in Text(value) }
            }
            TextField("Issue or song title (optional)",text:$detail,axis:.vertical).lineLimit(1...4)
            Button("Send report") { Task { await safety("report",person) } }.disabled(busy || detail.utf16.count > 500)
        }
    }
    var body:some View {
        DisclosureGroup("Community charts",isExpanded:$expanded) {
            VStack(alignment:.leading,spacing:12) {
                Text("Sharing shows your username, current and last played song and up to 50 most played songs, artists and counts to signed-in listeners. Audio stays on your device.").font(.brew(13))
                Button(sharing ? "Stop sharing" : "Share my chart") { Task { await load(change:true) } }.disabled(busy)
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(people) { person in
                            Button { Task { await choose(person) } } label: { Text("@"+person.name).padding(6) }
                        }
                        if more { Button("More") { Task { await load(after:people.last?.id ?? 0) } } }
                    }
                }
                if !blocked.isEmpty {
                    DisclosureGroup("Blocked listeners") {
                        ForEach(blocked) { person in
                            Button("Unblock @"+person.name) { Task { await safety("unblock",person) } }
                        }
                    }
                }
                if !notice.isEmpty { Text(notice).font(.brew(13)) }
                if let selected, let chart {
                    if selected.id != me { safetyButtons(selected) }
                    Text("@"+selected.name+" · All time").font(.brew(16,"Bold"))
                    if let t = chart.current { Text("Playing now · \(t.title) — \(t.artist)") }
                    else if let t = chart.latest { Text("Last played · \(t.title) — \(t.artist)") }
                    rankings(chart)
                }
                if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
            }.task { await load() }
        }.tint(Color.rose).padding(.vertical,10)
        .alert(item:$blockTarget) { person in
            Alert(title:Text("Block @"+person.name+"?"),message:Text("You will no longer see each other in community charts."),primaryButton:.destructive(Text("Block")) { Task { await safety("block",person) } },secondaryButton:.cancel())
        }
    }
    private func rankings(_ chart:Chart) -> some View {
        let index = Dictionary(grouping:p.songs) { key($0.artist,$0.title) }
        return ForEach(Array(chart.songs.enumerated()),id:\.offset) { i,t in
            let group = index[key(t.artist,t.title)] ?? []
            let playable = group.count == 1 && !tag(t.title).isEmpty && !["","unknownartist"].contains(tag(t.artist))
            Button { if playable { p.begin(group,at:0,from:"Community charts") } } label:{
                VStack(alignment:.leading) {
                    Text("\(i+1). \(t.title) · \(t.artist)")
                    Text("\(t.plays) plays · "+(playable ? "Play" : "Not in your library")).font(.brew(12)).foregroundStyle(Color.latte)
                }
            }.disabled(!playable)
        }
    }
}
