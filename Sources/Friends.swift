import SwiftUI

// (0.11 / Brew 6.7) Friends, profiles and listening together — the same as Brew on the computer and cukees.com.
// Everything is decided by the server (who may see what); this screen only shows it.

private func nk(_ s:String) -> String {
    String(s.lowercased().folding(options:.diacriticInsensitive,locale:Locale(identifier:"en_US_POSIX")).filter { $0.isLetter || $0.isNumber })
}
let animalList = [("bear","🐻"),("cat","🐱"),("bunny","🐰"),("fox","🦊"),("panda","🐼"),("frog","🐸"),("dog","🐶"),("mouse","🐭"),("penguin","🐧"),("koala","🐨"),("wolf","🐺")]
private func emojiFor(_ animal:String?) -> String {
    ["bear":"🐻","cat":"🐱","bunny":"🐰","fox":"🦊","panda":"🐼","frog":"🐸","dog":"🐶","mouse":"🐭","penguin":"🐧","koala":"🐨","wolf":"🐺"][animal ?? ""] ?? ""
}
private let reactions = ["🔥","💗","😭","🕺","🍪","🤯","👀","🎧"]

struct SocialData:Decodable {
    struct Me:Decodable { var id:Int? = nil; var av:Int? = nil; let username:String?; let animal:String?; let vis:String; let bio:String; let live:Bool; let quiet:Double; let streak:Int; let best:Int; let hidden:Hidden
        var tint:String? = nil; var look:BrewLookData? = nil; var plus:Bool? = nil; var plusTints:[String]? = nil; var pins:[Pin]? = nil; var badges:[String]? = nil
        var bn:Int? = nil; var maxPins:Int? = nil; var offer:Bool? = nil; var owner:Bool? = nil } // (1.1, 1.2)
    struct Pin:Decodable,Equatable { let title:String; let artist:String }
    struct Hidden:Decodable { let songs:Int; let artists:[String] }
    struct Live:Decodable { let title:String; let artist:String }
    struct Friend:Decodable,Identifiable { let id:Int; let username:String; let name:String; let animal:String?; let bio:String; let streak:Int; let live:Live?; let room:String?; var av:Int? = nil; var tint:String? = nil; var plus:Bool? = nil; var look:BrewLookData? = nil; var bn:Int? = nil }
    struct Person:Decodable,Identifiable { let id:Int; let username:String; let name:String; let animal:String?; var av:Int? = nil }
    struct React:Decodable,Identifiable { let id:Int; let e:String; let ti:String; let ar:String; let username:String }
    let room:String?; let me:Me; let friends:[Friend]; let incoming:[Person]; let outgoing:[Person]; let reacts:[React]
}
struct ProfileData:Decodable {
    struct User:Decodable { let id:Int; let username:String; let name:String; let animal:String?; let bio:String; let streak:Int; let best:Int; let `self`:Bool; let friend:Bool; let requested:Bool; let asked:Bool
        // (6.9 build 21) badges ("staff", "plus", "donator", "nitro", "bughunter", "alpha", "top10") and the profile colour ("#rrggbb")
        var badges:[String]? = nil; var tint:String? = nil; var look:BrewLookData? = nil; var av:Int? = nil; var pins:[SocialData.Pin]? = nil; var bn:Int? = nil }
    struct Song:Decodable { let title:String; let artist:String; let plays:Int? }
    struct Artist:Decodable { let name:String; let plays:Int }
    struct Album:Decodable { let title:String; let artist:String; let plays:Int }
    struct Stats:Decodable { let plays:Int; let minutes:Int; let songs:Int; let topSongs:[Song]; let topArtists:[Artist]; let topAlbums:[Album] }
    struct Both:Decodable { let count:Int; let songs:[Song] }
    struct Live:Decodable { let title:String; let artist:String }
    let user:User; let hidden:Bool?; let stats:Stats?; let live:Live?; let match:Int?; let both:Both?; let bothArtists:[String]?
}

struct Face:View {
    let name:String; let animal:String?; var size:CGFloat = 40
    var id:Int? = nil; var av:Int? = nil; var ring:Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View {
        let e = emojiFor(animal)
        ZStack {
            Text(e.isEmpty ? String(name.prefix(1)).uppercased() : e)
                .font(e.isEmpty ? .brew(size * 0.42,"ExtraBold") : .system(size:size * 0.55))
                .foregroundStyle(Color.cream)
                .frame(width:size,height:size).background(Color.rose.opacity(0.22),in:Circle())
            // (build 32) the profile picture, like on the computer
            if let id, let av, av > 0, let url = URL(string:"/api/social/avatar/\(id)?v=\(av)",relativeTo:API.root) {
                AsyncImage(url:url.absoluteURL) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
                    .frame(width:size,height:size).clipShape(Circle())
                if size >= 70 && !reduce { MovingFace(url:url.absoluteURL).frame(width:size,height:size).clipShape(Circle()) } // (1.2)
            }
        }
        .overlay(Circle().stroke(Color.rose,lineWidth:ring ? 2.5 : 0).padding(-3))
        .accessibilityHidden(true)
    }
}

/// The entry on the Charts tab.
struct FriendsLink:View {
    @EnvironmentObject var p:Player
    var body:some View {
        Button { p.friendsOpen = true } label: {
            HStack(spacing:12) {
                Image(systemName:"person.2.fill").font(.system(size:18,weight:.bold)).foregroundStyle(Color.rose)
                VStack(alignment:.leading,spacing:2) {
                    Text("Friends").font(.brew(16,"ExtraBold")).foregroundStyle(Color.cream)
                    Text("What friends play, their charts, listening together").font(.brew(12.5)).foregroundStyle(Color.latte)
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(Color.faded)
            }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
        }.buttonStyle(BrewPress()).padding(.vertical,10)
        // (build 33) the sheet itself lives at the top of the app (Shelf), so it opens from every page
    }
}

/// (1.2) cookie's Discord server: opens in the Discord app, or in the browser without it.
struct DiscordServer:View {
    static let link = URL(string:"https://discord.gg/cukees")!
    var body:some View {
        Link(destination:Self.link) {
            HStack(spacing:12) {
                Image(systemName:"bubble.left.and.bubble.right.fill").font(.system(size:17,weight:.bold)).foregroundStyle(Color.ink)
                    .frame(width:44,height:44).background(Color.rose,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                VStack(alignment:.leading,spacing:2) {
                    Text("Join the Discord").font(.brew(16,"ExtraBold")).foregroundStyle(Color.cream)
                    Text("Talk music, play with bear, tell us what Brew needs.").font(.brew(13)).foregroundStyle(Color.latte).multilineTextAlignment(.leading)
                }
                Spacer(minLength:0)
                Image(systemName:"arrow.up.right").font(.system(size:14,weight:.bold)).foregroundStyle(Color.latte)
            }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:16,style:.continuous)).contentShape(Rectangle())
        }.buttonStyle(BrewPress()).accessibilityIdentifier("DiscordServer")
    }
}

struct FriendsScreen:View {
    var embedded = false // (build 34) shown as a tab: no close button, the app's own background
    @EnvironmentObject var p:Player
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var together = Together.shared
    @ObservedObject private var net = Net.shared
    @ObservedObject private var live = LiveSound.shared
    @ObservedObject private var liveHost = LiveHost.shared
    @State private var data:SocialData?
    @State private var error = ""
    @State private var addName = ""
    @State private var found:[Found] = []
    @State private var bio = ""
    @State private var busy = false
    @State private var notice = ""
    @State private var settings = false
    @State private var editing = false // (1.1) the profile editor
    @State private var giving = false
    @State private var path = NavigationPath()
    struct Found:Decodable,Hashable { let username:String; let animal:String?; let friend:Bool?; let asked:Bool? }

    private func pinned(_ pins:[SocialData.Pin]?) -> URL? { pins?.first.flatMap { pin in p.songs.first { nk($0.title) == nk(pin.title) && nk($0.artist) == nk(pin.artist) }?.art } }
    @MainActor private func load() async {
        do { let d = try JSONDecoder().decode(SocialData.self,from:try await API.call("/api/social")); data = d; bio = d.me.bio; error = "" }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func act(_ path:String,_ body:[String:Any],method:String? = nil,ok:String = "") async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { _ = try await API.call(path,body,method:method); notice = ok; Haptics.tap(); await load() }
        catch { notice = error.localizedDescription }
    }
    // (build 32) names show up while you type, like on the computer
    @MainActor private func find(_ q:String) async {
        let t = q.trimmingCharacters(in:.whitespaces).lowercased()
        guard t.count >= 2, let enc = t.addingPercentEncoding(withAllowedCharacters:.alphanumerics) else { found = []; return }
        try? await Task.sleep(for:.milliseconds(220))
        guard t == addName.trimmingCharacters(in:.whitespaces).lowercased() else { return }
        struct R:Decodable { let people:[Found] }
        if let d = try? await API.call("/api/social/find?q=" + enc), let r = try? JSONDecoder().decode(R.self,from:d) { found = r.people }
    }
    private func card<C:View>(@ViewBuilder _ c:() -> C) -> some View {
        VStack(alignment:.leading,spacing:12) { c() }
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.mocha.opacity(0.85),in:RoundedRectangle(cornerRadius:22,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:22,style:.continuous).stroke(Color.cream.opacity(0.06),lineWidth:1))
    }
    private func heading(_ t:String,_ n:Int? = nil) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:8) {
            Text(L(t)).font(.brew(19,"ExtraBold"))
            if let n { Text("\(n)").font(.brew(14,"Bold")).foregroundStyle(Color.faded) }
        }.padding(.top,6)
    }
    private func pill(_ label:String,on:Bool,_ action:@escaping () -> Void) -> some View {
        Button(action:action) {
            Text(L(label)).font(.brew(13,"Bold")).padding(.horizontal,12).padding(.vertical,7)
                .foregroundStyle(on ? Color.ink : Color.cream)
                .background(on ? Color.rose : Color.cream.opacity(0.08),in:Capsule())
        }.buttonStyle(BrewPress())
    }

    var body:some View {
        NavigationStack(path:$path) {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        Text("Friends").font(.custom("BagelFatOne-Regular",size:38)).foregroundStyle(Color.cream)
                        Spacer()
                        if !embedded { Button { dismiss() } label: { Image(systemName:"xmark").font(.system(size:15,weight:.bold)).frame(width:36,height:36).background(Color.cream.opacity(0.08),in:Circle()) }.buttonStyle(BrewPress()) }
                    }
                    if !net.online { OfflineNote(text:"Friends and listening together need the internet.") }
                    if let d = data { content(d) }
                    else if !error.isEmpty {
                        card {
                            Text(error).foregroundStyle(Color.rose)
                            Button("Try again") { Task { await load() } }.font(.brew(15,"Bold"))
                        }
                    } else { ProgressView().frame(maxWidth:.infinity).padding(.top,40) }
                }
                .padding(.horizontal,18).padding(.bottom,40)
                .foregroundStyle(Color.cream)
            }
            .background(LinearGradient(colors:[Color.roast,Color.mocha.opacity(0.6),Color.roast],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
            .navigationBarHidden(true)
            .navigationDestination(for:String.self) { name in ProfileScreen(username:name).environmentObject(p) }
            .refreshable { await load() }
            .task { await load() }
        }
        .tint(Color.rose)
        .onAppear { together.player = p }
    }

    @ViewBuilder private func content(_ d:SocialData) -> some View {
        // ---- you (1.1: your banner, frame and mood, like on the computer) ----
        Button { path.append(d.me.username ?? "") } label: {
            ProfileTop(name:d.me.username ?? "?",animal:d.me.animal,bio:d.me.bio,tint:d.me.tint,look:d.me.look ?? BrewLookData(),id:d.me.id,av:d.me.av,bn:d.me.bn,cover:pinned(d.me.pins),badges:d.me.badges ?? [],line:d.me.streak > 1 ? String(localized:"🔥 \(d.me.streak) days in a row") : "")
        }.buttonStyle(BrewPress()).accessibilityLabel(Text("See my profile"))
        .overlay(alignment:.topTrailing) { Button { editing = true } label: { Label("Customize",systemImage:"paintbrush.pointed.fill").font(.brew(13,"ExtraBold")).foregroundStyle(Color.ink).padding(.horizontal,14).padding(.vertical,9).background(Color.cream,in:Capsule()) }.buttonStyle(BrewPress()).padding(12) }
        .sheet(isPresented:$editing) { ProfileEditor(me:d.me) { await load() }.environmentObject(p) }
        card {
            Button { withAnimation(.snappy) { settings.toggle() } } label: {
                HStack { Text("Privacy and what friends see").font(.brew(14,"Bold")); Spacer(); Image(systemName:settings ? "chevron.up" : "chevron.down").font(.system(size:12,weight:.bold)) }
                    .foregroundStyle(Color.latte).contentShape(Rectangle())
            }.buttonStyle(BrewPress())
            if settings {
                Text("Who sees your profile and charts").font(.brew(13,"Bold")).foregroundStyle(Color.latte)
                HStack(spacing:8) {
                    pill("Only me",on:d.me.vis == "private") { Task { await act("/api/social/profile",["vis":"private"],method:"PUT") } }
                    pill("Friends",on:d.me.vis == "friends") { Task { await act("/api/social/profile",["vis":"friends"],method:"PUT") } }
                    pill("Everyone",on:d.me.vis == "public") { Task { await act("/api/social/profile",["vis":"public"],method:"PUT") } }
                }
                Toggle("Show friends what I'm playing",isOn:Binding(get:{ d.me.live },set:{ v in Task { await act("/api/social/profile",["live":v],method:"PUT") } })).font(.brew(15))
                HStack {
                    Text("Private listening").font(.brew(15))
                    Spacer()
                    Menu {
                        if d.me.quiet > Date().timeIntervalSince1970 * 1000 { Button("Turn off") { Task { await act("/api/social/profile",["quiet":0],method:"PUT") } } }
                        Button("1 hour") { Task { await act("/api/social/profile",["quiet":60],method:"PUT") } }
                        Button("8 hours") { Task { await act("/api/social/profile",["quiet":480],method:"PUT") } }
                        Button("1 day") { Task { await act("/api/social/profile",["quiet":1440],method:"PUT") } }
                    } label: { Text(d.me.quiet > Date().timeIntervalSince1970 * 1000 ? "On" : "Off").font(.brew(14,"Bold")) }
                }
                if d.me.hidden.songs > 0 || !d.me.hidden.artists.isEmpty { // (1.2) what you hid from your profile
                    HStack { Text("Hidden songs: \(d.me.hidden.songs)").font(.brew(15)); Spacer(); if d.me.hidden.songs > 0 { Button("Show all again") { Task { await act("/api/social/hide",["kind":"song","all":true,"on":false]) } }.font(.brew(13,"Bold")).foregroundStyle(Color.rose) } }
                    ForEach(d.me.hidden.artists,id:\.self) { a in HStack { Text(verbatim:a).font(.brew(15)).lineLimit(1); Spacer(); Button("Show again") { Task { await act("/api/social/hide",["kind":"artist","artist":a,"on":false]) } }.font(.brew(13,"Bold")).foregroundStyle(Color.rose) } }
                }
                if d.me.owner == true { Button { giving = true } label: { Label("Give badges",systemImage:"rosette").font(.brew(15,"Bold")).foregroundStyle(Color.rose) }.sheet(isPresented:$giving) { GiveBadges() } }
                Text("Private listening: nothing you play is shown or counted while it's on.").font(.brew(12)).foregroundStyle(Color.faded)
            }
        }
        // ---- listen together ----
        togetherCard(d)
        // friends' sessions you can join
        let rooms = d.friends.filter { $0.room != nil && $0.room != together.id }
        ForEach(rooms) { f in
            HStack(spacing:12) {
                Face(name:f.username,animal:f.animal,size:44,id:f.id,av:f.av,ring:true)
                VStack(alignment:.leading,spacing:2) {
                    Text("@\(f.username) is listening").font(.brew(15,"ExtraBold"))
                    Text(f.live.map { "\($0.title) — \($0.artist)" } ?? "Join the session").font(.brew(13)).foregroundStyle(Color.latte).lineLimit(1)
                }
                Spacer()
                Button("Join") { if let r = f.room { together.player = p; together.join(r); Haptics.tap(); if !embedded { dismiss() } } }
                    .font(.brew(14,"ExtraBold")).foregroundStyle(Color.ink).buttonStyle(BrewPill(h:16,v:9))
            }
            .padding(14).background(LinearGradient(colors:[Color.rose.opacity(0.28),Color.mocha],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:20,style:.continuous))
        }
        // ---- add a friend ----
        card {
            Text("Add a friend").font(.brew(16,"ExtraBold"))
            HStack(spacing:8) {
                TextField("Start typing their username",text:$addName).textInputAutocapitalization(.never).autocorrectionDisabled().font(.brew(15))
                    .padding(10).background(Color.roast.opacity(0.6),in:RoundedRectangle(cornerRadius:12))
                    .onChange(of:addName) { _, v in Task { await find(v) } }
                Button("Send") { let n = addName; addName = ""; found = []; Task { await act("/api/social/request",["username":n],ok:"Request sent") } }
                    .font(.brew(14,"ExtraBold")).foregroundStyle(Color.ink).buttonStyle(BrewPill(h:14,v:10))
                    .disabled(addName.trimmingCharacters(in:.whitespaces).count < 3 || busy).opacity(addName.trimmingCharacters(in:.whitespaces).count < 3 ? 0.5 : 1)
            }
            ForEach(found,id:\.self) { u in
                Button { if u.friend != true && u.asked != true { addName = ""; found = []; Task { await act("/api/social/request",["username":u.username],ok:"Request sent") } } } label: {
                    HStack(spacing:10) {
                        Face(name:u.username,animal:u.animal,size:32)
                        Text("@" + u.username).font(.brew(15,"Bold"))
                        Spacer()
                        Text(u.friend == true ? "Friends" : u.asked == true ? "Asked" : "Add").font(.brew(13,"ExtraBold")).foregroundStyle(u.friend == true || u.asked == true ? Color.faded : Color.rose)
                    }.contentShape(Rectangle())
                }.buttonStyle(BrewPress())
            }
            if !notice.isEmpty { Text(notice).font(.brew(13)).foregroundStyle(Color.latte) }
        }
        if !d.incoming.isEmpty {
            heading("Requests",d.incoming.count)
            ForEach(d.incoming) { u in
                HStack(spacing:12) {
                    Face(name:u.username,animal:u.animal,size:44,id:u.id,av:u.av)
                    Text("@" + u.username).font(.brew(15,"Bold"))
                    Spacer()
                    Button("Accept") { Task { await act("/api/social/accept",["id":u.id],ok:"You're friends now") } }
                        .font(.brew(13,"ExtraBold")).foregroundStyle(Color.ink).buttonStyle(BrewPill(h:14,v:8))
                    Button("Not now") { Task { await act("/api/social/decline",["id":u.id]) } }.font(.brew(13,"Bold")).foregroundStyle(Color.latte).buttonStyle(BrewPress())
                }.padding(12).background(Color.mocha.opacity(0.85),in:RoundedRectangle(cornerRadius:18,style:.continuous))
            }
        }
        if !d.outgoing.isEmpty {
            heading("Waiting for an answer")
            ForEach(d.outgoing) { u in
                HStack { Face(name:u.username,animal:u.animal,size:34,id:u.id,av:u.av); Text("@" + u.username).font(.brew(15)); Spacer(); Button("Cancel") { Task { await act("/api/social/cancel",["id":u.id]) } }.font(.brew(13,"Bold")).foregroundStyle(Color.latte).buttonStyle(BrewPress()) }
                    .padding(.horizontal,12).padding(.vertical,8)
            }
        }
        heading("Friends",d.friends.isEmpty ? nil : d.friends.count)
        if d.friends.isEmpty { BearEmpty(title:"No friends yet",text:"Ask a friend for their Brew username.") }
        // (1.1) cards with each friend's own banner; whoever plays something right now comes first (the server sorts them)
        LazyVGrid(columns:[GridItem(.flexible(),spacing:12),GridItem(.flexible(),spacing:12)],spacing:12) {
            ForEach(d.friends) { f in Button { path.append(f.username) } label: { FriendCard(f:f) }.buttonStyle(BrewPress()).accessibilityElement(children:.combine) }
        }
        DiscordServer()
        if !d.reacts.isEmpty {
            heading("Reactions")
            ForEach(d.reacts.prefix(12)) { r in
                HStack(spacing:10) { Text(r.e).font(.system(size:22)); VStack(alignment:.leading,spacing:1) { Text("@" + r.username).font(.brew(14,"Bold")); Text("\(r.ti) — \(r.ar)").font(.brew(12.5)).foregroundStyle(Color.latte).lineLimit(1) } }
            }
        }
    }

    // (build 32) listening together, in Brew's look, with what is shared said plainly; (build 33) the running session is SessionPanel
    @ViewBuilder private func togetherCard(_ d:SocialData) -> some View {
        VStack(alignment:.leading,spacing:12) {
            if together.id == nil {
                HStack(spacing:12) {
                    Image(systemName:"person.2.wave.2.fill").font(.system(size:20,weight:.bold)).foregroundStyle(Color.ink)
                        .frame(width:44,height:44).background(Color.rose,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                    VStack(alignment:.leading,spacing:2) {
                        Text("Listen together").font(.brew(18,"ExtraBold"))
                        Text("Friends hear what you play, at the same moment.").font(.brew(13)).foregroundStyle(Color.latte)
                    }
                }
                if !together.endedNote.isEmpty { Text(together.endedNote).font(.brew(13)).foregroundStyle(Color.pale) }
                Button { Task { await together.start(p) } } label: {
                    Text("Start a session").font(.brew(15,"ExtraBold")).foregroundStyle(Color.ink).frame(maxWidth:.infinity).padding(.vertical,12).background(Color.rose,in:Capsule())
                }.buttonStyle(BrewPress())
                notice("Your music is shared with the friends who join: they hear your songs, and a friend who doesn't have a song gets a temporary copy of it for the session, deleted when it ends.")
            } else {
                SessionPanel(left:{ Task { await load() } }).environmentObject(p)
            }
        }
        .padding(16)
        .background(LinearGradient(colors:[Color.rose.opacity(0.32),Color.mocha.opacity(0.95)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:24,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).stroke(Color.rose.opacity(0.35),lineWidth:1))
    }
    private func notice(_ t:String) -> some View {
        Text(t).font(.brew(12.5)).foregroundStyle(Color.cream.opacity(0.85)).padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.roast.opacity(0.45),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
}

struct ProfileScreen:View {
    @ObservedObject private var net = Net.shared
    let username:String
    @EnvironmentObject var p:Player
    @State private var data:ProfileData?
    @State private var range = "month"
    @State private var error = ""
    @State private var notice = ""
    @State private var confirmBlock = false
    @MainActor private func load() async {
        do { data = try JSONDecoder().decode(ProfileData.self,from:try await API.call("/api/profile/\(username.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? username)?range=\(range)")); error = "" }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func act(_ path:String,_ body:[String:Any],ok:String) async {
        do { _ = try await API.call(path,body); notice = ok; Haptics.tap(); await load() } catch { notice = error.localizedDescription }
    }
    private func playable(_ title:String,_ artist:String) -> [Song] {
        p.songs.filter { nk($0.title) == nk(title) && nk($0.artist) == nk(artist) }
    }
    var body:some View {
        List {
            if !net.online { Section { OfflineNote(text:"Profiles need the internet.") } } // (build 31)
            if let d = data {
                Section {
                    ProfileTop(name:d.user.username,animal:d.user.animal,bio:d.user.bio,tint:d.user.tint,look:d.user.look ?? BrewLookData(),id:d.user.id,av:d.user.av,bn:d.user.bn,cover:d.user.pins?.first.flatMap { playable($0.title,$0.artist).first?.art },badges:d.user.badges ?? [],line:d.user.streak > 1 ? String(localized:"🔥 \(d.user.streak) days · longest \(d.user.best)") : "")
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)   // (1.1) their banner, frame, mood and colours
                    if !d.user.`self` {
                        if d.user.friend { Button("Remove friend",role:.destructive) { Task { await act("/api/social/remove",["id":d.user.id],ok:"Removed") } } }
                        else if d.user.asked { Button("Accept request") { Task { await act("/api/social/accept",["id":d.user.id],ok:"You're friends now") } } }
                        else if d.user.requested { Text("Request sent").foregroundStyle(Color.latte) }
                        else { Button("Add friend") { Task { await act("/api/social/request",["username":d.user.username],ok:"Request sent") } } }
                        Menu("Block or report") {
                            Button("Block @\(d.user.username)",role:.destructive) { confirmBlock = true }
                            ForEach(["Harassment","Inappropriate content","Spam","Other"],id:\.self) { r in
                                Button("Report: \(r)") { Task { await act("/api/safety",["action":"report","target":d.user.id,"reason":r,"detail":""],ok:"Report sent. Thank you.") } }
                            }
                        }
                    }
                    if !notice.isEmpty { Text(notice).font(.brew(13)).foregroundStyle(Color.latte) }
                }
                if d.hidden == true {
                    Section { Text(d.user.friend ? "They keep their charts to themselves." : "This profile is private. Become friends to see their charts.").foregroundStyle(Color.latte) }
                } else if let st = d.stats {
                    if let l = d.live {
                        Section("Playing now") {
                            Text("\(l.title) — \(l.artist)").font(.brew(15,"Bold"))
                            if d.user.friend && !d.user.`self` {
                                HStack { ForEach(reactions,id:\.self) { e in Button(e) { Task { await act("/api/social/react",["to":d.user.id,"e":e,"title":l.title,"artist":l.artist],ok:"Sent \(e)") } }.buttonStyle(.borderless).font(.system(size:22)) } }
                            }
                        }
                    }
                    if let m = d.match {
                        Section("Taste match") {
                            Text("\(m)%").font(.brew(30,"ExtraBold")).foregroundStyle(Color.rose)
                            if let a = d.bothArtists, !a.isEmpty { Text("You both listen to " + a.prefix(4).joined(separator:", ") + ".").font(.brew(13)) }
                            if let b = d.both, b.count > 0 { Text("\(b.count) songs in both your libraries").font(.brew(13)).foregroundStyle(Color.latte) }
                        }
                    }
                    Section {
                        Picker("Time",selection:$range) { Text("7 days").tag("week"); Text("30 days").tag("month"); Text("12 months").tag("year"); Text("All").tag("all") }.pickerStyle(.segmented)
                        HStack { stat("\(st.plays)","plays"); stat("\(st.minutes)","minutes"); stat("\(st.songs)","songs") }
                    }
                    if !st.topSongs.isEmpty {
                        Section("Top songs") {
                            ForEach(Array(st.topSongs.enumerated()),id:\.offset) { i,s in
                                let mine = playable(s.title,s.artist)
                                Button { if !mine.isEmpty { p.begin(mine,at:0,from:"@" + d.user.username) } } label: {
                                    HStack { Text("\(i+1)").foregroundStyle(Color.faded).frame(width:22); VStack(alignment:.leading) { Text(s.title).font(.brew(15,"Bold")); Text(s.artist + (mine.isEmpty ? " · not in your library" : "")).font(.brew(12.5)).foregroundStyle(Color.latte) }; Spacer(); Text("\(s.plays ?? 0)").font(.brew(12.5)).foregroundStyle(Color.faded) }
                                }.disabled(mine.isEmpty)
                            }
                        }
                    }
                    if !st.topArtists.isEmpty { Section("Top artists") { ForEach(Array(st.topArtists.enumerated()),id:\.offset) { i,a in HStack { Text("\(i+1)").foregroundStyle(Color.faded).frame(width:22); Text(a.name); Spacer(); Text("\(a.plays)").foregroundStyle(Color.faded) } } } }
                    if !st.topAlbums.isEmpty { Section("Top albums") { ForEach(Array(st.topAlbums.enumerated()),id:\.offset) { i,a in HStack { Text("\(i+1)").foregroundStyle(Color.faded).frame(width:22); VStack(alignment:.leading) { Text(a.title); Text(a.artist).font(.brew(12.5)).foregroundStyle(Color.latte) }; Spacer(); Text("\(a.plays)").foregroundStyle(Color.faded) } } } }
                    if st.plays == 0 { Section { Text(range == "all" ? "Nothing played yet." : "No plays in this time yet. Plays count from Brew 6.7 on.").foregroundStyle(Color.latte) } }
                }
            } else if !error.isEmpty { Text(error).foregroundStyle(Color.rose) } else { ProgressView() }
        }
        .navigationTitle("@" + username).navigationBarTitleDisplayMode(.inline)
        .task(id:range) { await load() }
        .refreshable { await load() }
        .alert("Block @\(username)?",isPresented:$confirmBlock) {
            Button("Block",role:.destructive) { if let id = data?.user.id { Task { await act("/api/safety",["action":"block","target":id],ok:"Blocked") } } }
            Button("Cancel",role:.cancel) { }
        } message: { Text("You stop being friends and can't see or find each other.") }
    }
    private func stat(_ n:String,_ label:String) -> some View {
        VStack(alignment:.leading) { Text(n).font(.brew(20,"ExtraBold")); Text(L(label)).font(.brew(12)).foregroundStyle(Color.latte) }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

/// Listening together on the iPhone: the host sends what plays; a guest plays their own copy of the same song in sync.
@MainActor final class Together:ObservableObject {
    static let shared = Together()
    @Published var id:String?
    @Published var host = false
    @Published var song:String = ""
    @Published var missing = false
    /// (build 26) true while the host's Brew sends its sound live (so a friend without the song can hear it)
    @Published var hostLive = false
    /// (build 27) another of my devices hosts this session (only one device hosts at a time)
    @Published var otherDevice = false
    private var take = false
    private var n = 0
    /// (build 31) the server has live sound on: a guest without the song then asks for the host's sound with each check
    private var canLive = false
    /// (build 31) why the last session ended, when the server said (4 hours, or 15 minutes alone)
    @Published var endedNote = ""
    /// (build 31) minutes left before the 4-hour limit, when under 10; for the host also: nobody else is here yet
    @Published var endsInMin = 0
    @Published var alone = false
    /// (build 31) asked the host for their sound less than 20 seconds ago and it hasn't started yet
    @Published var asking = false
    private var needSince:Date?
    /// (build 30) the session's chat: what cukees.com has, then my own lines that are still on their way
    struct ChatLine:Identifiable,Equatable { let id:String; let mine:Bool; let username:String; let text:String; let pending:Bool }
    @Published var chat:[ChatLine] = []
    private var waiting:[(at:Date,text:String)] = []
    private var served:[[String:Any]] = []
    private var myId = 0
    var myUser:Int { myId }
    /// Sends one line. Returns what went wrong, or nil.
    func say(_ text:String) async -> String? {
        guard let rid = id else { return nil }
        let t = String(text.prefix(240))
        waiting.append((at:Date(),text:t)); showChat(served)
        do { _ = try await API.call("/api/together/\(rid)/chat",["text":t]); await tick(); return nil }
        catch { waiting.removeAll { $0.text == t }; showChat(served); return error.localizedDescription }
    }
    private func showChat(_ lines:[[String:Any]]) {
        served = lines
        var out:[ChatLine] = []
        for c in lines {
            guard let text = c["text"] as? String else { continue }
            let uid = (c["id"] as? NSNumber)?.intValue ?? 0
            let at = (c["at"] as? NSNumber)?.doubleValue ?? 0
            out.append(ChatLine(id:"\(Int(at)):\(uid):\(out.count)",mine:myId != 0 && uid == myId,username:c["username"] as? String ?? "",text:text,pending:false))
        }
        let now = Date()
        waiting.removeAll { w in now.timeIntervalSince(w.at) > 8 || out.contains { $0.mine && $0.text == w.text } }
        for (i,w) in waiting.enumerated() {
            out.append(ChatLine(id:"w\(Int(w.at.timeIntervalSince1970 * 1000)):\(i)",mine:true,username:"",text:w.text,pending:true))
        }
        if out != chat { chat = out }
    }
    private func clearChat() { chat = []; waiting = []; served = []; wishes = []; canWish = false; wishSig = ""; wishNext = nil; wishAsked = false; knowsWishes = false }
    // ---------------- (1.2) wishes: what plays next is voted on ----------------
    struct Wish:Identifiable,Equatable { let id:String; let title:String; let artist:String; let by:String; let votes:Int; let mine:Bool; let have:Bool? }
    @Published var wishes:[Wish] = []
    /// the host takes wishes; and cukees.com knows about them at all
    @Published var canWish = false
    @Published var knowsWishes = false
    private var wishSig = "", wishNext:String?, wishAsked = false, wishBusy = false, wishWaited = false
    private func sendWish(_ b:[String:Any]) async -> String? {
        guard let rid = id else { return nil }
        do { _ = try await API.call("/api/together/\(rid)/wish",b); poke(); return nil } catch { return error.localizedDescription }
    }
    func wish(_ title:String,_ artist:String) async -> String? { await sendWish(["add":["title":title,"artist":artist]]) }
    func vote(_ w:Wish) async -> String? { await sendWish(["vote":w.id,"on":!w.mine]) }
    func allowWishes(_ on:Bool) async -> String? { wishSig = ""; return await sendWish(["open":on]) }
    private func showWishes(_ j:[String:Any],_ p:Player,_ rid:String) {
        guard let on = j["wish"] as? Bool else { return }   // an older cukees.com
        if !knowsWishes { knowsWishes = true }
        let l = (j["wishes"] as? [[String:Any]] ?? []).compactMap { w -> Wish? in
            guard let fp = w["fp"] as? String, let t = w["title"] as? String else { return nil }
            return Wish(id:fp,title:t,artist:w["artist"] as? String ?? "",by:w["by"] as? String ?? "",votes:(w["votes"] as? NSNumber)?.intValue ?? 0,mine:w["mine"] as? Bool ?? false,have:w["have"] as? Bool)
        }
        if l != wishes { wishes = l }; if on != canWish { canWish = on }
        guard host, !otherDevice, !wishBusy, on || !wishAsked else { return }
        // the host's Brew: suggests its next songs, looks wishes up in this library, and puts the winner next
        func mine(_ w:Wish) -> Song? { mySongs(p,nk(w.title) + "|" + nk(w.artist),length:0).first }
        let cur = (j["song"] as? [String:Any])?["fp"] as? String ?? ""
        var ask = [String:Any]()
        let new = l.filter { $0.have == nil }
        if !new.isEmpty { ask["have"] = new.filter { mine($0) != nil }.map(\.id); ask["no"] = new.filter { mine($0) == nil }.map(\.id) }
        if !cur.isEmpty, l.contains(where:{ $0.id == cur }) { ask["done"] = cur }
        let next = Array(p.queue.dropFirst(p.index + 1).prefix(4)), sig = cur + "|\(next.isEmpty)"
        if !next.isEmpty && sig != wishSig { wishSig = sig; ask["offer"] = next.map { ["title":$0.title,"artist":$0.artist] } }
        if !ask.isEmpty { wishBusy = true; wishAsked = true; Task { _ = await sendWish(ask); wishBusy = false } }
        let best = l.first { $0.votes > 0 && $0.have != false && $0.id != cur }
        if let best, let s = mine(best), s.id != p.current?.id { if wishNext != s.id { wishWaited = p.putNext(s,insteadOf:wishWaited ? nil : wishNext); wishNext = s.id } } else if let was = wishNext, best == nil || was == p.current?.id { wishNext = nil }
    }
    /// this app's own id, so cukees.com can tell my devices apart
    static let device:String = { let c = Array("abcdefghijklmnopqrstuvwxyz0123456789"); return String((0..<16).map { _ in c[Int.random(in:0..<c.count)] }) }()
    /// "Host from here": this iPhone takes over from my other device
    func hostHere() { otherDevice = false; take = true; sent = nil; Task { await tick() } }
    weak var player:Player?
    private var timer:Timer?
    private var sent:[String:Any]?
    private var sentAt = Date.distantPast
    private var lastKey = ""
    func start(_ p:Player) async {
        player = p
        guard let data = try? await API.call("/api/together",[:]),
              let j = try? JSONSerialization.jsonObject(with:data) as? [String:Any], let rid = j["id"] as? String else { return }
        begin(rid,host:true)
    }
    func join(_ rid:String) { begin(rid,host:false) }
    /// (6.9 build 25) Came through an invite link: the server lets this account in (also when it isn't the host's friend), then join.
    func joinLink(_ rid:String) async {
        guard (try? await API.call("/api/together/\(rid)/join",[:])) != nil else { return }
        join(rid)
    }
    private func begin(_ rid:String,host:Bool) {
        timer?.invalidate(); id = rid; self.host = host; sent = nil; lastKey = ""; otherDevice = false; take = false; endedNote = ""; alone = false; endsInMin = 0; clearChat()
        kick = true; gotAt = .distantPast; lastAsk = ""; lastSong = nil
        LiveHost.shared.player = player
        timer = Timer.scheduledTimer(withTimeInterval:host ? 1.5 : 2.5,repeats:true) { [weak self] _ in Task { @MainActor in await self?.tick() } }
        Task { await tick() }
    }
    func leave() {
        if let rid = id { Task { _ = try? await API.call("/api/together/\(rid)/leave",[:]) } }
        timer?.invalidate(); timer = nil; id = nil; song = ""; missing = false; hostLive = false; otherDevice = false
        clearChat(); endCopies()
        if player?.notice?.hasPrefix("The host controls") == true { player?.notice = nil }
        LiveSound.shared.stop(); LiveHost.shared.stop(tell:false) // the session ends anyway
    }
    /// (build 32) listening to someone else's session (the host picks the music)
    var following:Bool { id != nil && !host }
    /// (build 32) the session changed (word from cukees.com over the open connection): look now, not at the next check
    func poke() { kick = true; Task { await tick() } }
    private var ticking = false, tickAgain = false
    private func tick() async {
        if ticking { tickAgain = true; return }
        ticking = true
        await tick1()
        ticking = false
        if tickAgain { tickAgain = false; await tick() }
    }
    /// (build 32) the host's shared copy of the song that plays, when this phone doesn't have it
    @Published var copy = false
    /// (build 33) who is in the session, and who hosts
    struct Member:Identifiable,Equatable { let id:Int; let username:String; let animal:String?; let av:Int }
    @Published var members:[Member] = []
    @Published var hostId = 0
    var hostName:String { members.first { $0.id == hostId }?.username ?? "" }
    /// (build 33) the copy is slow to load (bad Wi-Fi): live sound plays while the whole file is fetched, then the file takes over
    @Published var bridging = false
    /// (build 40) how much of the host's copy is here, 0 to 1, while this iPhone waits for it; -1 when it isn't waiting
    @Published var gettingPart = -1.0
    private var wantFp = "", liveFallback = false
    /// (build 40) the connection is too slow for listening together to feel right: said once in a while as a note,
    /// and shown in the session for as long as it lasts
    @Published var slowNet = false
    private var slowHits = 0, waitSince:Date?, slowSaid = Date.distantPast
    private func judgeConnection(_ p:Player) {
        if wantFp.isEmpty { waitSince = nil } else if waitSince == nil { waitSince = Date() }
        let waiting = waitSince.map { Date().timeIntervalSince($0) > 8 } ?? false // a copy that takes more than 8 seconds
        let bad = waiting || (!host && lag > 0.5)                                  // or answers that take more than a second
        slowHits = bad ? min(slowHits + 1,4) : max(slowHits - 1,0)
        let slow = waiting || slowHits >= 2
        if slow != slowNet { slowNet = slow }
        if slow, Date().timeIntervalSince(slowSaid) > 90 { slowSaid = Date(); p.note(waiting ? "Slow connection: the host's song is taking a while to arrive." : "Slow connection: listening together may lag.") }
    }
    private var bridge = Set<String>(), slowSince:Date?, reload = ""
    private var localCopy = [String:(url:URL,type:String)](), fetchFailed = [String:Date]()
    private var shareTries = [String:Int]()
    private var files = [String:String]()
    private var fetching = Set<String>()
    private var shareFailed = [String:Date]()
    private var activeCopy:Task<Void,Never>?
    private var activeFP:String?
    private var uploadID = UUID()
    private func cancelShare() {
        uploadID = UUID()
        activeCopy?.cancel()
        activeCopy = nil
        activeFP = nil
    }
    private var extraFor = ""
    private var extrasDone = Set<String>(), firstSeen = [String:Date]()
    /// (6.10) what cukees.com allows for one shared copy (it says so with every answer)
    private var limBytes = 70 * 1024 * 1024, limSeconds = 600.0
    /// (6.10) how old an answer is when it arrives: half of the measured round trip (it was a fixed quarter second)
    private var lag = 0.1
    private var nudgedAt = Date.distantPast, nudges = 0, nudgeSong = ""
    /// (6.10) My songs by title and artist, built once per library size (the whole library was filtered on every check).
    private var mineIndex = [String:[Song]](), mineCount = -1
    private func mySongs(_ p:Player,_ key:String,length:Double) -> [Song] {
        if mineCount != p.songs.count { mineCount = p.songs.count; mineIndex = Dictionary(grouping:p.songs,by:{ nk($0.title) + "|" + nk($0.artist) }) }
        return mineIndex[key] ?? [] // the same title and the same artist is the same song (build 37: no length check)
    }
    /// (build 37) Events first: cukees.com says "together" over the live connection when the session changes (poke).
    /// While that connection is up, the check every 1.5 or 2.5 seconds doesn't ask the server; every 8 seconds it does.
    static var liveUp = false
    private var kick = true, gotAt = Date.distantPast, lastAsk = "", lastSong:[String:Any]?, lastNow = 0.0, lastXfp:String?
    private func quiet(_ ask:String) -> Bool {
        if Together.liveUp && !kick && Date().timeIntervalSince(gotAt) < 8 && ask == lastAsk { return true }
        kick = false; lastAsk = ask; return false
    }
    private func tick1() async {
        guard let rid = id, let p = player else { return }
        judgeConnection(p)
        do {
            let data:Data
            if host && otherDevice { if quiet("") { return }; data = try await API.call("/api/together/\(rid)") }
            else if host {
                var s:[String:Any]? = nil
                if let cur = p.current {
                    s = ["title":cur.title,"artist":cur.artist,"dur":p.duration,"pos":p.seconds,"playing":p.playing]
                    // (build 35) a song from the library on cukees.com: its id, so friends play it from storage (no upload)
                    if !cur.akey.isEmpty && !MyMusic.isLocal(cur.id) { s?["tid"] = cur.id }
                    if p.queue.indices.contains(p.index + 1) { let nx = p.queue[p.index + 1]
                        var next:[String:Any] = ["title":nx.title,"artist":nx.artist]
                        if !nx.akey.isEmpty && !MyMusic.isLocal(nx.id) { next["tid"] = nx.id }
                        s?["next"] = next } // (build 32) friends fetch it early
                }
                let old = sent
                let expect = (old?["pos"] as? Double ?? 0) + ((old?["playing"] as? Bool ?? false) ? Date().timeIntervalSince(sentAt) : 0)
                let changed = (old == nil) != (s == nil) || (s?["title"] as? String) != (old?["title"] as? String) || (s?["artist"] as? String) != (old?["artist"] as? String) || (s?["playing"] as? Bool) != (old?["playing"] as? Bool) || abs((s?["pos"] as? Double ?? 0) - expect) > 1.2
                if changed || Date().timeIntervalSince(sentAt) > 8 { let value:Any = s != nil ? s! : NSNull(); n = max(Int(Date().timeIntervalSince1970 * 1000),n + 1)
                    let t = take; take = false
                    kick = false
                    data = try await API.call("/api/together/\(rid)",["song":value,"n":n,"dev":Together.device,"take":t]); sent = s; sentAt = Date() } // n only goes up: a late message can't bring an old song back
                else { if quiet("") { return }; data = try await API.call("/api/together/\(rid)") }
            } else { let asked = Date(), ask = missing && !song.isEmpty ? (bridging ? "?need=2" : "?need=1") : ""
                if quiet(ask) { // nothing new: keep the place from what the session last said
                    if let s = lastSong, let t = s["title"] as? String, let a = s["artist"] as? String { follow(p,s,t,a,now:lastNow + Date().timeIntervalSince(gotAt) * 1000,rid:rid,xfp:lastXfp) }
                    return }
                data = try await API.call("/api/together/\(rid)" + ask)
                lag = SessionSync.lag(roundTrip:Date().timeIntervalSince(asked)) } // "I don't have this song": the host shares a copy; (build 33) 2 = "and live sound meanwhile"
            guard let j = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { return }
            gotAt = Date(); lastSong = j["song"] as? [String:Any]; lastNow = j["now"] as? Double ?? Date().timeIntervalSince1970 * 1000; lastXfp = j["xfp"] as? String
            canLive = j["canLive"] as? Bool ?? false
            if let lim = j["lim"] as? [String:Any] {
                if let mb = (lim["mb"] as? NSNumber)?.intValue, mb > 0 { limBytes = mb * 1024 * 1024 }
                if let sec = (lim["sec"] as? NSNumber)?.doubleValue, sec > 0 { limSeconds = sec }
            }
            files = (j["files"] as? [String:String]) ?? [:]
            hostId = (j["host"] as? NSNumber)?.intValue ?? 0
            let ppl = (j["members"] as? [[String:Any]] ?? []).compactMap { m -> Member? in
                guard let i = (m["id"] as? NSNumber)?.intValue, let u = m["username"] as? String else { return nil }
                return Member(id:i,username:u,animal:m["animal"] as? String,av:(m["av"] as? NSNumber)?.intValue ?? 0)
            }
            if ppl != members { members = ppl }
            alone = host && (j["alone"] as? Bool ?? false)
            if let ends = (j["endsAt"] as? NSNumber)?.doubleValue, let now = (j["now"] as? NSNumber)?.doubleValue, ends - now < 10 * 60e3 { endsInMin = max(1,Int(((ends - now) / 60e3).rounded())) } else { endsInMin = 0 }
            if let s = j["song"] as? [String:Any], let t = s["title"] as? String, let a = s["artist"] as? String {
                song = "\(t) — \(a)"
                if !host { follow(p,s,t,a,now:j["now"] as? Double ?? Date().timeIntervalSince1970 * 1000,rid:rid,xfp:j["xfp"] as? String) }
                else if !otherDevice {
                    // (build 35) with friends in the session the copies go up at once, not only after someone asked
                    if members.count > 1 || (j["needLive"] as? Bool ?? false) {
                        shareCopies(p,s,rid:rid)
                    } else { cancelShare() }
                    if members.count > 1, let fp = s["fp"] as? String { sendExtras(p,fp:fp,key:nk(t) + "|" + nk(a),rid:rid) }
                }
            } else { cancelShare(); song = ""; missing = false; copy = false }
            // (build 33) the copy streams but doesn't play (slow Wi-Fi): fetch the whole file, live sound meanwhile
            let curFp = (j["song"] as? [String:Any])?["fp"] as? String ?? ""
            let hostPlays = (j["song"] as? [String:Any])?["playing"] as? Bool ?? false
            if !host, copy, hostPlays, !curFp.isEmpty, p.current?.id == "tog:" + curFp, TempSongs.audio["tog:" + curFp]?.isFileURL != true, p.waiting {
                if slowSince == nil { slowSince = Date() }
                if Date().timeIntervalSince(slowSince!) > 2.5, !bridge.contains(curFp) { bridge.insert(curFp); p.drive { p.pauseForHandoff() } }
            } else { slowSince = nil }
            // (6.10) a copy that streams well is not fetched a second time as a file (it was: the same song twice over the network)
            if bridge.contains(curFp), let path = files[curFp], let u = URL(string:path,relativeTo:API.root)?.absoluteURL { fetchCopy(curFp,u,p:p) }
            let nowBridging = !host && copy && bridge.contains(curFp)
            if nowBridging != bridging { bridging = nowBridging }
            // (build 26) live sound: without the song on this phone, hear the host's sound instead of silence
            guard id == rid else { return }
            if let me = (j["me"] as? NSNumber)?.intValue { myId = me }
            showChat(j["chat"] as? [[String:Any]] ?? [])
            showWishes(j,p,rid)
            let live = j["live"] as? String
            hostLive = live != nil
            let needing = !host && canLive && missing && !song.isEmpty
            if needing { if needSince == nil { needSince = Date() } } else { needSince = nil }
            asking = needing && live == nil && Date().timeIntervalSince(needSince ?? Date()) < 20
            LiveSound.shared.sync(room:rid,live:live,want:!host && missing && !song.isEmpty && (!copy || bridging) && gettingPart < 0 && (liveFallback || bridging)) // (build 32) live sound only until the copy plays
            let cur = (j["song"] as? [String:Any])?["fp"] as? String ?? ""
            if host { LiveHost.shared.sync(room:rid,canLive:(j["canLive"] as? Bool ?? false) && !otherDevice,need:(j["needLive"] as? Bool ?? false) && (files[cur] == nil || (j["wantLive"] as? Bool ?? false))) } // (build 27) friends hear this iPhone; (build 31) only while one needs it
        } catch let e as NSError where e.code == 409 && host {
            if !otherDevice { otherDevice = true; cancelShare(); LiveHost.shared.stop(tell:false) } // another of my devices hosts: just look
        } catch {
            let code = (error as NSError).code
            if code == 404 || code == 403 {
                let said = error.localizedDescription
                endedNote = said.contains("4 hours") || said.contains("15 minutes") ? said : ""
                timer?.invalidate(); timer = nil; id = nil; song = ""; missing = false; hostLive = false; alone = false; endsInMin = 0; clearChat(); LiveSound.shared.stop(); LiveHost.shared.stop(tell:false)
                endCopies()
            }
        }
    }
    private func follow(_ p:Player,_ s:[String:Any],_ title:String,_ artist:String,now:Double,rid:String,xfp:String?) {
        let key = nk(title) + "|" + nk(artist)
        let mine = mySongs(p,key,length:(s["dur"] as? NSNumber)?.doubleValue ?? 0)
        let playing = s["playing"] as? Bool ?? false
        let at = s["at"] as? Double ?? now, pos = s["pos"] as? Double ?? 0
        let want = pos + (playing ? max(0,(now - at) / 1000) + lag : 0)
        let fp = s["fp"] as? String ?? ""
        prefetch(s["next"] as? [String:Any],p:p)
        // (build 32) no copy here: the host's shared copy (with its cover and lyrics), else silence until it's there
        var pick = mine.first
        var waitingFor = ""
        if pick == nil, !fp.isEmpty, files[fp] != nil || localCopy[fp] != nil { // (build 33) or the file kept from earlier in this session
            // (6.10) the sound doesn't wait for the cover and lyrics any more (it waited up to 2 seconds): they are
            // asked for at once and appear on the playing song when they arrive
            if xfp == fp { extras(fp,rid:rid,p:p) }
            /* (build 40) The whole file first, then it plays. A copy used to start while it was still arriving: on
               anything but a perfect connection it stuttered, fell behind the host and was thrown forward again.
               Now the file is fetched completely (the session says how far it is), and then starts at the host's
               place from this iPhone's own storage, where nothing can stall. The next song is fetched while this one
               plays, so only the first song of a session, or a sudden change, has to wait. */
            if localCopy[fp] == nil {
                waitingFor = fp
                if let path = files[fp], let u = URL(string:path,relativeTo:API.root)?.absoluteURL { fetchCopy(fp,u,p:p) }
                if let cur = p.current?.id, cur.hasPrefix("tog:"), cur != "tog:" + fp, p.playing { p.drive { p.pauseForHandoff() } } // the song before must not go on
            } else { pick = tempSong(fp,s,path:"") }
        }
        if wantFp != waitingFor { wantFp = waitingFor; gettingPart = waitingFor.isEmpty ? -1 : 0 }
        // (build 40) live sound is the fallback for a song no copy can be made of (too long, too big, the host's Brew
        // can't read it): only when no copy has shown up 12 seconds after the song came, never while one is on its way
        if pick == nil, !fp.isEmpty, mine.isEmpty { if firstSeen[fp] == nil { firstSeen[fp] = Date() } }
        liveFallback = pick == nil && waitingFor.isEmpty && !fp.isEmpty && Date().timeIntervalSince(firstSeen[fp] ?? Date()) > 12
        copy = mine.isEmpty && pick != nil
        if key != lastKey { lastKey = key; missing = mine.isEmpty; if mine.isEmpty && p.playing && p.current?.id != pick?.id { p.drive { p.pauseForHandoff() } } }
        guard let song = pick else { return }
        if bridge.contains(fp) && song.id.hasPrefix("tog:") { return } // (build 33) live sound plays until the whole file is here
        if p.current?.id != song.id || reload == fp { reload = ""; nudgedAt = Date()
            // (6.10) the host is paused: the song is loaded at its place and stays silent (it sounded for a moment before)
            p.drive { p.begin([song],at:0,from:"Listening together",position:want); if !playing { p.pauseForHandoff() } }
            return }
        // (6.10) a gap over 0.75 s is closed at once (was 1.2 s); a small one at most every 5 seconds and never while loading
        // (build 46) a jump in the host's copy takes a moment to land, and the music stood still for that moment: the
        // song was behind again, was corrected again 5 to 10 seconds later, and so on (a stutter every 10 seconds).
        // Now a jump aims ahead by the time the last one took, and one song gets at most three small corrections.
        let off = abs(p.seconds - want), small = off <= 0.75
        if nudgeSong != song.id { nudgeSong = song.id; nudges = 0 }
        if SessionSync.shouldSeek(off:off,playing:playing,sinceLast:Date().timeIntervalSince(nudgedAt),loading:playing && p.waiting), !(small && playing && nudges >= 3) {
            nudgedAt = Date(); if small && playing { nudges += 1 }
            let lead = playing ? min(1.5,p.seekTook) : 0
            p.drive { p.seek(want + lead) }
        }
        if playing != p.playing { p.drive { p.toggle() } }
    }
    private static let tempDir:URL = {
        let u = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Listening together",isDirectory:true)
        try? FileManager.default.removeItem(at:u) // (6.10) copies left by a session that ended with the app (it was closed or crashed)
        try? FileManager.default.createDirectory(at:u,withIntermediateDirectories:true)
        return u
    }()
    /// A song that plays for a moment: the host's copy. Its sound is the file fetched early, or the signed link.
    private func tempSong(_ fp:String,_ s:[String:Any],path:String) -> Song {
        let sid = "tog:" + fp, hex = String(fp.dropFirst(2))
        if let local = localCopy[fp], player?.current?.id != sid || TempSongs.audio[sid] == nil { TempSongs.audio[sid] = local.url; TempSongs.mime[sid] = local.type }
        if TempSongs.audio[sid] == nil, !path.isEmpty, let u = URL(string:path,relativeTo:API.root)?.absoluteURL { TempSongs.audio[sid] = u }
        let meta = Song.Meta(title:s["title"] as? String,artist:s["artist"] as? String,album:(s["album"] as? String).flatMap { $0.isEmpty ? nil : $0 },lyricsOffset:nil)
        return Song(id:sid,akey:"",cover:TempSongs.art["tog_" + hex] != nil ? "tog_" + hex : nil,m:meta,addedAt:nil,updated:nil,video:nil,hasLyrics:TempSongs.lyrics[sid] != nil)
    }
    /// The next song's copy, fetched whole while this one plays, so it starts at once.
    private func prefetch(_ next:[String:Any]?,p:Player) {
        guard let next, let fp = next["fp"] as? String, let path = files[fp], localCopy[fp] == nil,
              let url = URL(string:path,relativeTo:API.root)?.absoluteURL else { return }
        let key = nk(next["title"] as? String ?? "") + "|" + nk(next["artist"] as? String ?? "")
        if !mySongs(p,key,length:(next["dur"] as? NSNumber)?.doubleValue ?? 0).isEmpty { return } // I have that one myself
        fetchCopy(fp,url,p:p)
    }
    /// (build 33) One shared copy as a whole file on this phone, kept until the session ends. A failed download is tried again.
    private func fetchCopy(_ fp:String,_ url:URL,p:Player) {
        guard localCopy[fp] == nil, !fetching.contains(fp), Date() > (fetchFailed[fp] ?? .distantPast) else { return }
        fetching.insert(fp)
        let rid = id
        Task {
            defer { fetching.remove(fp) }
            var req = URLRequest(url:url); req.timeoutInterval = 25
            let got = try? await Together.download(req) { part in Task { @MainActor [weak self] in if let self, self.wantFp == fp, part > self.gettingPart { self.gettingPart = part } } }
            guard let (tmp,res) = got, (res as? HTTPURLResponse)?.statusCode == 200, id == rid else { if let got { try? FileManager.default.removeItem(at:got.0) }; fetchFailed[fp] = Date().addingTimeInterval(3); return }
            let type = (res as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Type")?.split(separator:";").first.map(String.init) ?? "audio/mpeg"
            let ext = ["audio/mpeg":"mp3","audio/mp4":"m4a","audio/x-m4a":"m4a","audio/aac":"aac","audio/flac":"flac","audio/x-flac":"flac","audio/wav":"wav","audio/x-wav":"wav","audio/wave":"wav","audio/ogg":"ogg"][type] ?? "audio"
            let dest = Together.tempDir.appendingPathComponent(String(fp.dropFirst(2)) + "." + ext)
            try? FileManager.default.removeItem(at:dest)
            guard (try? FileManager.default.moveItem(at:tmp,to:dest)) != nil else { return }
            localCopy[fp] = (dest,type)
            let sid = "tog:" + fp
            if bridge.contains(fp) { // the file takes over from live sound
                bridge.remove(fp); TempSongs.audio[sid] = dest; TempSongs.mime[sid] = type; reload = fp; poke()
            } else if p.current?.id != sid { TempSongs.audio[sid] = dest; TempSongs.mime[sid] = type } // not while it streams already
            if wantFp == fp { poke() } // (build 40) it was being waited for: start it now, not at the next check
        }
    }
    /// (build 40) Fetches a file and says how far it is. The file is moved aside before the system removes it.
    private final class Hold:@unchecked Sendable { var watch:NSKeyValueObservation? }
    nonisolated private static func download(_ req:URLRequest,progress:@escaping @Sendable (Double) -> Void) async throws -> (URL,URLResponse) {
        try await withCheckedThrowingContinuation { (cont:CheckedContinuation<(URL,URLResponse),Error>) in
            let hold = Hold()
            let task = URLSession.shared.downloadTask(with:req) { tmp,res,err in
                hold.watch = nil
                guard let tmp, let res else { cont.resume(throwing:err ?? URLError(.badServerResponse)); return }
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                do { try FileManager.default.moveItem(at:tmp,to:keep); cont.resume(returning:(keep,res)) } catch { cont.resume(throwing:error) }
            }
            hold.watch = task.progress.observe(\.fractionCompleted) { p,_ in progress(p.fractionCompleted) }
            task.resume()
        }
    }
    /// The host's cover and lyrics for the shared copy (the same ones the computer's session box shows).
    private func extras(_ fp:String,rid:String,p:Player) {
        guard extraFor != fp else { return }
        extraFor = fp
        Task {
            defer { extrasDone.insert(fp); poke() }
            guard let d = try? await API.call("/api/together/\(rid)/extra"), let j = try? JSONSerialization.jsonObject(with:d) as? [String:Any], j["fp"] as? String == fp else { extraFor = ""; return }
            let hex = String(fp.dropFirst(2)), sid = "tog:" + fp
            if let c = j["cover"] as? String, let comma = c.firstIndex(of:","), let img = Data(base64Encoded:String(c[c.index(after:comma)...])) {
                let f = Together.tempDir.appendingPathComponent(hex + ".jpg")
                if (try? img.write(to:f)) != nil { TempSongs.art["tog_" + hex] = f }
            }
            if let ly = j["lyrics"] as? [String:Any], let lines = ly["lines"] as? [[String:Any]] {
                let model:[[String:Any]] = lines.map { l in
                    var line:[String:Any] = ["text":l["x"] as? String ?? ""]
                    if let t = l["t"] as? Double { line["start"] = t }
                    if let w = l["w"] as? [[Any]] {
                        let words:[[String:Any]] = w.compactMap { (a:[Any]) -> [String:Any]? in
                            guard a.count >= 3, let st = (a[0] as? NSNumber)?.doubleValue, let en = (a[1] as? NSNumber)?.doubleValue else { return nil }
                            return ["text":a[2] as? String ?? "","start":st,"end":en,"space":true]
                        }
                        line["words"] = words
                    }
                    return line
                }
                TempSongs.lyrics[sid] = try? JSONSerialization.data(withJSONObject:["model":["synced":ly["synced"] as? Bool ?? false,"lines":model]])
            }
            // show them on the song that plays now
            if let cur = p.current, cur.id == sid {
                let fresh = Song(id:sid,akey:"",cover:TempSongs.art["tog_" + hex] != nil ? "tog_" + hex : nil,m:cur.m,addedAt:nil,updated:nil,video:nil,hasLyrics:TempSongs.lyrics[sid] != nil)
                if p.queue.indices.contains(p.index) && p.queue[p.index].id == sid { p.queue[p.index] = fresh }
                p.current = fresh
            }
        }
    }
    /// (build 32) hosting from this iPhone: upload the song that plays (and the next one) for friends without it.
    private func shareCopies(_ p:Player,_ s:[String:Any],rid:String) {
        let jobs:[(String?,Song?)] = [(s["fp"] as? String,p.current),(((s["next"] as? [String:Any])?["fp"]) as? String,p.queue.indices.contains(p.index + 1) ? p.queue[p.index + 1] : nil)]
        guard songFpKey(p.current) == nk(s["title"] as? String ?? "") + "|" + nk(s["artist"] as? String ?? "") else { return }
        let current = jobs[0].0
        if let active = activeFP {
            if active == current || (active == jobs[1].0 && current.flatMap({ files[$0] }) != nil) { return }
            cancelShare()
        }
        for (index,job) in jobs.enumerated() {
            let (fp,song) = job
            if index == 1 {
                guard let current, files[current] != nil,
                      let nx = s["next"] as? [String:Any],
                      songFpKey(song) == nk(nx["title"] as? String ?? "") + "|" + nk(nx["artist"] as? String ?? "") else { return }
            }
            guard let fp, let song, files[fp] == nil, Date() > (shareFailed[fp] ?? .distantPast) else { continue }
            let tries = shareTries[fp] ?? 0
            let local = MyMusic.shared.file(song.id) ?? Downloads.shared.file(song.id)?.url
            // (6.10) at most 70 MB and 10 minutes per copy (the numbers come from cukees.com); anything else plays as live sound
            let length = fp == (s["fp"] as? String) ? p.duration : (song.m.duration ?? 0)
            guard length <= limSeconds else { shareFailed[fp] = Date().addingTimeInterval(300); continue }
            guard let local, let size = (try? FileManager.default.attributesOfItem(atPath:local.path))?[.size] as? Int, size > 0, size <= limBytes else { shareFailed[fp] = Date().addingTimeInterval(300); continue } // not on this phone: live sound plays instead
            activeFP = fp
            let ext = local.pathExtension.lowercased()
            let type = ["mp3":"audio/mpeg","m4a":"audio/mp4","aac":"audio/aac","flac":"audio/flac","wav":"audio/wav","aif":"audio/aiff","aiff":"audio/aiff","caf":"audio/x-caf","mp4":"audio/mp4","alac":"audio/mp4"][ext] ?? "audio/mpeg"
            var req = URLRequest(url:URL(string:"/api/together/\(rid)/file?fp=" + (fp.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? fp) + "&dur=\(Int(length.rounded()))",relativeTo:API.root)!.absoluteURL)
            req.httpMethod = "PUT"; req.setValue("1",forHTTPHeaderField:"X-Brew"); req.setValue(type,forHTTPHeaderField:"Content-Type")
            req.networkServiceType = .background
            let token = UUID()
            uploadID = token
            activeCopy = Task(priority:.utility) {
                defer {
                    if self.uploadID == token { self.activeFP = nil; self.activeCopy = nil }
                }
                let code = ((try? await URLSession.shared.upload(for:req,fromFile:local))?.1 as? HTTPURLResponse)?.statusCode ?? 0
                // (build 33) a dropped connection is tried again soon; only a real "no" waits five minutes
                guard !Task.isCancelled, token == uploadID, id == rid, host, !otherDevice else { return }
                if code == 200 {
                    shareTries[fp] = nil
                    shareFailed[fp] = Date().addingTimeInterval(3)
                    poke()
                }
                else if [400,403,413,415].contains(code) || tries >= 5 { shareFailed[fp] = Date().addingTimeInterval(300) }
                else { shareTries[fp] = tries + 1; shareFailed[fp] = Date().addingTimeInterval([2,5,12,25,40][min(tries,4)]) }
            }
            return
        }
    }
    /// (build 35) The host's phone tells the session the moment something happens (pause, play, a jump, another song),
    /// not at the next check, and drops the live sound that was still waiting to be sent.
    func hostNow(flush:Bool) {
        guard id != nil, host, !otherDevice else { return }
        if flush { BrewAudioDevice.shared.outgoing.clear() }
        poke()
    }
    /// (build 35) The cover and the lyrics of what this iPhone plays, for the friends in the session (once per song).
    private var xSent = ""
    private func sendExtras(_ p:Player,fp:String,key:String,rid:String) {
        // (6.10) only when this iPhone plays the song the session shows (the check compared the song with itself)
        guard xSent != fp, let song = p.current, songFpKey(song) == key else { return }
        xSent = fp
        let id = song.id, coverAt = Cover.url(song,large:true) ?? Cover.url(song,large:false), has = song.hasLyrics == true
        Task {
            var body:[String:Any] = ["fp":fp,"dev":Together.device]
            if let u = coverAt, let raw = u.isFileURL ? (try? Data(contentsOf:u)) : (try? await URLSession.shared.data(from:u))?.0, let pic = Together.coverData(raw) { body["cover"] = pic }
            if has {
                var data:Data? = MyMusic.isLocal(id) ? MyMusic.lyrics(id) : try? await API.call(API.lyricsPath(id))
                if data == nil { data = Downloads.localLyrics(id) }
                if let data, let model = (try? JSONDecoder().decode(Lyrics.self,from:data))?.model {
                    let lines:[[String:Any]] = model.lines.prefix(600).compactMap { l in
                        let text = l.text.trimmingCharacters(in:.whitespacesAndNewlines)
                        guard !text.isEmpty else { return nil }
                        var line:[String:Any] = ["x":text]
                        if let st = l.start { line["t"] = st }
                        if let ws = l.words, !ws.isEmpty {
                            let w:[[Any]] = ws.prefix(80).compactMap { w in guard let s = w.start else { return nil }; return [s,w.end ?? s + 0.3,w.text] }
                            if !w.isEmpty { line["w"] = w }
                        }
                        return line
                    }
                    if !lines.isEmpty { body["lyrics"] = ["synced":model.synced == true,"lines":lines] }
                }
            }
            guard self.id == rid, xSent == fp, p.current?.id == id, body["cover"] != nil || body["lyrics"] != nil else { if xSent == fp && p.current?.id != id { xSent = "" }; return }
            if (try? await API.call("/api/together/\(rid)/extra",body,method:"PUT")) == nil, xSent == fp { xSent = "" }
        }
    }
    private func songFpKey(_ s:Song?) -> String { s.map { nk($0.title) + "|" + nk($0.artist) } ?? "" }
    /// A cover as a small picture the server takes: square, at most 720 px, a JPEG under about 290 KB.
    nonisolated static func coverData(_ raw:Data) -> String? {
        guard let img = UIImage(data:raw), img.size.width > 0, img.size.height > 0 else { return nil }
        let side = min(720,min(img.size.width,img.size.height)), s = min(img.size.width,img.size.height), k = side / s
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let sq = UIGraphicsImageRenderer(size:CGSize(width:side,height:side),format:f).image { _ in
            img.draw(in:CGRect(x:(side - img.size.width * k) / 2,y:(side - img.size.height * k) / 2,width:img.size.width * k,height:img.size.height * k))
        }
        for q in [0.86,0.75,0.6,0.45] as [CGFloat] { if let d = sq.jpegData(compressionQuality:q), d.count < 290_000 { return "data:image/jpeg;base64," + d.base64EncodedString() } }
        return nil
    }
    private func endCopies() {
        xSent = ""
        copy = false; files = [:]; extraFor = ""; cancelShare(); shareFailed.removeAll(); shareTries.removeAll()
        bridge.removeAll(); bridging = false; slowSince = nil; reload = ""; wantFp = ""; gettingPart = -1; liveFallback = false; slowNet = false; slowHits = 0; waitSince = nil; localCopy.removeAll(); fetchFailed.removeAll(); members = []; hostId = 0
        player?.dropSessionCopy() // (build 39) the host's song is gone from the player, not only paused
        extrasDone.removeAll(); firstSeen.removeAll(); nudgedAt = .distantPast; lag = 0.1; mineCount = -1
        TempSongs.clear()
        try? FileManager.default.removeItem(at:Together.tempDir)
        try? FileManager.default.createDirectory(at:Together.tempDir,withIntermediateDirectories:true)
    }
}
