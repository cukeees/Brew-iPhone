import SwiftUI
import SafariServices
import CoreSpotlight

@main
struct BrewApp: App {
    @UIApplicationDelegateAdaptor(BrewDelegate.self) private var delegate // (1.1) downloads and notifications while Brew is closed
    @StateObject private var player = Player.main
    // (6.3) the look: picking another one redraws every screen in its colours (the music keeps playing)
    @AppStorage(BrewLook.appliedKey) private var look = BrewLook.current.rawValue
    var body: some Scene {
        WindowGroup {
            Root().id(look).environmentObject(player).preferredColorScheme(BrewLook.current.light ? .light : .dark)
                .tint(.rose).font(.brew(15)).foregroundStyle(Color.cream)
                .onAppear { BrewNotes.shared.player = player; DuelRoom.shared.player = player; if !BrewNotes.shared.pending.isEmpty { let k = BrewNotes.shared.pending; BrewNotes.shared.pending = ""; BrewNotes.shared.open(k) } }
        }
        .commands { // (1.2) the keyboard of an iPad
            CommandMenu("Playback") {
                Button("Play or pause") { player.toggle() }.keyboardShortcut(.space,modifiers:[])
                Button("Next") { player.next() }.keyboardShortcut(.rightArrow)
                Button("Previous") { player.previous() }.keyboardShortcut(.leftArrow)
                Button("Shuffle") { player.changeShuffle() }.keyboardShortcut("s")
                Button("Like") { if let s = player.current { Task { await player.like(s) } } }.keyboardShortcut("l")
                Divider()
                Button("Search") { player.route = "search" }.keyboardShortcut("f")
                Button("Lyrics") { player.route = "lyrics" }.keyboardShortcut("y")
            }
        }
        .backgroundTask(.appRefresh(BrewNotes.task)) { await BrewNotes.shared.check(); await MainActor.run { BrewNotes.plan() } }
    }
}

struct Root: View {
    @EnvironmentObject var p: Player
    @State private var password = ""
    @State private var username = ""
    @FocusState private var focus: Field?
    private enum Field { case user, pass }
    @State private var checking = true
    @State private var inApp: URL?   // (6.3) sign-up and help open inside Brew (App Review: no sending people out to the browser)

    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            Color.roast.ignoresSafeArea()
            if checking {
                ProgressView()
            } else if p.signedIn {
                Shelf()
            } else {
                RadialGradient(colors:[Color.rose.opacity(0.17),.clear],center:.init(x:0.5,y:0.28),startRadius:1,endRadius:270).ignoresSafeArea()
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing:14) {
                            Image("WelcomeBear").resizable().scaledToFit().frame(width:116,height:116)
                                .clipShape(RoundedRectangle(cornerRadius:30,style:.continuous))
                                .shadow(color:Color.rose.opacity(0.24),radius:25,y:10).accessibilityHidden(true)
                            VStack(spacing:0) {
                                Text("brew").font(.custom("BagelFatOne-Regular",size:52)).foregroundStyle(Color.rose)
                                Link("cukees.com",destination:API.root).font(.brew(13,"ExtraBold")).tracking(2.2).foregroundStyle(Color.latte).offset(y:-6)
                            }
                            Text("Your music files, beautifully played.").font(.brew(16)).foregroundStyle(Color.pale).padding(.bottom,10)
                            VStack(spacing:0) {
                                HStack {
                                    Image(systemName:"at").foregroundStyle(Color.latte)
                                    TextField("Username",text:$username)
                                        .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                                        .keyboardType(.asciiCapable).submitLabel(.next).focused($focus,equals:.user).onSubmit { focus = .pass }
                                }.padding()
                                Divider().overlay(Color.roast.opacity(0.6))
                                HStack {
                                    Image(systemName:"lock").foregroundStyle(Color.latte)
                                    SecureField("Password",text:$password)
                                        .textContentType(.password).submitLabel(.go).focused($focus,equals:.pass).onSubmit { signIn() }
                                }.padding()
                            }.multilineTextAlignment(.leading).background(Color.mocha,in:RoundedRectangle(cornerRadius:18))
                            Text("Had an account before usernames? Leave the username empty.").font(.brew(12.5)).foregroundStyle(Color.latte)
                            Button(action:signIn) {
                                Text(p.busy ? "Opening Brew…" : "Sign in").font(.brew(17,"ExtraBold")).frame(maxWidth:.infinity).padding()
                                    .background(Color.rose,in:Capsule()).foregroundStyle(Color.roast)
                            }.disabled(password.isEmpty || p.busy).accessibilityIdentifier("SignIn")
                            PasskeyButton()
                            // (6.4) forgot password: a recovery code on cukees.com sets a new one
                            Button { inApp = URL(string:"https://cukees.com/login?app=ios#forgot")! } label: {
                                Text("Forgot your password?").font(.brew(14,"Bold")).underline()
                            }.foregroundStyle(Color.latte)
                            Button {
                                password = ""
                                Task { await p.refresh(taste:true) }
                            } label: {
                                Label("Play the sample collection",systemImage:"play.fill").font(.brew(16,"ExtraBold")).frame(maxWidth:.infinity).padding()
                                    .overlay(Capsule().stroke(Color.rose.opacity(0.42)))
                            }.foregroundStyle(Color.rose).disabled(p.busy)
                            Text("Three instrumentals, timed lyrics and a video. No account needed. Sample sessions don’t save changes.").font(.brew(14)).foregroundStyle(Color.latte)
                            VStack(spacing:6) {
                                Text("New to Brew?").font(.brew(15,"Bold"))
                                Button { inApp = URL(string:"https://cukees.com/signup?app=ios")! } label: {
                                    Text("Create a free account").font(.brew(15,"ExtraBold")).underline()
                                }.foregroundStyle(Color.pale)
                                Text("Free accounts play their own music files. Your songs stay on your devices unless you host a listening session; likes, playlists and lyrics sync.").font(.brew(12.5)).foregroundStyle(Color.latte)
                                Link("Privacy policy",destination:API.root.appendingPathComponent("privacy")).font(.brew(13,"Bold")).foregroundStyle(Color.latte)
                                Link("Help",destination:API.root.appendingPathComponent("support")).font(.brew(13,"Bold")).foregroundStyle(Color.latte)
                                Link("Discord",destination:URL(string:"https://discord.gg/cukees")!).font(.brew(13,"Bold")).foregroundStyle(Color.latte)
                            }.padding(.top,14)
                        }.multilineTextAlignment(.center).frame(maxWidth:420).padding(26)
                            .frame(maxWidth:.infinity,minHeight:geo.size.height)
                    }.scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .task {
            #if DEBUG
            FakeBrew.start()
            if ProcessInfo.processInfo.arguments.contains("-signInPreview") {
                checking = false
                return
            }
            if ProcessInfo.processInfo.arguments.contains("-previewLibrary") {
                p.showPreview()
                checking = false
                return
            }
            #endif
            await p.refresh()
            checking = false
        }
        // (1.0.1) a song, album or playlist tapped in the iPhone's search
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            p.route = id.hasPrefix("song:") ? "play:" + id.dropFirst(5) : id
        }
        .onOpenURL { url in
            // (1.0.1) "Open in Brew" from Files, Mail, Safari or a chat
            if url.isFileURL {
                Task {
                    for _ in 0..<60 where !p.signedIn { try? await Task.sleep(for:.milliseconds(250)) }
                    guard p.signedIn else { p.message = String(localized:"Sign in first, then open the file again."); return }
                    guard p.own else { p.message = String(localized:"Add songs to this library in Brew on your computer."); return }
                    SongLinks.shared.files([url],player:p)
                }
                return
            }
            guard url.scheme == "cukeesbrew", let route = url.host else { return }
            // From the Recently played widget: cukeesbrew://play/<song id>
            if route == "play", url.pathComponents.count > 1 {
                p.route = "play:" + url.lastPathComponent
                return
            }
            // (6.9 build 25) an invite link to a listening session: cukeesbrew://join/<session> (from cukees.com/j/<session>)
            if route == "join", url.pathComponents.count > 1 {
                let rid = url.lastPathComponent
                if rid.range(of:"^g[A-Za-z0-9]{9}$",options:.regularExpression) != nil {
                    Together.shared.player = p
                    Task { await Together.shared.joinLink(rid) }
                }
                return
            }
            // (1.0.1) a shared list of songs: cukeesbrew://list/<id> (from cukees.com/p/<id>)
            if route == "list", url.pathComponents.count > 1 {
                let id = url.lastPathComponent
                Task {
                    for _ in 0..<60 where !p.signedIn { try? await Task.sleep(for:.milliseconds(250)) }
                    if p.signedIn { await SongLists.shared.open(id,player:p) } else { p.message = String(localized:"Sign in first, then open the link again.") }
                }
                return
            }
            guard ["home","search","liked","shuffle","lyrics"].contains(route) else { return }
            p.route = route
        }
        .task(id:phase == .active && p.signedIn && !p.visitor && !p.preview) {
            if phase == .active && p.signedIn && !p.visitor && !p.preview {
                if BrewNotes.shared.on { Task { await BrewNotes.shared.check(quiet:true) } } // (1.1) you are here now: what is already waiting isn't news later
                await p.followChanges()
            }
        }
        .task(id:phase == .active && p.signedIn && !p.visitor && !p.preview) {
            if phase == .active && p.signedIn && !p.visitor && !p.preview { await p.relay.observe(p) }
        }
        .task(id:phase == .active && p.signedIn && !p.preview) {
            guard phase == .active, p.signedIn, !p.preview else { return }
            while !Task.isCancelled {
                // Back online after opening offline: load everything fresh. Otherwise just look for new uploads.
                if Downloads.shared.offline { await p.refresh() } else { await p.syncUploads() }
                do { try await Task.sleep(for:.seconds(30)) } catch { return }
            }
        }
        // (6.3) music dropped into Files → On My iPhone → Brew (or copied there with a cable) joins the library on opening
        .task(id:phase == .active && p.signedIn && p.own && !p.preview) {
            guard phase == .active, p.signedIn, p.own, !p.preview else { return }
            if let r = await MyMusic.shared.importInbox(), r.added + r.lyrics + r.failed + r.gone > 0 {
                p.applyOwn()
                var parts = [String]()
                if r.added > 0 { parts.append("Added \(r.added) \(r.added == 1 ? "song" : "songs") from the Brew folder") }
                if r.lyrics > 0 { parts.append("\(r.lyrics) lyric \(r.lyrics == 1 ? "file" : "files")") }
                if r.gone > 0 { parts.append("\(r.gone) \(r.gone == 1 ? "song was" : "songs were") deleted in Files and left your library") }
                if r.failed > 0 { parts.append("\(r.failed) couldn't play (moved to \"\(MyMusic.asideName)\")") }
                p.note(parts.joined(separator:" · "))
            }
        }
        // (1.1) behind another app or locked, iOS closes the live connection; while music plays Brew looks for news every few minutes
        .task(id:phase == .background && p.signedIn && !p.visitor && !p.preview) {
            guard phase == .background, p.signedIn, !p.visitor, !p.preview else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(180)) } catch { return }
                if p.playing { await BrewNotes.shared.check() }
            }
        }
        // Remember the queue and position so Brew can pick up where you left off next time.
        .onChange(of:phase) { if phase != .active { p.saveSession() }; if phase == .background { BrewNotes.plan() } }
        .sheet(item:$inApp) { url in InAppSafari(url:url).ignoresSafeArea() }
        .alert("Brew", isPresented: Binding(get: { p.message != nil }, set: { if !$0 { p.message = nil } })) {
            Button("OK") { p.message = nil }
        } message: { Text(L(p.message ?? "")) }
    }
    func signIn() {
        guard !password.isEmpty, !p.busy else { return }
        let value = password, name = username.trimmingCharacters(in:.whitespaces).lowercased()
        password = ""
        focus = nil
        Task { await p.refresh(password: value, username: name.isEmpty ? nil : name) }
    }
}



// (6.3) cukees.com pages inside Brew (Safari view controller: shares nothing with the app, but never leaves it)
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
struct InAppSafari: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let vc = SFSafariViewController(url:url)
        vc.preferredControlTintColor = UIColor(Color.rose)
        vc.dismissButtonStyle = .done
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}
