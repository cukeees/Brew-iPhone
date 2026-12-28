import SwiftUI

/// (1.2) Pick several songs in a list and do one thing with all of them, like on the computer. ••• → Select.
@MainActor final class PickList:ObservableObject {
    static let shared = PickList()
    @Published private(set) var label:String?
    @Published private(set) var ids = [String]()
    func begin(_ label:String,_ id:String) { self.label = label; ids = [id]; Haptics.tap() }
    func end() { if label != nil { label = nil; ids = [] } }
    func flip(_ id:String) { if let i = ids.firstIndex(of:id) { ids.remove(at:i) } else { ids.append(id) }; Haptics.tick() }
    func all(_ list:[String]) { ids = ids.count == list.count ? [] : list }
}
private struct PickKey:EnvironmentKey { static let defaultValue:String? = nil }
extension EnvironmentValues { var brewPick:String? { get { self[PickKey.self] } set { self[PickKey.self] = newValue } } }

struct PickBar:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var pick = PickList.shared
    @State private var newList = false
    private var songs:[Song] { pick.ids.compactMap { p.catalog.lookup[$0] } }
    private var files:[String] { pick.ids.filter { MyMusic.isLocal($0) } }
    var body:some View {
        if pick.label != nil {
            HStack(spacing:4) {
                Button { pick.end() } label: { Image(systemName:"xmark").font(.system(size:14,weight:.bold)).frame(width:40,height:44).contentShape(Rectangle()) }.accessibilityLabel("Cancel")
                Text(verbatim:"\(pick.ids.count)").font(.brew(18,"ExtraBold")).monospacedDigit()
                Spacer(minLength:0)
                Group {
                    icon("text.insert","Play next") { for s in songs.reversed() { p.playNext(s) }; done("Playing next") }
                    Menu {
                        Button("New playlist…",systemImage:"plus") { newList = true }
                        ForEach(p.mixes) { m in Button(m.name) { let ids = pick.ids; pick.end(); Task { await p.addToPlaylist(m.id,ids) } } }
                    } label: { mark("text.badge.plus") }.accessibilityLabel("Add to playlist")
                    icon("heart","Like") { let list = songs.filter { !p.likes.contains($0.id) }; pick.end(); Task { for s in list { await p.like(s) } } }
                    if !files.isEmpty {
                        Menu {
                            Button("Remove lyrics",systemImage:"text.badge.xmark") {
                                let ids = files
                                p.ask = Ask(title:"Remove the lyrics of \(ids.count) songs?",text:"Your lyric files stay where they are.",button:"Remove") { [p] in MyMusic.shared.setLyrics(ids.filter { MyMusic.lyrics($0) != nil },nil); p.applyOwn(); PickList.shared.end() }
                            }
                            Button("Remove from Brew",systemImage:"trash",role:.destructive) {
                                let ids = Set(files)
                                p.ask = Ask(title:"Remove \(ids.count) songs from Brew?",text:"Only Brew's copies on this iPhone go. The original files in the Files app stay.",button:"Remove") { [p] in p.removeOwn(ids); PickList.shared.end() }
                            }
                        } label: { mark("trash") }.accessibilityLabel("Remove")
                    }
                }.disabled(pick.ids.isEmpty).opacity(pick.ids.isEmpty ? 0.4 : 1)
            }
            .foregroundStyle(Color.ink).padding(.horizontal,8).frame(height:52).background(Color.rose,in:RoundedRectangle(cornerRadius:16)).padding(.horizontal,8).padding(.bottom,4)
            .buttonStyle(BrewPress()).transition(.move(edge:.bottom).combined(with:.opacity))
            .sheet(isPresented:$newList) { NewPlaylistSheet(including:pick.ids,done:{ _ in pick.end() }).environmentObject(p) }
        }
    }
    private func done(_ t:String) { pick.end(); p.note(t) }
    private func mark(_ s:String) -> some View { Image(systemName:s).font(.system(size:18,weight:.semibold)).frame(width:46,height:44).contentShape(Rectangle()) }
    private func icon(_ s:String,_ label:LocalizedStringKey,_ go:@escaping () -> Void) -> some View { Button(action:go) { mark(s) }.accessibilityLabel(label) }
}

/// (1.2) In the song menu: what others see of this song.
struct More:View {
    @EnvironmentObject private var p:Player
    let song:Song
    var body:some View {
        Menu {
            let hidden = MyMusic.shared.coverHidden(song.id)
            Button(hidden ? "Show cover on Discord" : "Hide cover on Discord",systemImage:hidden ? "photo" : "eye.slash") {
                MyMusic.shared.hideCover(song.id,!hidden); DiscordLink.shared.coverChanged(); p.note(hidden ? "Discord may show this cover again" : "Discord won't show this cover")
            }
            Button("Hide this song from my profile",systemImage:"music.note") { hide(["kind":"song","title":song.title,"artist":song.artist,"on":true]) }
            Button("Hide this artist from my profile",systemImage:"person") { hide(["kind":"artist","artist":song.mainArtist,"on":true]) }
        } label: { Label("Hide from others",systemImage:"eye.slash") }
    }
    private func hide(_ body:[String:Any]) {
        Task { do { _ = try await API.call("/api/social/hide",body); p.note("Hidden. Friends → Privacy shows it again.") } catch { p.note(error.localizedDescription) } }
    }
}
