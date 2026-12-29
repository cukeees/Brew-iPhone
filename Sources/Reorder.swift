import SwiftUI

// (build 48) Put the songs of a playlist or of an album in your own order: drag the handles, then Done.
// (1.2) The same for the playlists themselves.
struct ReorderJob: Identifiable {
    let id:String
    let title:String
    let songs:[Song]
    let save:([String]) -> Void
}
struct ReorderSheet: View {
    let job:ReorderJob
    @State private var songs = [Song]()
    var body: some View {
        OrderPage(title:Text(verbatim:job.title),rows:$songs,save:{ job.save(songs.map(\.id)) }) { s in
            HStack(spacing:12) {
                Cover(song:s).frame(width:42,height:42)
                VStack(alignment:.leading,spacing:2) { Text(verbatim:s.title).font(.brew(15.5,"Bold")).foregroundStyle(Color.cream); Text(verbatim:s.artist).font(.brew(13)).foregroundStyle(Color.latte) }.lineLimit(1)
            }
        }.onAppear { if songs.isEmpty { songs = job.songs } }
    }
}
struct ReorderLists: View {
    @EnvironmentObject private var p:Player
    @State private var lists = [Mix]()
    var body: some View {
        OrderPage(title:Text("Your playlists"),rows:$lists,save:{ p.orderLists(lists.map(\.id)) }) { m in Text(verbatim:m.name).font(.brew(16.5,"Bold")).foregroundStyle(Color.cream).lineLimit(1) }
            .onAppear { if lists.isEmpty { lists = p.mixes } }
    }
}
private struct OrderPage<Row:Identifiable,V:View>: View {
    let title:Text
    @Binding var rows:[Row]
    let save:() -> Void
    @ViewBuilder let row:(Row) -> V
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List { ForEach(rows) { row($0).listRowBackground(Color.mocha) }.onMove { from,to in rows.move(fromOffsets:from,toOffset:to); Haptics.tick() } }
                .environment(\.editMode,.constant(.active)).scrollContentBackground(.hidden).background(Color.roast)
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) { Button("Done") { save(); Haptics.success(); dismiss() } }
                }
        }.tint(.rose)
    }
}
extension Player {
    private var orderKey:String { "brewListOrder.\(accountID ?? -1)" }
    /// your own order of the playlists, on this iPhone; new ones come at the end
    func inMyOrder(_ all:[Mix]) -> [Mix] {
        guard let want = UserDefaults.standard.stringArray(forKey:orderKey), !want.isEmpty else { return all }
        let place = Dictionary(want.enumerated().map { ($1,$0) },uniquingKeysWith:{ a,_ in a })
        return all.enumerated().sorted { (place[$0.element.id] ?? Int.max,$0.offset) < (place[$1.element.id] ?? Int.max,$1.offset) }.map(\.element)
    }
    func orderLists(_ ids:[String]) { UserDefaults.standard.set(ids,forKey:orderKey); mixes = inMyOrder(mixes) }
}
