import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import CoreTransferable
import AVFoundation

// 6.0 — your account (username, password, closing it) and, for free accounts, your own music files.

extension Player {
    func changePassword(old:String,new:String) async throws {
        _ = try await API.call("/api/me/password",["old":old,"password":new])
    }
    // Apple asks apps with sign-up to let people delete their account from inside the app.
    func deleteAccount(password:String) async throws {
        _ = try await API.call("/api/me",["password":password],method:"DELETE")
        if own { MyMusic.shared.removeAll(); Downloads.shared.removeCloud() }
        reset()
    }
    func removeOwn(_ ids:Set<String>) {
        MyMusic.shared.remove(ids)
        applyOwn()
    }
}

struct AccountSettings:View {
    @EnvironmentObject var p:Player
    @State private var sheet:Sheet?
    private enum Sheet:String,Identifiable { case password, delete; var id:String { rawValue } }
    var body:some View {
        if !p.visitor && !p.owner && !p.preview {
            VStack(alignment:.leading,spacing:14) {
                Text("Account").font(.brew(20,"ExtraBold"))
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Image(systemName:"person.crop.circle").font(.system(size:22)).foregroundStyle(Color.rose)
                        VStack(alignment:.leading,spacing:2) {
                            Text(p.username.map { "@" + $0 } ?? p.name).font(.brew(16,"Bold"))
                            Text(p.own ? "Free account · your own music" : "Member of cookie's library").font(.brew(13)).foregroundStyle(Color.latte)
                        }
                    }
                    Link("Privacy policy",destination:API.root.appendingPathComponent("privacy"))
                    Link("Help & support",destination:API.root.appendingPathComponent("support"))
                    Link("Report a problem or ask for a feature (Discord)",destination:URL(string:"https://discord.gg/cukees")!)
                    Button { sheet = .password } label: { Label("Change password",systemImage:"key") }
                    Button(role:.destructive) { sheet = .delete } label: { Label("Delete account",systemImage:"person.crop.circle.badge.xmark") }
                    Text("Your username can only be changed by cookie.").font(.brew(13)).foregroundStyle(Color.latte)
                }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
            }
            .sheet(item:$sheet) { which in
                Group {
                    switch which {
                    case .password: PasswordSheet()
                    case .delete: DeleteAccountSheet()
                    }
                }.environmentObject(p)
            }
        }
    }
}

private struct PasswordSheet:View {
    @EnvironmentObject var p:Player
    @Environment(\.dismiss) private var dismiss
    @State private var old = ""
    @State private var new = ""
    @State private var again = ""
    @State private var busy = false
    @State private var problem:String?
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Current password",text:$old).textContentType(.password)
                    SecureField("New password",text:$new).textContentType(.newPassword)
                    SecureField("New password again",text:$again).textContentType(.newPassword)
                } footer: { Text("8 to 128 characters. Don't reuse a password from another site.") }
                if let problem { Text(problem).foregroundStyle(Color.rose) }
            }
            .scrollContentBackground(.hidden).background(Color.roast)
            .navigationTitle("Change password").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(busy ? "Saving…" : "Save") { save() }.disabled(busy || old.isEmpty || new.isEmpty)
                }
            }
        }.tint(.rose).presentationDetents([.medium,.large])
    }
    func save() {
        guard new == again else { problem = "The two new passwords aren't the same."; return }
        busy = true; problem = nil
        Task {
            do { try await p.changePassword(old:old,new:new); Haptics.success(); p.note("Password changed"); dismiss() }
            catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

private struct DeleteAccountSheet:View {
    @EnvironmentObject var p:Player
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var sure = false
    @State private var busy = false
    @State private var problem:String?
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Text("This closes your Brew account for good: your username, likes, plays, playlists and synced lyrics are deleted from cukees.com.")
                    if p.own { Text("The music Brew copied onto this iPhone is removed too. The originals in the Files app are not touched.") }
                    if p.hasCloud { Text("The songs in your cloud are deleted as well, and a running subscription is cancelled.") }
                    SecureField("Your password",text:$password).textContentType(.password)
                }
                if let problem { Text(problem).foregroundStyle(Color.rose) }
                Section {
                    Button(busy ? "Deleting…" : "Delete my account",role:.destructive) { sure = true }
                        .disabled(password.isEmpty || busy)
                }
            }
            .scrollContentBackground(.hidden).background(Color.roast)
            .navigationTitle("Delete account").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Delete your Brew account? This can't be undone.",isPresented:$sure,titleVisibility:.visible) {
                Button("Delete account",role:.destructive) { delete() }
            }
        }.tint(.rose).presentationDetents([.medium,.large])
    }
    func delete() {
        busy = true; problem = nil
        Task {
            do { try await p.deleteAccount(password:password); dismiss() }
            catch { problem = error.localizedDescription }   // a wrong password must not sign you out
            busy = false
        }
    }
}

// Free accounts: the music files on this iPhone. Used in Settings, the Add tab and an empty Home.
struct MyMusicPanel:View {
    @EnvironmentObject var p:Player
    @ObservedObject private var mine = MyMusic.shared
    var big = false
    @State private var picking = false
    @State private var photo:PhotosPickerItem?
    @ObservedObject private var links = SongLinks.shared
    @State private var confirm = false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            if big {
                VStack(spacing:10) {
                    BrewArt.image("cup").resizable().scaledToFit().frame(width:96)
                    Text(mine.count == 0 ? "Add your music" : "Your music").font(.brew(24,"ExtraBold"))
                    Text("Add songs or folders, then choose a song for each video, cover or lyric file.")
                        .font(.brew(14)).foregroundStyle(Color.latte).multilineTextAlignment(.center)
                }.frame(maxWidth:.infinity).padding(.top,big ? 18 : 0)
            } else {
                Text("Your music").font(.brew(20,"ExtraBold"))
            }
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    VStack(alignment:.leading,spacing:3) {
                        Text("\(mine.count) \(mine.count == 1 ? "song" : "songs") on this iPhone")
                        Text(ByteCountFormatter.string(fromByteCount:mine.bytes,countStyle:.file)).font(.brew(13)).foregroundStyle(Color.latte)
                        // (build 40) say where the music is: people asked where their songs went after copying them over
                        Text("Songs you add from now on are in the Files app: On My iPhone → Brew → Brew Music. Songs added earlier are kept inside Brew. Both count toward Brew's size in iPhone Settings → General → iPhone Storage and aren't in iCloud backups; deleting Brew removes them, so keep your originals. Deleting a file in Brew Music removes the song from Brew.")
                            .font(.brew(12)).foregroundStyle(Color.latte).fixedSize(horizontal:false,vertical:true).padding(.top,2)
                    }
                    Spacer()
                    if mine.working { ProgressView().tint(Color.rose) }
                }
                if !mine.importing.isEmpty { Text(mine.importing).font(.brew(13,"Bold")).foregroundStyle(Color.rose) }
                Button { picking = true } label: {
                    Label("Add files",systemImage:"folder.badge.plus").font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,12)
                        .background(Color.rose,in:Capsule()).foregroundStyle(Color.roast).contentShape(Capsule())
                }.buttonStyle(BrewPress()).disabled(links.busy || !mine.importing.isEmpty) // (build 35) the whole pill takes the tap; not greyed out during a sync
                Text("Songs & folders  ·  JSON & LRC lyrics  ·  MP4 & MOV videos  ·  Cover images")
                    .font(.brew(13,"Bold")).foregroundStyle(Color.latte).fixedSize(horizontal:false,vertical:true)
                PhotosPicker(selection:$photo,matching:.any(of:[.videos,.images]),preferredItemEncoding:.current) {
                    Label("Choose from Photos",systemImage:"photo.on.rectangle")
                        .font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,12)
                        .overlay(Capsule().stroke(Color.rose,lineWidth:2)).foregroundStyle(Color.rose)
                }
                .disabled(links.busy || mine.count == 0)
                .onChange(of:photo) { _, item in
                    guard let item else { return }
                    photo = nil
                    links.pick(item,player:p)
                }
                Text(mine.count == 0 ? "Add a local song first to link a video or cover." : "Use a video as a music video or a photo as cover art. Both stay on this iPhone.")
                    .font(.brew(13)).foregroundStyle(Color.latte)
                if links.busy { ProgressView("Preparing files…").tint(Color.rose) }
                // (6.3) like foobar2000: the computer sends straight to this iPhone over Wi-Fi
                Button { p.wifiOpen = true } label: { // (build 39) opened from the top of the app: this panel disappears when the first song arrives
                    Label("Copy from computer over Wi-Fi",systemImage:"wifi").font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding(.vertical,12)
                        .overlay(Capsule().stroke(Color.rose,lineWidth:2)).foregroundStyle(Color.rose).contentShape(Capsule())
                }.buttonStyle(BrewPress())
                Text("With a cable: Apple Devices (Windows) or Finder (Mac) → your iPhone → Files → Brew. Or drop music into Files → On My iPhone → Brew. Brew adds it the next time it opens.")
                    .font(.brew(13)).foregroundStyle(Color.latte)
                HStack {
                    Image(systemName:mine.problem == nil ? "checkmark.icloud" : "exclamationmark.icloud").foregroundStyle(mine.problem == nil ? Color.latte : Color.rose)
                    Text(syncText).font(.brew(13)).foregroundStyle(Color.latte)
                    Spacer()
                    Button("Sync now") { Task { if await mine.sync(force:true) { p.applyOwn() }; p.note(mine.problem ?? "Synced") } }
                        .font(.brew(14,"Bold")).disabled(mine.working)
                }
                Text("Your files stay on your devices. The one exception is a listening session you host: the songs you play are copied to the people in it and deleted when it ends. Likes, plays, playlists and lyric files sync with your account, so the same song on your PC and here shares them. To have a song on both, add the file on both.")
                    .font(.brew(13)).foregroundStyle(Color.latte)
                if !big && mine.count > 0 {
                    Button("Remove all music from this iPhone",role:.destructive) { confirm = true }
                        .confirmationDialog("Remove all \(mine.count) songs from Brew on this iPhone?",isPresented:$confirm,titleVisibility:.visible) {
                            Button("Remove all",role:.destructive) { mine.removeAll(); p.applyOwn() }
                        } message: { Text("Only Brew's copies are removed. Your originals in the Files app stay where they are, and your likes and playlists stay in your account.") }
                }
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
        }
        .fileImporter(isPresented:$picking,allowedContentTypes:MyMusic.pickerTypes,allowsMultipleSelection:true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            links.files(urls,player:p)
        }
    }
    private var syncText:String {
        if let problem = mine.problem { return problem }
        guard let at = mine.syncedAt else { return "Syncs your likes, playlists and lyrics" }
        return "Synced " + at.formatted(.relative(presentation:.named))
    }
}

// The Photos provider owns the received file only during the import callback.
private struct PickedMovie: Transferable {
    let url:URL
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.movie) { received in
            let ext = received.file.pathExtension.lowercased()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(["mp4","m4v"].contains(ext) ? ext : "mov")
            try FileManager.default.copyItem(at:received.file,to:url)
            return PickedMovie(url:url)
        }
    }
}

private final class SongExtra: Identifiable {
    enum Kind:String { case cover = "cover", video = "video", lyrics = "lyrics" }
    let id = UUID()
    let url:URL, kind:Kind, owner:Int
    let temporary:Bool, scoped:Bool
    init(_ url:URL,_ kind:Kind,_ owner:Int,temporary:Bool = false) {
        self.url = url
        self.kind = kind
        self.owner = owner
        self.temporary = temporary
        scoped = !temporary && url.startAccessingSecurityScopedResource()
    }
    deinit {
        if scoped { url.stopAccessingSecurityScopedResource() }
        if temporary { try? FileManager.default.removeItem(at:url) }
    }
    var label:String { temporary ? (kind == .cover ? "Photo from your library" : "Video from your library") : url.lastPathComponent }
}

@MainActor final class SongLinks:ObservableObject {
    static let shared = SongLinks()
    @Published private(set) var busy = false
    @Published fileprivate var pending = [SongExtra]()
    func pick(_ item:PhotosPickerItem,player p:Player,direct:String? = nil) {
        guard !busy, let owner = p.accountID else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let extra:SongExtra
                if direct != nil || item.supportedContentTypes.contains(where:{ $0.conforms(to:.movie) }) {
                    guard let movie = try await item.loadTransferable(type:PickedMovie.self) else { throw CocoaError(.fileReadCorruptFile) }
                    extra = SongExtra(movie.url,.video,owner,temporary:true)
                } else {
                    guard let data = try await item.loadTransferable(type:Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try await Task.detached { try data.write(to:url,options:.atomic) }.value
                    extra = SongExtra(url,.cover,owner,temporary:true)
                }
                guard owner == p.accountID else { return }
                if let direct { try await link(extra,to:direct,player:p) }
                else { pending = [extra] }
            } catch { p.note("Couldn't open that photo or video. Check iCloud and free space.") }
        }
    }

    func files(_ urls:[URL],player p:Player) {
        guard !busy, let owner = p.accountID else { return }
        busy = true
        Task {
            defer { busy = false }
            var ordinary = [URL](), extras = [SongExtra]()
            for url in urls {
                let ext = url.pathExtension.lowercased()
                if url.hasDirectoryPath { ordinary.append(url) }
                else if ext == "json" { extras.append(SongExtra(url,.lyrics,owner)) }
                else if ["mov","mp4","m4v"].contains(ext) {
                    let movie = SongExtra(url,.video,owner)
                    // Audio-only MPEG-4 files still belong in the music library.
                    if ext == "mp4", let tracks = try? await AVURLAsset(url:url).loadTracks(withMediaType:.video), tracks.isEmpty {
                        ordinary.append(url)
                    } else { extras.append(movie) }
                } else if UTType(filenameExtension:ext)?.conforms(to:.image) == true {
                    extras.append(SongExtra(url,.cover,owner))
                } else { ordinary.append(url) }
            }
            guard owner == p.accountID else { return }
            let mine = MyMusic.shared
            if !ordinary.isEmpty {
                let r = await mine.add(ordinary)
                guard owner == p.accountID else { return }
                p.applyOwn()
                var parts = [String]()
                if r.added > 0 { parts.append("Added \(r.added) \(r.added == 1 ? "song" : "songs")") }
                if r.lyrics > 0 { parts.append("\(r.lyrics) lyric \(r.lyrics == 1 ? "file" : "files")") }
                if r.same > 0 { parts.append("\(r.same) already here") }
                if r.failed > 0 { parts.append("\(r.failed) couldn't play") }
                p.note(parts.isEmpty ? "Nothing new to add" : parts.joined(separator:" · "))
                if r.added > 0 { Haptics.success() }
            }
            guard !extras.isEmpty else { return }
            guard mine.count > 0 else { p.note("Add a local song first, then select the file again."); return }
            pending = extras
        }
    }

    fileprivate func link(_ extra:SongExtra,to id:String,player p:Player) async throws {
        guard extra.owner == p.accountID else { throw CancellationError() }
        if extra.kind == .video {
            try await PhoneVideos.shared.link(extra.url,id,extra.owner)
            UserDefaults.standard.set(true,forKey:"brewVideo")
        } else {
            try await MyMusic.shared.linkExtra(extra.url,to:id,owner:extra.owner,cover:extra.kind == .cover)
            p.applyOwn()
        }
        Haptics.success()
        p.note("Linked \(extra.kind.rawValue) to \(p.catalog.lookup[id]?.title ?? "song")")
    }
}

// The empty Home panel disappears when the first audio file in a mixed selection arrives.
struct SongLinkPresenter:ViewModifier {
    @EnvironmentObject private var p:Player
    @ObservedObject private var links = SongLinks.shared
    func body(content:Content) -> some View {
        content.sheet(isPresented:Binding(get:{ !links.pending.isEmpty },set:{ if !$0 { links.pending = [] } })) {
            SongLinkSheet().environmentObject(p).presentationDetents([.medium,.large])
                .presentationDragIndicator(.visible).presentationBackground(Color.roast)
        }
    }
}

private struct SongLinkSheet:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var links = SongLinks.shared
    @ObservedObject private var mine = MyMusic.shared
    @State private var query = ""
    @State private var saving = false
    @State private var replacing:MyMusic.Item?
    @State private var failure:String?
    @FocusState private var focused:Bool

    private var matches:[MyMusic.Item] {
        let words = query.split(whereSeparator:{ $0.isWhitespace }).map { BrewFiles.nrm(String($0)) }.filter { !$0.isEmpty }
        if words.isEmpty { return mine.saved.items }
        return mine.saved.items.filter { item in
            let text = BrewFiles.nrm([item.title,item.artist,item.album,item.origin].joined(separator:" "))
            return words.allSatisfy { text.contains($0) }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if let extra = links.pending.first {
                HStack {
                    Text("Link \(extra.kind.rawValue) to a song").font(.brew(20,"ExtraBold"))
                    Spacer()
                    Button("Cancel") { links.pending = [] }
                }
                HStack {
                    Text(extra.label).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if links.pending.count > 1 { Button("Skip (\(links.pending.count) left)") { advance() } }
                }.font(.brew(13)).foregroundStyle(Color.latte)
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField("Song, artist or filename",text:$query).focused($focused).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName:"xmark.circle.fill") }.accessibilityLabel("Clear search") }
                }.padding(12).background(Color.mocha,in:RoundedRectangle(cornerRadius:14))
                if saving { ProgressView("Linking…") }
                if let failure { Text(failure).font(.brew(14)).foregroundStyle(Color.rose) }
                let results = matches
                ScrollView {
                    LazyVStack(spacing:4) {
                        if results.isEmpty { Text("No local songs found").foregroundStyle(Color.latte).padding() }
                        ForEach(results,id:\.id) { item in
                            Button { choose(item,extra) } label: {
                                HStack(spacing:12) {
                                    Cover(song:p.catalog.lookup[item.id],radius:8).frame(width:46,height:46)
                                    VStack(alignment:.leading,spacing:2) {
                                        Text(item.title).font(.brew(16,"Bold")).lineLimit(1)
                                        Text(item.artist + (item.album.isEmpty ? "" : " · " + item.album)).lineLimit(1)
                                        Text(item.origin).lineLimit(1).truncationMode(.middle)
                                    }.font(.brew(12)).foregroundStyle(Color.cream)
                                    Spacer()
                                    Image(systemName:"link").foregroundStyle(Color.rose)
                                }.padding(.vertical,6).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.scrollDismissesKeyboard(.interactively)
            }
        }.onChange(of:p.accountID) { _, _ in links.pending = [] }
        .padding(.horizontal,18).padding(.top,26).foregroundStyle(Color.cream).tint(Color.rose)
        .disabled(saving).interactiveDismissDisabled(saving)
        .alert("Replace existing \(links.pending.first?.kind.rawValue ?? "link")?",isPresented:Binding(get:{ replacing != nil },set:{ if !$0 { replacing = nil } }),presenting:replacing) { item in
            Button("Replace") { if let extra = links.pending.first { save(item,extra) } }
            Button("Cancel",role:.cancel) {}
        } message: { item in Text("\(item.title) · \(item.artist)\n\(item.origin)") }
    }
    private func choose(_ item:MyMusic.Item,_ extra:SongExtra) {
        focused = false
        let exists:Bool
        switch extra.kind {
        case .video: exists = PhoneVideos.shared.url(item.id,extra.owner) != nil
        case .lyrics: exists = item.lyrics
        case .cover: exists = item.cover != nil
        }
        if exists { replacing = item } else { save(item,extra) }
    }
    private func save(_ item:MyMusic.Item,_ extra:SongExtra) {
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                try await links.link(extra,to:item.id,player:p)
                advance()
            } catch {
                failure = extra.kind == .lyrics ? "Check that the JSON contains timed lyrics and is under 8 MB." : "Couldn't link this file. Check the format and free space."
            }
        }
    }
    private func advance() {
        query = ""
        failure = nil
        if !links.pending.isEmpty { links.pending.removeFirst() }
    }
}
