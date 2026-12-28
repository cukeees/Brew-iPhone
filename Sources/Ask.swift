import SwiftUI

/// (1.0.1) One place for every "Are you sure?" question.
/// The questions used to hang on buttons inside the scrolling pages (Sign out, Delete account, Remove downloads…). SwiftUI
/// builds those pages lazily, and a question attached there could wait, invisible, until something else redrew the page:
/// you pressed Sign out, nothing happened, and it only appeared after a refresh. Now a button sets `p.ask`, and the top of
/// the app shows it. Player publishes the change, so it always appears at once.
struct Ask:Identifiable {
    let id = UUID()
    var title:LocalizedStringKey
    var text:LocalizedStringKey? = nil
    var button:LocalizedStringKey
    var danger = true
    var action:@MainActor () -> Void
}

struct AskHost:ViewModifier {
    @EnvironmentObject private var p:Player
    /// false while another screen (the full player) covers this one and shows the question itself
    var active = true
    func body(content:Content) -> some View {
        content.alert(p.ask?.title ?? "",isPresented:Binding(get:{ active && p.ask != nil },set:{ if !$0 { p.ask = nil } }),presenting:p.ask) { ask in
            Button(ask.button,role:ask.danger ? .destructive : nil) { ask.action() }
            Button("Cancel",role:.cancel) {}
        } message: { ask in if let text = ask.text { Text(text) } }
        .sheet(item:Binding(get:{ active ? p.editing : nil },set:{ if $0 == nil { p.editing = nil } })) { EditSongSheet(song:$0).environmentObject(p) }
        .sheet(item:Binding(get:{ active ? p.lyricCard : nil },set:{ if $0 == nil { p.lyricCard = nil } })) { LyricCardSheet(song:$0).environmentObject(p) }
        .sheet(item:Binding(get:{ active ? p.lyricFix : nil },set:{ if $0 == nil { p.lyricFix = nil } })) { LyricFixSheet(job:$0).environmentObject(p) }
        .modifier(DuelHost(active:active))
    }
}
extension View { func askHost(active:Bool = true) -> some View { modifier(AskHost(active:active)) } }
