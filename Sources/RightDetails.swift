import SwiftUI

/// (1.2) "Find the right details" in Edit song: cukees.com asks Deezer for songs that could be meant. A tap fills in title, artist,
/// album and cover; nothing is changed until you press Save.
struct RightDetails:View {
    @Binding var title:String; @Binding var artist:String; @Binding var album:String; @Binding var picture:Data?
    struct Hit:Decodable,Equatable { let title:String; let artist:String; let album:String; let cover:String? }
    @State private var hits:[Hit]?
    @State private var busy = false
    @State private var note:String?
    @State private var taken:Hit?
    var body:some View {
        Section {
            Button { look() } label: {
                HStack { Label("Find the right details",systemImage:"wand.and.stars").font(.brew(16,"ExtraBold")).foregroundStyle(Color.rose); Spacer(); if busy { ProgressView() } }.contentShape(Rectangle())
            }.disabled(busy || title.trimmingCharacters(in:.whitespaces).isEmpty)
            if let note { Text(verbatim:note).font(.brew(14)).foregroundStyle(Color.latte) }
            ForEach(Array((hits ?? []).enumerated()),id:\.offset) { _,h in
                Button { take(h) } label: {
                    HStack(spacing:12) {
                        CoverPicture(url:h.cover.flatMap(URL.init(string:)),edge:160) { Color.roast }.frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:8,style:.continuous))
                        VStack(alignment:.leading,spacing:2) { Text(verbatim:h.title).font(.brew(15,"Bold")).foregroundStyle(Color.cream); Text(verbatim:h.artist + (h.album.isEmpty ? "" : " · " + h.album)).font(.brew(13)).foregroundStyle(Color.latte) }.lineLimit(1)
                        Spacer()
                        if taken == h { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.rose) }
                    }.contentShape(Rectangle())
                }.disabled(busy)
            }
        }.listRowBackground(Color.mocha).buttonStyle(.plain)
    }
    private func look() {
        busy = true; note = nil
        Task { @MainActor in
            defer { busy = false }
            var u = URLComponents(); u.path = "/api/find-song"; u.queryItems = [URLQueryItem(name:"title",value:title),URLQueryItem(name:"artist",value:artist)]
            struct Answer:Decodable { let songs:[Hit] }
            do {
                let a = try JSONDecoder().decode(Answer.self,from:try await API.call((u.string ?? "").replacingOccurrences(of:"+",with:"%2B")))
                hits = a.songs; if a.songs.isEmpty { note = L("Nothing found. Shorten the title and try again.") }
            } catch { note = error.localizedDescription }
        }
    }
    private func take(_ h:Hit) {
        title = h.title; artist = h.artist; if !h.album.isEmpty { album = h.album }
        taken = h; Haptics.tick()
        guard let c = h.cover, let big = c.replacingOccurrences(of:"/[0-9]+x[0-9]+-",with:"/1000x1000-",options:.regularExpression).addingPercentEncoding(withAllowedCharacters:.alphanumerics) else { return }
        busy = true
        Task { @MainActor in defer { busy = false }; if let d = try? await API.call("/api/cover-file?u=" + big), UIImage(data:d) != nil, taken == h { picture = d } }
    }
}
