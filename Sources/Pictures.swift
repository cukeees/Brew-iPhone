import SwiftUI
import PhotosUI
import UIKit

/// (build 32) Pictures you pick on the iPhone for a playlist or an artist.
/// They're kept on this iPhone ("pic_…" keys, found by BrewFiles.coverURL). A playlist in your Brew account also gets
/// the picture on cukees.com, so the PC shows it too; the owner's artist pictures go to the server as well.
@MainActor final class PhonePictures: ObservableObject {
    static let shared = PhonePictures()
    @Published private(set) var map:[String:String]
    nonisolated static var folder:URL { PicturePaths.folder }
    private init() { map = UserDefaults.standard.dictionary(forKey:PicturePaths.storeKey) as? [String:String] ?? [:] }
    /// A square picture: 1000 px and a 400 px thumbnail, like the covers on the PC.
    static func squares(_ data:Data) -> (full:Data,thumb:Data)? {
        guard let img = UIImage(data:data) else { return nil }
        func square(_ side:CGFloat) -> Data? {
            let s = min(img.size.width,img.size.height)
            guard s > 0 else { return nil }
            let scale = side / s
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            return UIGraphicsImageRenderer(size:CGSize(width:side,height:side),format:f).image { _ in
                img.draw(in:CGRect(x:(side - img.size.width * scale) / 2,y:(side - img.size.height * scale) / 2,width:img.size.width * scale,height:img.size.height * scale))
            }.jpegData(compressionQuality:0.86)
        }
        let side = min(1000,max(400,min(img.size.width,img.size.height)))
        guard let full = square(side), let thumb = square(400) else { return nil }
        return (full,thumb)
    }
    @discardableResult func set(_ card:String,data:Data) -> (key:String,full:Data,thumb:Data)? {
        guard let sq = PhonePictures.squares(data) else { return nil }
        let key = "pic_" + UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(20).lowercased()
        do {
            try sq.full.write(to:PhonePictures.folder.appendingPathComponent(key + ".jpg"),options:.atomic)
            try sq.thumb.write(to:PhonePictures.folder.appendingPathComponent(key + ".t.jpg"),options:.atomic)
        } catch { return nil }
        drop(card)
        map[card] = key; save()
        return (key,sq.full,sq.thumb)
    }
    func remove(_ card:String) { drop(card); map[card] = nil; save() }
    private func drop(_ card:String) {
        guard let old = map[card] else { return }
        for s in [".jpg",".t.jpg"] { try? FileManager.default.removeItem(at:PhonePictures.folder.appendingPathComponent(old + s)) }
    }
    private func save() { UserDefaults.standard.set(map,forKey:PicturePaths.storeKey) }
}

extension Song {
    /// A song-shaped holder for a picture, for a playlist that has a picture but no songs yet.
    static func picture(_ key:String,title:String) -> Song {
        Song(id:"pic:" + key,akey:"",cover:key,m:Meta(title:title,artist:"",album:nil,lyricsOffset:nil),addedAt:nil,updated:nil,video:nil,hasLyrics:false)
    }
}

extension Player {
    /// Puts a new picture on a playlist ("mix:<id>") or an artist ("artist:<key>").
    func setPicture(_ card:String,name:String,data:Data) async {
        guard let saved = PhonePictures.shared.set(card,data:data) else { note("That picture couldn't be read."); return }
        refreshPictures()
        Haptics.tap()
        guard !preview, !guest, !sample else { return }
        // On cukees.com too, so the PC and the website show it
        if card.hasPrefix("mix:"), !own {
            let id = String(card.dropFirst(4))
            let cid = String(saved.key.dropFirst(4))
            do {
                try await API.put("/api/up/c/" + cid,saved.full,type:"image/jpeg")
                try await API.put("/api/up/c/" + cid + ".t",saved.thumb,type:"image/jpeg")
                _ = try await API.call("/api/playlists/" + id,["cover":cid],method:"PUT")
                if let i = mixes.firstIndex(where:{ $0.id == id }) { var m = mixes[i]; m.cover = cid; m.coverId = nil; mixes[i] = m }
            } catch { note("The picture is on this iPhone. It couldn't reach cukees.com: " + error.localizedDescription) }
        } else if card.hasPrefix("artist:"), owner, !own {
            let key = String(card.dropFirst(7))
            let cid = String(saved.key.dropFirst(4))
            do {
                try await API.put("/api/up/c/" + cid,saved.full,type:"image/jpeg")
                try await API.put("/api/up/c/" + cid + ".t",saved.thumb,type:"image/jpeg")
                _ = try await API.call("/api/artists/" + (key.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? key),["merge":true,"data":["id":key,"name":name,"avatarId":cid]],method:"PUT")
            } catch { note("The picture is on this iPhone. It couldn't reach cukees.com: " + error.localizedDescription) }
        }
    }
    func removePicture(_ card:String) {
        PhonePictures.shared.remove(card)
        refreshPictures()
    }
}

extension API {
    static func put(_ path:String,_ data:Data,type:String) async throws {
        var req = URLRequest(url:URL(string:path,relativeTo:root)!.absoluteURL)
        req.httpMethod = "PUT"
        req.setValue("1",forHTTPHeaderField:"X-Brew")
        req.setValue(type,forHTTPHeaderField:"Content-Type")
        let (body,res) = try await URLSession.shared.upload(for:req,from:data)
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let said = (try? JSONSerialization.jsonObject(with:body) as? [String:Any])?["error"] as? String
            throw NSError(domain:"Brew",code:status,userInfo:[NSLocalizedDescriptionKey:said ?? "HTTP \(status)"])
        }
    }
}

/// The picture button on a playlist or artist page.
struct PictureButton:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var pics = PhonePictures.shared
    let card:String, name:String
    @State private var item:PhotosPickerItem?
    @State private var picking = false
    var body:some View {
        Menu {
            Button(pics.map[card] == nil ? "Choose a picture" : "Change picture",systemImage:"photo") { picking = true }
            if pics.map[card] != nil { Button("Remove picture",systemImage:"trash",role:.destructive) { p.removePicture(card) } }
        } label: { Image(systemName:"photo.badge.plus").font(.system(size:17,weight:.semibold)).frame(width:44,height:44).contentShape(Rectangle()) }
            .accessibilityLabel("Picture")
            .photosPicker(isPresented:$picking,selection:$item,matching:.images)
            .onChange(of:item) { _, new in
                guard let new else { return }
                Task {
                    if let data = try? await new.loadTransferable(type:Data.self) { await p.setPicture(card,name:name,data:data) }
                    item = nil
                }
            }
    }
}

/// (build 32) Making a playlist: a name and, if you like, a picture.
struct NewPlaylistSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    var including:[String] = []
    var done:((Mix) -> Void)? = nil
    @State private var name = ""
    @State private var item:PhotosPickerItem?
    @State private var picture:Data?
    @State private var saving = false
    @FocusState private var focused:Bool
    var body:some View {
        VStack(spacing:20) {
            Capsule().fill(Color.cream.opacity(0.2)).frame(width:38,height:5).padding(.top,10)
            Text("New playlist").font(.custom("BagelFatOne-Regular",size:28)).foregroundStyle(Color.rose)
            PhotosPicker(selection:$item,matching:.images) {
                ZStack {
                    RoundedRectangle(cornerRadius:18,style:.continuous).fill(Color.mocha)
                    if let picture, let img = UIImage(data:picture) {
                        Image(uiImage:img).resizable().scaledToFill()
                    } else {
                        VStack(spacing:8) {
                            Image(systemName:"photo.badge.plus").font(.system(size:30,weight:.semibold))
                            Text("Add a picture").font(.brew(13,"Bold"))
                        }.foregroundStyle(Color.latte)
                    }
                }
                .frame(width:150,height:150).clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
                .shadow(color:Color.rose.opacity(0.2),radius:16,y:6)
            }
            .onChange(of:item) { _, new in Task { picture = try? await new?.loadTransferable(type:Data.self) } }
            TextField("Playlist name",text:$name)
                .font(.brew(19,"Bold")).multilineTextAlignment(.center)
                .padding(.vertical,12).padding(.horizontal,16)
                .background(Color.mocha,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                .focused($focused).submitLabel(.done).onSubmit(create)
            if !including.isEmpty { Text(including.count == 1 ? "With this song in it" : "With \(including.count) songs in it").font(.brew(13)).foregroundStyle(Color.latte) }
            Button(action:create) {
                Text(saving ? "Making it…" : "Create").font(.brew(16,"ExtraBold")).foregroundStyle(Color.ink)
                    .frame(maxWidth:.infinity).padding(.vertical,14).background(Color.rose,in:Capsule())
            }.buttonStyle(BrewPress())
            .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || saving)
            .opacity(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? 0.5 : 1)
            Spacer(minLength:0)
        }
        .padding(.horizontal,24)
        .foregroundStyle(Color.cream)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(Color.roast.ignoresSafeArea())
        .presentationDetents([.medium,.large])
        .onAppear { focused = true }
    }
    private func create() {
        let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty, !saving else { return }
        saving = true
        Task {
            if let mix = await p.createPlaylist(title,including:including) {
                if let picture { await p.setPicture("mix:" + mix.id,name:title,data:picture) }
                p.note("Playlist \u{201C}\(title)\u{201D} made")
                done?(mix)
                dismiss()
            }
            saving = false
        }
    }
}

/// (build 32) Renaming a playlist.
struct RenamePlaylistSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    let id:String
    @State var name:String
    var body:some View {
        VStack(spacing:18) {
            Capsule().fill(Color.cream.opacity(0.2)).frame(width:38,height:5).padding(.top,10)
            Text("Rename playlist").font(.brew(20,"ExtraBold"))
            TextField("Playlist name",text:$name).font(.brew(18,"Bold")).multilineTextAlignment(.center)
                .padding(12).background(Color.mocha,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                .submitLabel(.done).onSubmit(save)
            Button(action:save) {
                Text("Save").font(.brew(16,"ExtraBold")).foregroundStyle(Color.ink).frame(maxWidth:.infinity).padding(.vertical,14).background(Color.rose,in:Capsule())
            }.buttonStyle(BrewPress()).disabled(name.trimmingCharacters(in:.whitespaces).isEmpty)
            Spacer(minLength:0)
        }
        .padding(.horizontal,24).foregroundStyle(Color.cream)
        .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.roast.ignoresSafeArea())
        .presentationDetents([.height(260)])
    }
    private func save() {
        let n = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        Task { await p.editPlaylist(id,name:n); dismiss() }
    }
}
