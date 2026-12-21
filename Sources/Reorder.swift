import SwiftUI

// (build 48) Put the songs of a playlist or of an album in your own order: drag the handles, then Done.
struct ReorderJob: Identifiable {
    let id:String
    let title:String
    let songs:[Song]
    let save:([String]) -> Void
}
struct ReorderSheet: View {
    let job:ReorderJob
    @Environment(\.dismiss) private var dismiss
    @State private var songs = [Song]()
    var body: some View {
        NavigationStack {
            List {
                ForEach(songs,id:\.id) { song in
                    VStack(alignment:.leading,spacing:2) {
                        Text(song.title).font(.brew(15)).lineLimit(1)
                        Text(song.artist).font(.brew(12,"Regular")).foregroundStyle(Color.faded).lineLimit(1)
                    }
                }
                .onMove { from,to in songs.move(fromOffsets:from,toOffset:to) }
            }
            .environment(\.editMode,.constant(.active))
            .navigationTitle(job.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Done") { job.save(songs.map(\.id)); dismiss() } }
            }
        }
        .onAppear { if songs.isEmpty { songs = job.songs } }
    }
}
