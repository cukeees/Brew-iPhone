import SwiftUI

// (1.1) The five songs the world plays most right now, or an artist's five biggest, from Deezer (cukees.com asks, a few times a day).
// A song you have plays with a tap; the others just show what is out there.
struct WorldTop:View {
    var artist = ""
    @EnvironmentObject var p:Player
    @ObservedObject private var net = Net.shared
    struct Hit:Decodable { let title:String; let artist:String; let cover:String? }
    private struct Answer:Decodable { let world:[Hit] }
    @State private var hits:[Hit]?
    private static var kept = [String:[Hit]]()
    private func nk(_ s:String) -> String { BrewFiles.nrm(s) }
    private func mine(_ h:Hit) -> Song? {
        let t = nk(h.title), a = nk(h.artist)
        return p.songs.first { nk($0.title) == t && (nk($0.artist).contains(a) || a.contains(nk($0.artist))) && !$0.artist.isEmpty }
    }
    var body:some View {
        Group {
            if !p.preview && !p.visitor && !p.sample, let hits, !hits.isEmpty {
                VStack(alignment:.leading,spacing:0) {
                    SectionTitle(title:"Top 5 worldwide")
                    ForEach(Array(hits.enumerated()),id:\.offset) { i,h in
                        let song = mine(h)
                        Button { if let song { p.begin([song],at:0,from:"Top 5") } } label: {
                            HStack(spacing:12) {
                                Text(verbatim:"\(i + 1)").font(.custom("BagelFatOne-Regular",size:20)).foregroundStyle(Color.rose).frame(width:24)
                                CoverPicture(url:h.cover.flatMap(URL.init(string:)),edge:160) { Color.mocha }.frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                                VStack(alignment:.leading,spacing:2) { Text(verbatim:h.title).font(.brew(15,"Bold")).lineLimit(1); Text(verbatim:h.artist).font(.brew(12.5)).foregroundStyle(Color.latte).lineLimit(1) }
                                Spacer(minLength:4)
                                if song != nil { Image(systemName:"play.fill").font(.system(size:13)).foregroundStyle(Color.pale) }
                            }.opacity(song == nil ? 0.62 : 1).frame(minHeight:58).contentShape(Rectangle())
                        }.disabled(song == nil)
                    }
                    Text("Worldwide chart from Deezer.").font(.brew(12)).foregroundStyle(Color.latte).padding(.top,6)
                }
            }
        }
        .task(id:artist) {
            if let k = WorldTop.kept[artist] { hits = k; return }
            guard net.online, !p.preview, !p.visitor, !p.sample else { return }
            var parts = URLComponents(); parts.path = "/api/artist-top"; if !artist.isEmpty { parts.queryItems = [URLQueryItem(name:"artist",value:artist)] }
            guard let path = parts.string, let d = try? await API.call(path), let a = try? JSONDecoder().decode(Answer.self,from:d) else { return }
            WorldTop.kept[artist] = a.world; hits = a.world
        }
    }
}
