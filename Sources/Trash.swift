import SwiftUI

// (1.2) Recently deleted: songs you remove from Brew and playlists you delete stay on this iPhone for 30 days and come back
// with one tap, with their lyrics and cover. "Delete now" really deletes them. Signing the account away empties it.
struct Gone:Codable,Identifiable {
    var id:String
    var at:Double                       // ms
    var item:MyMusic.Item? = nil
    var list:MyMusic.PlaylistEntry? = nil
    static let days = 30.0
    var left:Int { max(0,Int((Gone.days - (Date().timeIntervalSince1970 * 1000 - at) / 86_400_000).rounded(.up))) }
}
extension MyMusic {
    private var trashFolder:URL {
        let url = MyMusic.folder.appendingPathComponent("trash-\(account)",isDirectory:true)
        if !FileManager.default.fileExists(atPath:url.path) {
            try? FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            var v = URLResourceValues(); v.isExcludedFromBackup = true; var u = url; try? u.setResourceValues(v)
        }
        return url
    }
    private var trashList:URL { trashFolder.appendingPathComponent("list.json") }
    var trash:[Gone] {
        guard account >= 0, let d = try? Data(contentsOf:trashList) else { return [] }
        return ((try? JSONDecoder().decode([Gone].self,from:d)) ?? []).sorted { $0.at > $1.at }
    }
    private func keepTrash(_ l:[Gone]) { if let d = try? JSONEncoder().encode(l) { try? d.write(to:trashList,options:.atomic) }; objectWillChange.send() }
    private func box(_ id:String) -> URL { trashFolder.appendingPathComponent(Downloads.safe(id),isDirectory:true) }
    var trashBytes:Int64 { trash.reduce(0) { $0 + ($1.item?.bytes ?? 0) } }

    /// moves the files of songs aside, all in one go: the list is written once, also for a thousand songs. Gives the ones it kept;
    /// the others are deleted like before
    func setAsideDeleted(_ items:[Item]) -> Set<String> {
        guard account >= 0, !items.isEmpty else { return [] }
        let kept = items.filter(moveAside), ids = Set(kept.map(\.id))
        if !kept.isEmpty { keepTrash(kept.map { Gone(id:$0.id,at:MyMusic.now,item:$0) } + trash.filter { !ids.contains($0.id) }) }
        return ids
    }
    private func moveAside(_ item:Item) -> Bool {
        let fm = FileManager.default, from = MyMusic.fileURL(item.file)
        guard fm.fileExists(atPath:from.path) else { return false }
        let to = box(item.id); try? fm.removeItem(at:to)
        guard (try? fm.createDirectory(at:to,withIntermediateDirectories:true)) != nil, (try? fm.moveItem(at:from,to:to.appendingPathComponent("audio." + from.pathExtension))) != nil else { return false }
        let words = MyMusic.lyricsFile(item.id)
        try? fm.copyItem(at:words,to:to.appendingPathComponent("lyrics"))
        try? fm.copyItem(at:words.appendingPathExtension("source"),to:to.appendingPathComponent("lyrics.source"))
        if let key = item.cover { for l in [true,false] { if let c = MyMusic.coverURL(key,large:l) { try? fm.copyItem(at:c,to:to.appendingPathComponent(l ? "cover" : "thumb")) } } }
        return true
    }
    func setAsideDeleted(_ list:PlaylistEntry) { guard account >= 0, !list.fps.isEmpty else { return }; keepTrash([Gone(id:"pl:" + list.id,at:MyMusic.now,list:list)] + trash.filter { $0.id != "pl:" + list.id }) }

    enum Back { case back, already, failed }
    func bring(_ g:Gone) -> Back {
        if let l = g.list { bringList(l); keepTrash(trash.filter { $0.id != g.id }); return .back }
        guard let item = g.item else { return .failed }
        if saved.items.contains(where:{ $0.id == item.id || ($0.sha != nil && $0.sha == item.sha) }) { burn(g); return .already }
        let fm = FileManager.default, from = box(g.id)
        guard let audio = (try? fm.contentsOfDirectory(at:from,includingPropertiesForKeys:nil))?.first(where:{ $0.lastPathComponent.hasPrefix("audio.") }) else { return .failed }
        var file = item.file
        if fm.fileExists(atPath:MyMusic.fileURL(file).path) { file = file.hasPrefix("v/") ? "v/" + MyMusic.freeName(String(file.dropFirst(2)),ext:audio.pathExtension) : UUID().uuidString + "." + audio.pathExtension }
        let to = MyMusic.fileURL(file)
        try? fm.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
        guard (try? fm.moveItem(at:audio,to:to)) != nil else { return .failed }
        var back = item; back.file = file
        let words = MyMusic.lyricsFile(item.id)
        if fm.fileExists(atPath:from.appendingPathComponent("lyrics").path) {
            try? fm.removeItem(at:words); try? fm.createDirectory(at:words.deletingLastPathComponent(),withIntermediateDirectories:true)
            back.lyrics = (try? fm.copyItem(at:from.appendingPathComponent("lyrics"),to:words)) != nil
            try? fm.copyItem(at:from.appendingPathComponent("lyrics.source"),to:words.appendingPathExtension("source"))
        } else { back.lyrics = false }
        if let key = item.cover { for l in [true,false] {
            let c = MyMusic.folder.appendingPathComponent("covers/" + Downloads.safe(key) + (l ? ".jpg" : ".t.jpg"))
            if !fm.fileExists(atPath:c.path) { try? fm.copyItem(at:from.appendingPathComponent(l ? "cover" : "thumb"),to:c) }
        } }
        bringItem(back); burn(g)
        return .back
    }
    /// really gone
    func burn(_ g:Gone) { burn([g]) }
    private func burn(_ l:[Gone]) {
        if l.isEmpty { return }
        for g in l where g.item != nil {
            try? FileManager.default.removeItem(at:box(g.id)); if !saved.items.contains(where:{ $0.id == g.id }) { try? PhoneVideos.shared.unlink(g.id,account) }
        }
        let ids = Set(l.map(\.id)); keepTrash(trash.filter { !ids.contains($0.id) })
    }
    func burnAll() { burn(trash); if account >= 0 { try? FileManager.default.removeItem(at:trashFolder) }; objectWillChange.send() }
    func burnOld() { burn(trash.filter { $0.left <= 0 }) }
}

struct TrashCard:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var mine = MyMusic.shared
    var body:some View {
        let n = mine.trash.count
        if n > 0 {
            Button { p.library = .trash } label: {
                HStack(spacing:12) {
                    Image(systemName:"trash").font(.system(size:17,weight:.bold)).foregroundStyle(Color.rose).frame(width:30)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Recently deleted").font(.brew(16,"ExtraBold")).foregroundStyle(Color.cream)
                        Text("Stays here for 30 days").font(.brew(13)).foregroundStyle(Color.latte)
                    }
                    Spacer(); Text(verbatim:"\(n)").font(.brew(15,"Bold")).foregroundStyle(Color.latte); Image(systemName:"chevron.right").foregroundStyle(Color.faded)
                }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:16)).contentShape(Rectangle())
            }.buttonStyle(BrewPress()).accessibilityIdentifier("Trash")
        }
    }
}
struct TrashSheet:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var mine = MyMusic.shared
    @Environment(\.dismiss) private var dismiss
    @State private var note:LocalizedStringKey = ""
    @State private var sure = false
    var body:some View {
        let list = mine.trash
        NavigationStack {
            List {
                if note != "" { Text(note).font(.brew(14,"Bold")).foregroundStyle(Color.pale).listRowBackground(Color.clear) }
                if list.isEmpty { BearEmpty(title:"Nothing here",text:"Songs and playlists you delete wait here for 30 days.").listRowBackground(Color.clear) }
                ForEach(list) { g in
                    HStack(spacing:12) {
                        Image(systemName:g.list == nil ? "music.note" : "music.note.list").foregroundStyle(Color.rose).frame(width:26)
                        VStack(alignment:.leading,spacing:2) {
                            Text(verbatim:g.item?.title ?? g.list?.name ?? "").font(.brew(16,"Bold")).foregroundStyle(Color.cream).lineLimit(1)
                            Text("\(g.left) days left").font(.brew(13)).foregroundStyle(Color.latte)
                        }
                        Spacer()
                        Button("Bring back") {
                            switch mine.bring(g) { case .back: note = "It's back."; Haptics.success(); case .already: note = "You already have this song."; case .failed: note = "That file isn't there any more." }
                            p.applyOwn(changed:true)
                        }.font(.brew(14,"ExtraBold")).foregroundStyle(Color.ink).buttonStyle(BrewPill(h:14,v:9))
                    }.listRowBackground(Color.mocha)
                    .swipeActions { Button("Delete now",role:.destructive) { mine.burn(g) } }
                }
                if !list.isEmpty {
                    if sure {
                        HStack { Button("Cancel") { sure = false }.foregroundStyle(Color.cream); Spacer(); Button("Yes, delete all") { mine.burnAll(); sure = false; Haptics.success() }.foregroundStyle(Color.rose) }.font(.brew(15,"ExtraBold")).buttonStyle(.plain).listRowBackground(Color.mocha)
                    } else {
                        Button { sure = true } label: { Text("Delete all now") + Text(verbatim:" · " + mine.trashBytes.formatted(.byteCount(style:.file))) }.font(.brew(15,"Bold")).foregroundStyle(Color.rose).listRowBackground(Color.mocha)
                    }
                }
            }.scrollContentBackground(.hidden).background(Color.roast)
            .navigationTitle("Recently deleted").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(.rose)
    }
}
