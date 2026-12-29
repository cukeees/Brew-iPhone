import SwiftUI

/// (1.2) What plays next in a listening session: the host's Brew suggests songs, everybody votes or wishes one from their own songs.
struct SessionWishes:View {
    @ObservedObject var together:Together
    @EnvironmentObject private var p:Player
    @State private var wishing = false
    @State private var q = ""
    @State private var problem:String?
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("What plays next?").font(.brew(17,"ExtraBold"))
                Spacer()
                if together.host { Toggle("Take wishes",isOn:Binding(get:{ together.canWish },set:{ v in go { await together.allowWishes(v) } })).labelsHidden().tint(Color.rose) }
            }
            if together.canWish {
                ForEach(together.wishes.prefix(8)) { w in
                    Button { go { await together.vote(w) } } label: {
                        HStack(spacing:12) {
                            VStack(alignment:.leading,spacing:2) {
                                Text(verbatim:w.title).font(.brew(15,"Bold")).foregroundStyle(Color.cream)
                                (w.have == false ? Text("The host doesn't have it") : Text(verbatim:w.artist + (w.by.isEmpty ? "" : " · @" + w.by))).font(.brew(12.5)).foregroundStyle(Color.latte)
                            }.lineLimit(1)
                            Spacer()
                            HStack(spacing:5) { if w.votes > 0 { Text(verbatim:"\(w.votes)").monospacedDigit() }; Image(systemName:w.mine ? "arrowshape.up.fill" : "arrowshape.up") }.font(.brew(15,"ExtraBold")).foregroundStyle(w.mine ? Color.rose : Color.latte)
                        }.padding(.horizontal,14).frame(minHeight:52).background(w.mine ? Color.rose.opacity(0.18) : Color.cream.opacity(0.07),in:RoundedRectangle(cornerRadius:14,style:.continuous)).contentShape(Rectangle())
                    }.disabled(w.have == false).opacity(w.have == false ? 0.5 : 1).accessibilityAddTraits(w.mine ? .isSelected : [])
                }
                if together.wishes.isEmpty { Text("Nothing to vote on yet. Wish the first song.").font(.brew(13)).foregroundStyle(Color.latte) }
                if wishing { search } else {
                    Button { withAnimation(.snappy) { wishing = true } } label: { Label("Wish a song",systemImage:"plus").font(.brew(14.5,"ExtraBold")).foregroundStyle(Color.rose).frame(maxWidth:.infinity,minHeight:46).background(Color.rose.opacity(0.14),in:Capsule()) }
                }
            } else { Text("Switched off: only you pick the music.").font(.brew(13)).foregroundStyle(Color.latte) }
            if let problem { Text(verbatim:problem).font(.brew(13)).foregroundStyle(Color.pale) }
        }.buttonStyle(BrewPress())
    }
    private var search:some View {
        let t = q.trimmingCharacters(in:.whitespaces), typed = ListText.pair(t)
        return VStack(alignment:.leading,spacing:6) {
            TextField("Search, or type Artist - Title",text:$q).autocorrectionDisabled().modifier(BrewField())
            if t.count > 1 {
                ForEach(BrewFind.rank(p.songs.filter { !$0.id.hasPrefix("tog:") },t) { $0.title + " " + $0.artist }.prefix(4)) { s in Button { wish(s.title,s.artist) } label: { TrackLabel(song:s).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()) } }
                if !typed.artist.isEmpty { Button { wish(typed.title,typed.artist) } label: { Text(verbatim:"“" + typed.title + "” – " + typed.artist).font(.brew(14.5,"Bold")).foregroundStyle(Color.rose).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle()) } }
            }
        }
    }
    private func wish(_ t:String,_ a:String) { q = ""; withAnimation(.snappy) { wishing = false }; Haptics.tap(); go { await together.wish(t,a) } }
    private func go(_ f:@escaping () async -> String?) { Task { @MainActor in problem = await f() } }
}
