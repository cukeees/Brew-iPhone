import SwiftUI
import UniformTypeIdentifiers

// (1.1) A backup for the songs that only live on this iPhone. Two ways, both your choice:
//  - with the iPhone's own backup (iCloud or a computer): off at first, because music can fill the free 5 GB of iCloud quickly;
//  - a copy of everything as normal files, wherever you like: iCloud Drive, a USB stick, another app. The folder can be added to any
//    Brew again (songs, their lyrics and covers find each other by name).
enum MusicBackup {
    static let key = "brewBackupMusic"
    static var on:Bool { UserDefaults.standard.bool(forKey:key) }
    static func apply() {
        for folder in [BrewFiles.folder,MyMusic.visible] { var v = URLResourceValues(); v.isExcludedFromBackup = !on; var u = folder; try? u.setResourceValues(v) }
    }
    private static func clean(_ s:String) -> String {
        let bad = CharacterSet(charactersIn:"/\\:*?\"<>|").union(.controlCharacters)
        let t = String(s.unicodeScalars.map { bad.contains($0) ? "_" : Character($0) }).trimmingCharacters(in:CharacterSet(charactersIn:" ."))
        var out = String(t.prefix(90)); while out.utf8.count > 200 { out.removeLast() } // file names may have 255 bytes; one Korean letter takes three
        return out
    }
    struct Piece { let file:URL; let name:String; let lyrics:URL?; let cover:URL? }
    /// A folder with every song under a readable name. The songs are linked, not copied, so it takes no extra room until it is saved somewhere.
    static func pack(_ pieces:[Piece]) throws -> (URL,Int) { // and how many songs couldn't be read
        let fm = FileManager.default, day = Date().formatted(.iso8601.year().month().day())
        let root = fm.temporaryDirectory.appendingPathComponent("Brew music " + day,isDirectory:true)
        try? fm.removeItem(at:root); try fm.createDirectory(at:root,withIntermediateDirectories:true)
        var used = Set<String>(), lost = 0
        for p in pieces {
            var name = clean(p.name); if name.isEmpty { name = "Song" }
            var n = 2; let first = name
            while !used.insert(name.lowercased()).inserted { name = first + " \(n)"; n += 1 }
            let to = root.appendingPathComponent(name + "." + p.file.pathExtension)
            do { try fm.linkItem(at:p.file,to:to) } catch { do { try fm.copyItem(at:p.file,to:to) } catch { lost += 1; continue } }
            if let l = p.lyrics { try? fm.copyItem(at:l,to:root.appendingPathComponent(name + ".json")) }
            if let c = p.cover { try? fm.copyItem(at:c,to:root.appendingPathComponent(name + ".jpg")) }
        }
        if lost == pieces.count { throw CocoaError(.fileWriteUnknown) }
        return (root,lost)
    }
}

struct MusicBackupCard:View {
    @ObservedObject private var mine = MyMusic.shared
    @AppStorage(MusicBackup.key) private var on = false
    @AppStorage("brewBackupCopied") private var copied = 0.0
    @State private var working = false
    @State private var folder:URL?
    @State private var problem = ""
    var body:some View {
        if mine.count > 0 {
            VStack(alignment:.leading,spacing:12) {
                Text("Backup of your songs").font(.brew(16,"ExtraBold"))
                Text(on ? "Your songs are part of this iPhone's own backup." : copied > 0 ? "Your songs aren't in iCloud backups. You saved a copy on \(Date(timeIntervalSince1970:copied).formatted(date:.abbreviated,time:.omitted))." : "Your songs are only on this iPhone. If it gets lost, they are gone.")
                    .font(.brew(13)).foregroundStyle(on || copied > 0 ? Color.latte : Color.pale)
                Toggle(isOn:$on) { VStack(alignment:.leading,spacing:3) { Text("Back up with my iPhone"); Text("Adds \(ByteCountFormatter.string(fromByteCount:mine.bytes,countStyle:.file)) to your iCloud backup. Free iCloud has 5 GB.").font(.brew(12.5)).foregroundStyle(Color.latte) } }
                    .onChange(of:on) { MusicBackup.apply(); Haptics.tap() }
                Button { Task { await save() } } label: {
                    HStack { if working { ProgressView().tint(Color.cream) } else { Image(systemName:"square.and.arrow.down.on.square") }; Text("Save a copy of all songs") }
                        .font(.brew(15,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,12).background(Color.cream.opacity(0.1),in:Capsule())
                }.buttonStyle(BrewPress()).disabled(working)
                Text("Choose iCloud Drive, a USB stick or any folder in Files. Lyrics and covers go along. To bring them back, add that folder in Brew.").font(.brew(12.5)).foregroundStyle(Color.latte)
                if !problem.isEmpty { Text(problem).font(.brew(13)).foregroundStyle(Color.rose) }
            }
            .padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            .sheet(item:$folder) { url in FolderSaver(url:url) { done in if done { copied = Date().timeIntervalSince1970; Haptics.success() }; try? FileManager.default.removeItem(at:url); folder = nil }.ignoresSafeArea() }
        }
    }
    @MainActor private func save() async {
        working = true; problem = ""; defer { working = false }
        let pieces = mine.saved.items.compactMap { i -> MusicBackup.Piece? in
            guard let f = mine.file(i.id) else { return nil }
            let l = BrewFiles.lyricsFile(i.id)
            return MusicBackup.Piece(file:f,name:i.artist.isEmpty ? i.title : i.artist + " - " + i.title,lyrics:FileManager.default.fileExists(atPath:l.path) ? l : nil,cover:i.cover.flatMap { BrewFiles.coverURL($0,large:true) })
        }
        guard !pieces.isEmpty else { problem = L("No songs on this iPhone yet"); return }
        do { let r = try await Task.detached(priority:.userInitiated) { try MusicBackup.pack(pieces) }.value; folder = r.0; if r.1 > 0 { problem = String(format:L("%lld songs couldn't be copied."),r.1) } } catch { problem = error.localizedDescription }
    }
}
private struct FolderSaver:UIViewControllerRepresentable {
    let url:URL; let end:(Bool) -> Void
    func makeCoordinator() -> Pick { Pick(end) }
    func makeUIViewController(context:Context) -> UIDocumentPickerViewController { let v = UIDocumentPickerViewController(forExporting:[url],asCopy:true); v.delegate = context.coordinator; return v }
    func updateUIViewController(_ v:UIDocumentPickerViewController,context:Context) { }
    final class Pick:NSObject,UIDocumentPickerDelegate {
        let end:(Bool) -> Void; init(_ e:@escaping (Bool) -> Void) { end = e }
        func documentPicker(_ c:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]) { end(!urls.isEmpty) }
        func documentPickerWasCancelled(_ c:UIDocumentPickerViewController) { end(false) }
    }
}
