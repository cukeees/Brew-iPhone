import SwiftUI
import PhotosUI
import ImageIO

/// (1.2) A profile picture that moves (GIF): only on the big picture at the top of a profile, and still when the iPhone is set to
/// less motion. Lists keep showing its first picture.
struct MovingFace:UIViewRepresentable {
    let url:URL
    final class Host:UIImageView { var url:URL?; override var intrinsicContentSize:CGSize { CGSize(width:UIView.noIntrinsicMetric,height:UIView.noIntrinsicMetric) } }
    func makeUIView(context:Context) -> Host { let v = Host(); v.contentMode = .scaleAspectFill; v.clipsToBounds = true; return v }
    func updateUIView(_ v:Host,context:Context) {
        guard v.url != url else { return }
        v.url = url; v.image = nil
        Task { @MainActor in
            guard let (data,_) = try? await URLSession.shared.data(from:url), data.starts(with:[0x47,0x49,0x46,0x38]) else { return }
            let made = await Task.detached(priority:.utility) { MovingFace.image(data) }.value
            if v.url == url { v.image = made }
        }
    }
    nonisolated static func image(_ data:Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
        let count = CGImageSourceGetCount(src); guard count > 1 else { return nil }
        let step = max(1,Int((Double(count) / 90).rounded(.up)))   // at most 90 pictures of 260 points, so it stays light
        var frames = [UIImage](), time = 0.0
        for i in 0..<count {
            let info = (CGImageSourceCopyPropertiesAtIndex(src,i,nil) as? [CFString:Any])?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
            let d = info?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? info?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            time += d < 0.02 ? 0.1 : d
            if i % step == 0, let cg = CGImageSourceCreateThumbnailAtIndex(src,i,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:260] as CFDictionary) { frames.append(UIImage(cgImage:cg)) }
        }
        return UIImage.animatedImage(with:frames,duration:time)
    }
}

/// Your own pictures on your profile: the round one and the banner. They go up at once.
struct ProfilePictures:View {
    let me:SocialData.Me
    let banner:String
    let useBanner:() -> Void
    let changed:() async -> Void
    @State private var face:PhotosPickerItem?
    @State private var wide:PhotosPickerItem?
    @State private var busy = false
    @State private var note = ""
    private var hasFace:Bool { (me.av ?? 0) > 0 }
    private var hasBanner:Bool { (me.bn ?? 0) > 0 }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Your pictures").font(.brew(16,"ExtraBold"))
            HStack(spacing:10) {
                PhotosPicker(selection:$face,matching:.images,preferredItemEncoding:.current) { chip("Profile picture","person.crop.circle.badge.plus",on:true) }
                PhotosPicker(selection:$wide,matching:.images) { chip("Banner","photo.badge.plus",on:true) }
            }
            if hasFace || hasBanner {
                HStack(spacing:10) {
                    if hasFace { Button { off("/api/social/avatar") } label: { chip("Remove picture","xmark",on:false) } }
                    if hasBanner && banner != "photo" { Button(action:useBanner) { chip("Use my banner","photo",on:false) } }
                    if hasBanner { Button { off("/api/social/banner") } label: { chip("Remove banner","xmark",on:false) } }
                }
            }
            if busy { ProgressView() }
            if !note.isEmpty { Text(verbatim:note).font(.brew(13)).foregroundStyle(Color.pale) }
        }.buttonStyle(BrewPress()).disabled(busy)
        .onChange(of:face) { if let face { self.face = nil; send(face,wide:false) } }
        .onChange(of:wide) { if let wide { self.wide = nil; send(wide,wide:true) } }
    }
    private func chip(_ t:LocalizedStringKey,_ icon:String,on:Bool) -> some View {
        Label(t,systemImage:icon).font(.brew(13.5,"ExtraBold")).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(on ? Color.rose : Color.cream).padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:46).background(on ? Color.rose.opacity(0.16) : Color.cream.opacity(0.08),in:Capsule()).contentShape(Capsule())
    }
    private func send(_ item:PhotosPickerItem,wide:Bool) {
        busy = true; note = ""
        Task { @MainActor in
            defer { busy = false }
            guard let raw = try? await item.loadTransferable(type:Data.self) else { note = L("That picture didn't work."); return }
            let gif = !wide && raw.starts(with:[0x47,0x49,0x46,0x38]) && (me.plus == true || me.offer != true)
            if gif && raw.count > 2_000_000 { note = L("That GIF is too big (2 MB at most)."); return }
            let made:Data? = gif ? raw : await Task.detached(priority:.userInitiated) { LyricFix.filled(raw,wide ? CGSize(width:1600,height:520) : CGSize(width:256,height:256),most:wide ? 420_000 : 190_000) }.value
            guard let small = made else { note = L("That picture didn't work."); return }
            do { _ = try await API.send(wide ? "/api/social/banner" : "/api/social/avatar",small,gif ? "image/gif" : "image/jpeg"); Haptics.success(); await changed(); if wide { useBanner() } } catch { note = error.localizedDescription }
        }
    }
    private func off(_ path:String) {
        busy = true; note = ""
        Task { @MainActor in defer { busy = false }; do { _ = try await API.call(path,method:"DELETE"); await changed() } catch { note = error.localizedDescription } }
    }
}

/// The songs pinned to your profile.
struct ProfilePins:View {
    @EnvironmentObject private var p:Player
    @Binding var pins:[SocialData.Pin]
    let most:Int
    @State private var q = ""
    var body:some View {
        ForEach(Array(pins.enumerated()),id:\.offset) { i,x in
            HStack { text(x.title,x.artist); Spacer(); Button("Unpin") { pins.remove(at:i) }.font(.brew(13,"Bold")).foregroundStyle(Color.rose) }.padding(10).background(Color.mocha,in:RoundedRectangle(cornerRadius:12))
        }
        TextField(pins.isEmpty ? "Search your songs" : "Search your songs for another one",text:$q).autocorrectionDisabled().modifier(BrewField())
        let t = q.trimmingCharacters(in:.whitespaces)
        if t.count > 1 {
            ForEach(BrewFind.rank(p.songs,t) { $0.title + " " + $0.artist }.prefix(5)) { s in
                Button { pins = Array(([SocialData.Pin(title:s.title,artist:s.artist)] + pins.filter { $0.title != s.title || $0.artist != s.artist }).prefix(max(1,most))); q = ""; Haptics.tick() } label: {
                    HStack(spacing:10) { Cover(song:s).frame(width:38,height:38); text(s.title,s.artist); Spacer(); Text("Pin").font(.brew(13,"ExtraBold")).foregroundStyle(Color.rose) }.contentShape(Rectangle())
                }.buttonStyle(BrewPress())
            }
        }
    }
    private func text(_ a:String,_ b:String) -> some View { VStack(alignment:.leading,spacing:1) { Text(verbatim:a).font(.brew(14.5,"Bold")); Text(verbatim:b).font(.brew(12.5)).foregroundStyle(Color.latte) }.lineLimit(1) }
}

/// Only for the owner: who has which badge.
struct GiveBadges:View {
    struct Answer:Decodable { let can:[String]; let people:[Person] }
    struct Person:Decodable,Identifiable { let id:Int; let username:String; let animal:String?; let av:Int?; var badges:[String] }
    @State private var q = ""
    @State private var can = [String]()
    @State private var people = [Person]()
    @State private var open:Int?
    @State private var note = ""
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    TextField("Start typing a username",text:$q).textInputAutocapitalization(.never).autocorrectionDisabled().modifier(BrewField())
                    if !note.isEmpty { Text(verbatim:note).font(.brew(13)).foregroundStyle(Color.pale) }
                    ForEach(people) { u in
                        VStack(alignment:.leading,spacing:12) {
                            Button { withAnimation(.snappy) { open = open == u.id ? nil : u.id } } label: {
                                HStack(spacing:12) {
                                    Face(name:u.username,animal:u.animal,size:42,id:u.id,av:u.av); Text(verbatim:"@" + u.username).font(.brew(16,"ExtraBold")).lineLimit(1); Spacer()
                                    HStack(spacing:5) { ForEach(u.badges.prefix(5),id:\.self) { b in if let x = BadgeRow.all[b] { Image(systemName:x.icon).font(.system(size:14,weight:.bold)).foregroundStyle(BadgeRow.color(x.hex)) } } }
                                }.contentShape(Rectangle())
                            }.buttonStyle(BrewPress())
                            if open == u.id {
                                LazyVGrid(columns:[GridItem(.flexible(),spacing:8),GridItem(.flexible(),spacing:8)],spacing:8) {
                                    ForEach(can.filter { BadgeRow.all[$0] != nil },id:\.self) { b in
                                        let x = BadgeRow.all[b]!, has = u.badges.contains(b), c = BadgeRow.color(x.hex)
                                        Button { give(u,b) } label: {
                                            HStack(spacing:7) { Image(systemName:x.icon).font(.system(size:14,weight:.bold)); Text(L(x.name)).font(.brew(13,"ExtraBold")).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength:0) }
                                                .foregroundStyle(has ? Color.roast : c).padding(.horizontal,11).frame(maxWidth:.infinity,minHeight:44).background(has ? c : c.opacity(0.13),in:RoundedRectangle(cornerRadius:12))
                                        }.buttonStyle(BrewPress()).accessibilityAddTraits(has ? .isSelected : [])
                                    }
                                }.disabled(busy)
                            }
                        }.padding(12).background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
                    }
                }.padding(18).foregroundStyle(Color.cream)
            }
            .background(Color.roast.ignoresSafeArea()).navigationTitle("Give badges").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(.rose).task(id:q) { try? await Task.sleep(for:.milliseconds(q.isEmpty ? 0 : 250)); if !Task.isCancelled { await load() } }
    }
    @MainActor private func load() async {
        do { let a = try JSONDecoder().decode(Answer.self,from:try await API.call("/api/social/badges?q=" + (q.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""))); can = a.can; people = a.people; note = "" }
        catch { if !Task.isCancelled { note = error.localizedDescription } }
    }
    private func give(_ u:Person,_ b:String) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            struct Now:Decodable { let badges:[String] }
            let next = u.badges.contains(b) ? u.badges.filter { $0 != b } : u.badges + [b]
            do {
                let now = try JSONDecoder().decode(Now.self,from:try await API.call("/api/social/badges/" + (u.username.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? u.username),["badges":next],method:"PUT"))
                if let i = people.firstIndex(where:{ $0.id == u.id }) { people[i].badges = now.badges }; Haptics.tap()
            } catch { note = error.localizedDescription }
        }
    }
}
