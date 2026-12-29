import SwiftUI

/// (1.2) New from the artists you play most: cukees.com asks Deezer, only the artists' names go along. A tap opens the release there.
struct NewReleases:View {
    let artists:[String]
    @EnvironmentObject private var p:Player
    @ObservedObject private var net = Net.shared
    struct Item:Codable,Identifiable { let artist:String; let title:String; let kind:String; let date:String; let cover:String?; let link:String; var id:String { link } }
    private struct Kept:Codable { let key:String; let at:Date; let list:[Item] }
    @State private var list = [Item]()
    private var on:Bool { !p.preview && !p.visitor && !p.sample && !p.guest && p.signedIn }
    static func day(_ s:String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier:"en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from:s).map { $0.formatted(.dateTime.day().month(.abbreviated)) } ?? s
    }
    var body:some View {
        let names = Array(artists.prefix(12))
        Group {
            if !list.isEmpty {
                VStack(spacing:0) {
                    SectionTitle(title:"New from your artists")
                    ScrollView(.horizontal,showsIndicators:false) {
                        LazyHStack(alignment:.top,spacing:14) {
                            ForEach(list) { x in
                                if let u = URL(string:x.link) {
                                    Link(destination:u) {
                                        VStack(alignment:.leading,spacing:0) {
                                            CoverPicture(url:x.cover.flatMap(URL.init(string:)),edge:400) { Color.mocha }.frame(width:138,height:138).clipShape(RoundedRectangle(cornerRadius:8)).shadow(color:.black.opacity(0.3),radius:10,y:8)
                                            Text(verbatim:x.title).font(.brew(14,"Bold")).foregroundStyle(Color.cream).padding(.top,8)
                                            Text(verbatim:x.artist + " · " + Self.day(x.date)).font(.brew(12.5)).foregroundStyle(Color.faded)
                                        }.lineLimit(1).frame(width:138).contentShape(Rectangle())
                                    }.buttonStyle(BrewPress())
                                }
                            }
                        }.padding(.horizontal,16)
                    }.padding(.horizontal,-16)
                }
            }
        }
        .task(id:names) {
            guard on, !names.isEmpty else { return }
            let key = names.sorted().joined(separator:"|"), store = "brewReleases.\(p.accountID ?? 0)"
            if let d = UserDefaults.standard.data(forKey:store), let k = try? JSONDecoder().decode(Kept.self,from:d) {
                list = k.list
                if Date().timeIntervalSince(k.at) < (k.key == key ? 12 : 3) * 3600 { return }
            }
            guard net.online else { return }
            var u = URLComponents(); u.path = "/api/new-releases"; u.queryItems = [URLQueryItem(name:"artists",value:names.map { $0.replacingOccurrences(of:"|",with:" ") }.joined(separator:"|"))]
            struct Answer:Decodable { let releases:[Item] }
            guard let d = try? await API.call((u.string ?? "").replacingOccurrences(of:"+",with:"%2B")), let a = try? JSONDecoder().decode(Answer.self,from:d) else { return }
            list = a.releases
            if let d = try? JSONEncoder().encode(Kept(key:key,at:Date(),list:a.releases)) { UserDefaults.standard.set(d,forKey:store) }
        }
    }
}
