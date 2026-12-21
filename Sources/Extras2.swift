import SwiftUI
import AVKit
import MetricKit

/// (1.0.1) AirPlay, HomePod, Bluetooth and car: Apple's own list of speakers.
struct SpeakerButton:UIViewRepresentable {
    func makeUIView(context:Context) -> AVRoutePickerView {
        let v = AVRoutePickerView(); v.backgroundColor = .clear; v.tintColor = UIColor(Color.cream); v.activeTintColor = UIColor(Color.rose)
        v.prioritizesVideoDevices = false; v.accessibilityLabel = String(localized:"Speakers and headphones"); return v
    }
    func updateUIView(_ v:AVRoutePickerView,context:Context) {}
}

/// (1.0.1) An empty page with the bear instead of a grey symbol.
struct BearEmpty:View {
    let title:LocalizedStringKey, text:LocalizedStringKey
    @State private var sway = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View {
        VStack(spacing:12) {
            Image("WelcomeBear").resizable().scaledToFit().frame(width:108,height:108).clipShape(RoundedRectangle(cornerRadius:28,style:.continuous))
                .rotationEffect(.degrees(sway ? 3 : -3)).animation(reduce ? nil : .easeInOut(duration:2.2).repeatForever(autoreverses:true),value:sway)
            Text(title).font(.brew(19,"ExtraBold")).foregroundStyle(Color.cream)
            Text(text).font(.brew(14)).foregroundStyle(Color.latte).multilineTextAlignment(.center)
        }.padding(.vertical,38).padding(.horizontal,24).frame(maxWidth:.infinity).onAppear { if !reduce { sway = true } }.accessibilityElement(children:.combine)
    }
}

/// (1.0.1) Playlists that fill themselves. Worked out on this iPhone from your likes and plays.
extension Player {
    var autoMixes:[CollectionCard] {
        guard songs.count >= 8 else { return [] }
        let list = mains(songs), month = (Date().timeIntervalSince1970 - 30 * 86400) * 1000
        func card(_ id:String,_ name:String,_ tracks:[Song]) -> CollectionCard? {
            tracks.count < 4 ? nil : CollectionCard(id:"auto:" + id,name:name,subtitle:CollectionCard.count(tracks.count),tracks:tracks)
        }
        let top = list.filter { (plays[$0.id] ?? 0) > 1 }.sorted { (plays[$0.id] ?? 0,recent[$0.id] ?? 0) > (plays[$1.id] ?? 0,recent[$1.id] ?? 0) }
        let forgotten = list.filter { (likes.contains($0.id) || (plays[$0.id] ?? 0) >= 5) && (recent[$0.id] ?? 0) < month }.sorted { (recent[$0.id] ?? 0) < (recent[$1.id] ?? 0) }
        let new = list.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        let never = list.filter { (plays[$0.id] ?? 0) == 0 }
        return [card("top",String(localized:"Most played"),Array(top.prefix(50))),card("forgotten",String(localized:"Forgotten favourites"),Array(forgotten.prefix(50))),
                card("new",String(localized:"Recently added"),Array(new.prefix(50))),card("never",String(localized:"Not played yet"),Array(never.prefix(50)))].compactMap { $0 }
    }
}

/// (1.0.1) One of eight app icons, the same colours as the looks.
struct IconPicker:View {
    @State private var now = UIApplication.shared.alternateIconName ?? "AppIcon"
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:12) {
                ForEach(BrewLook.icons) { look in
                    let name = look == .brew ? "AppIcon" : "Icon-" + look.rawValue
                    Button {
                        UIApplication.shared.setAlternateIconName(look == .brew ? nil : name) { error in Task { @MainActor in if error == nil { now = name; Haptics.tap() } } }
                    } label: {
                        Image("IconPreview-" + look.rawValue).resizable().scaledToFit().frame(width:62,height:62).clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))
                            .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).stroke(now == name ? Color.rose : .clear,lineWidth:3))
                    }.buttonStyle(BrewPress()).accessibilityLabel(look.name).accessibilityAddTraits(now == name ? [.isSelected] : [])
                }
            }.padding(3)
        }
    }
}

/// (1.0.1) When Brew crashes, iOS hands it a report the next time it opens: where in the code, the iPhone model and the iOS
/// version. It goes to cukees.com without your name, songs or files. It can be switched off in Settings.
final class CrashReports:NSObject,MXMetricManagerSubscriber {
    static let shared = CrashReports(), key = "brewCrashReports"
    static var on:Bool { UserDefaults.standard.object(forKey:key) as? Bool ?? true }
    func start() { MXMetricManager.shared.add(self) }
    func didReceive(_ payloads:[MXDiagnosticPayload]) {
        guard CrashReports.on else { return }
        for load in payloads {
            for c in load.crashDiagnostics ?? [] { send("crash",c,c.terminationReason ?? "",c.callStackTree) }
            for h in load.hangDiagnostics ?? [] { send("hang",h,"",h.callStackTree) }
        }
    }
    private func send(_ kind:String,_ d:MXDiagnostic,_ why:String,_ tree:MXCallStackTree) {
        let stack = String(decoding:tree.jsonRepresentation().prefix(24_000),as:UTF8.self)
        let body:[String:Any] = ["kind":kind,"app":d.applicationVersion,"build":d.metaData.applicationBuildVersion,"os":d.metaData.osVersion,"device":d.metaData.deviceType,"why":String(why.prefix(300)),"stack":stack]
        guard let data = try? JSONSerialization.data(withJSONObject:body) else { return }
        var req = URLRequest(url:API.root.appendingPathComponent("api/crash"))
        req.httpMethod = "POST"; req.httpBody = data; req.httpShouldHandleCookies = false   // sent without your login: a report isn't tied to an account
        req.setValue("1",forHTTPHeaderField:"X-Brew"); req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        URLSession.shared.dataTask(with:req).resume()
    }
}

/// (1.0.1) Up to four lines of a song's lyrics as a picture to share.
struct LyricCardSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    let song:Song
    @State private var lines = [String]()
    @State private var picked = [Int]()
    @State private var cover:UIImage?
    @State private var out:Image?
    var body:some View {
        NavigationStack {
            VStack(spacing:14) {
                LyricCard(song:song,lines:picked.sorted().compactMap { lines.indices.contains($0) ? lines[$0] : nil },cover:cover).frame(width:270,height:338).clipShape(RoundedRectangle(cornerRadius:22)).shadow(color:.black.opacity(0.35),radius:16,y:8)
                if lines.isEmpty { Text("This song has no lyrics on this iPhone yet.").font(.brew(14)).foregroundStyle(Color.latte) }
                else { Text("Tap up to four lines").font(.brew(13)).foregroundStyle(Color.latte) }
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:2) {
                        ForEach(Array(lines.enumerated()),id:\.offset) { i,line in
                            let on = picked.contains(i)
                            Button {
                                if on { picked.removeAll { $0 == i } } else if picked.count < 4 { picked.append(i) } else { Haptics.warning(); return }
                                Haptics.tick(); render()
                            } label: { Text(line).font(.brew(17,"Bold")).foregroundStyle(on ? Color.rose : Color.cream).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8).contentShape(Rectangle()) }
                            .accessibilityAddTraits(on ? [.isSelected] : [])
                        }
                    }.padding(.horizontal,20)
                }
            }.padding(.top,14).background(Color.roast)
            .navigationTitle("Lyrics as a picture").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { if let out, !picked.isEmpty { ShareLink(item:out,preview:SharePreview(song.title,image:out)) } }
            }
        }.tint(.rose)
        .task {
            cover = song.cover == nil ? nil : await LockArt.load(song.cover!)
            var data = TempSongs.lyrics[song.id]
            if data == nil { data = MyMusic.isLocal(song.id) ? MyMusic.lyrics(song.id) : try? await API.call(API.lyricsPath(song.id)) }
            if data == nil { data = Downloads.localLyrics(song.id) }
            if let data, let model = (try? JSONDecoder().decode(Lyrics.self,from:data))?.model {
                lines = model.lines.map { $0.text.trimmingCharacters(in:.whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != "♪" }
            }
            render()
        }
    }
    @MainActor private func render() {
        let r = ImageRenderer(content:LyricCard(song:song,lines:picked.sorted().compactMap { lines.indices.contains($0) ? lines[$0] : nil },cover:cover).frame(width:360,height:450))
        r.scale = 3; out = r.uiImage.map { Image(uiImage:$0) }
    }
}
struct LyricCard:View {
    let song:Song, lines:[String], cover:UIImage?
    var body:some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment:.leading) {
                Color(brew:0x2a1e18)
                if let cover { Image(uiImage:cover).resizable().scaledToFill().frame(width:w,height:g.size.height).blur(radius:w*0.12).scaleEffect(1.3).clipped() }
                LinearGradient(colors:[.black.opacity(0.35),.black.opacity(0.6)],startPoint:.top,endPoint:.bottom)
                VStack(alignment:.leading,spacing:w*0.035) {
                    Spacer(minLength:0)
                    ForEach(Array(lines.enumerated()),id:\.offset) { _,l in Text(l).font(.custom("Figtree-ExtraBold",fixedSize:w*0.085)).foregroundStyle(.white).fixedSize(horizontal:false,vertical:true).minimumScaleFactor(0.5) }
                    Spacer(minLength:0)
                    HStack(spacing:w*0.03) {
                        if let cover { Image(uiImage:cover).resizable().scaledToFill().frame(width:w*0.13,height:w*0.13).clipShape(RoundedRectangle(cornerRadius:w*0.022)) }
                        VStack(alignment:.leading,spacing:1) {
                            Text(song.title).font(.custom("Figtree-Bold",fixedSize:w*0.045)); Text(song.artist).font(.custom("Figtree-Medium",fixedSize:w*0.038)).opacity(0.75)
                        }.foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength:4)
                        Text("Brew").font(.custom("BagelFatOne-Regular",fixedSize:w*0.06)).foregroundStyle(Color(brew:0xff8fc0))
                    }
                }.padding(w*0.08)
            }.frame(width:w,height:g.size.height).clipped()
        }
    }
}
