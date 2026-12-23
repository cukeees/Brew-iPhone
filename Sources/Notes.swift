import SwiftUI
import UserNotifications
import BackgroundTasks

// (1.1) Notifications on the iPhone: a friend request, a reaction, a friend's room, a duel.
//  - While Brew is open cukees.com tells it at once over the live connection. Behind another app it looks every three minutes, as long as music plays.
//  - When Brew is closed, iOS lets it look for news now and then (it decides when, usually a few times a day).
// Instant ones with Brew closed would need Apple's push service and a key of the developer account; everything else is ready for it.
final class BrewDelegate:NSObject,UIApplicationDelegate,UNUserNotificationCenterDelegate {
    func application(_ a:UIApplication,didFinishLaunchingWithOptions o:[UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Carrier.shared.wake() // downloads that finished while Brew was closed
        return true
    }
    func application(_ a:UIApplication,handleEventsForBackgroundURLSession id:String,completionHandler done:@escaping () -> Void) {
        guard id == Carrier.name else { done(); return }
        Carrier.shared.finished = done; Carrier.shared.wake()
    }
    func userNotificationCenter(_ c:UNUserNotificationCenter,willPresent n:UNNotification) async -> UNNotificationPresentationOptions { [.banner,.sound] }
    func userNotificationCenter(_ c:UNUserNotificationCenter,didReceive r:UNNotificationResponse) async {
        let kind = r.notification.request.content.userInfo["t"] as? String ?? ""
        await MainActor.run { BrewNotes.shared.open(kind) }
    }
}

@MainActor final class BrewNotes:ObservableObject {
    static let shared = BrewNotes()
    static let task = "com.cukees.brew.news"
    static let kinds = [("request","Friend requests"),("react","Reactions to my songs"),("room","A friend opens a room"),("duel","Duels")]
    @Published var on = UserDefaults.standard.bool(forKey:"brewNotes")
    @Published var off = Set(UserDefaults.standard.stringArray(forKey:"brewNotesOff") ?? [])
    @Published var denied = false
    weak var player:Player?
    /// opened from a notification before the app was ready
    var pending = ""
    func turn(_ want:Bool) async {
        if want {
            let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) ?? false
            denied = !ok; on = ok; if ok { await check(quiet:true); BrewNotes.plan() }
        } else { on = false }
        UserDefaults.standard.set(on,forKey:"brewNotes")
    }
    func flip(_ k:String) { if off.contains(k) { off.remove(k) } else { off.insert(k) }; UserDefaults.standard.set(Array(off),forKey:"brewNotesOff") }
    func open(_ kind:String) {
        guard let p = player else { pending = kind; return }
        if kind == "duel" { Task { await DuelRoom.shared.look() } } else { p.friendsOpen = true }
    }
    static func text(_ t:String,_ who:String,_ song:String,_ e:String) -> String? {
        let w = "@" + who
        switch t {
        case "request": return String(format:L("%@ wants to be your friend"),w)
        case "friends": return String(format:L("You and %@ are friends now"),w)
        case "react": return String(format:L("%1$@ reacted %2$@ to “%3$@”"),w,e,song)
        case "room": return String(format:L("%@ opened a room. Join and listen along."),w)
        case "duel": return String(format:L("%1$@ wants a duel: “%2$@”"),w,song)
        default: return nil
        }
    }
    /// A small message from the live connection.
    func said(_ m:[String:Any]) {
        guard let t = m["t"] as? String, let who = m["who"] as? String else { return }
        let kind = t == "friends" ? "request" : t; guard !off.contains(kind) else { return }
        guard let s = BrewNotes.text(t,who,m["ti"] as? String ?? "",m["e"] as? String ?? "") else { return }
        if UIApplication.shared.applicationState == .active { if t != "duel" { player?.note(s) } }
        else if on { BrewNotes.show(t,s,id:t + ":" + who) }
        Task { await check(quiet:true) } // it isn't announced again later
    }
    nonisolated static func show(_ t:String,_ s:String,id:String) {
        let c = UNMutableNotificationContent(); c.title = "Brew"; c.body = s; c.sound = .default; c.userInfo = ["t":t]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:id,content:c,trigger:nil))
    }
    // ---- looking for news while Brew isn't open ----
    static func plan() {
        guard shared.on else { return }
        let r = BGAppRefreshTaskRequest(identifier:task); r.earliestBeginDate = Date().addingTimeInterval(20 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
    private func remember(_ keys:[String]) { var s = seen; for k in keys { s[k] = Date().timeIntervalSince1970 }; seen = s }
    private var seen:[String:Double] {
        get { UserDefaults.standard.dictionary(forKey:"brewNotesSeen") as? [String:Double] ?? [:] }
        set { let old = Date().timeIntervalSince1970 - 40 * 86400; UserDefaults.standard.set(newValue.filter { $0.value > old },forKey:"brewNotesSeen") }
    }
    /// quiet: only take note of what is there (when notifications are switched on), so old news isn't announced
    func check(quiet:Bool = false) async {
        guard on || quiet, let d = try? await API.call("/api/social"), let s = try? JSONDecoder().decode(SocialData.self,from:d) else { return }
        var news = [(key:String,t:String,text:String)]()
        for u in s.incoming where !off.contains("request") { if let x = BrewNotes.text("request",u.username,"","") { news.append((key:"request:\(u.id)",t:"request",text:x)) } }
        for r in s.reacts.prefix(10) where !off.contains("react") { if let x = BrewNotes.text("react",r.username,r.ti,r.e) { news.append((key:"react:\(r.id)",t:"react",text:x)) } }
        for f in s.friends where !off.contains("room") { if let room = f.room, let x = BrewNotes.text("room",f.username,"","") { news.append((key:"room:" + room,t:"room",text:x)) } }
        if !off.contains("duel") { for r in await DuelRoom.waiting() { if let x = BrewNotes.text("duel",r.with,r.title,"") { news.append((key:"duel:" + r.id,t:"duel",text:x)) } } }
        let known = seen; let fresh = news.filter { known[$0.key] == nil }
        remember(fresh.map(\.key))
        if !quiet { for n in fresh.prefix(4) { BrewNotes.show(n.t,n.text,id:n.key) } }
    }
}

struct NotesSettings:View {
    @ObservedObject private var notes = BrewNotes.shared
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Notifications").font(.brew(20,"ExtraBold"))
            VStack(alignment:.leading,spacing:12) {
                Toggle("News from friends",isOn:Binding(get:{ notes.on },set:{ v in Task { await notes.turn(v) } }))
                if notes.on { ForEach(BrewNotes.kinds,id:\.0) { k,label in Toggle(L(label),isOn:Binding(get:{ !notes.off.contains(k) },set:{ _ in notes.flip(k) })).font(.brew(14)) } }
                Text(notes.denied ? "Notifications are off for Brew. Allow them in iPhone Settings → Notifications → Brew." : "At once while Brew is open, within minutes while music plays. When Brew is closed, the iPhone looks a few times a day.").font(.brew(12.5)).foregroundStyle(Color.latte)
            }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
        }
    }
}
