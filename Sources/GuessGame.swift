import SwiftUI
import AVFoundation

// (1.2) Guess the song: a second of one of your own songs, four titles. Needing more of the song costs points. Only songs whose
// file is on this iPhone; the files are only read.
@MainActor final class GuessRound:ObservableObject {
    enum Stage { case ready, ask, told, end, few }
    static let rounds = 10, lengths = [1.0,3.0,10.0], worth = [100,60,30]
    @Published var stage = Stage.ready
    @Published private(set) var n = 0
    @Published private(set) var score = 0
    @Published private(set) var right = 0
    @Published private(set) var step = 0            // how much of the song you heard
    @Published private(set) var options = [Song]()
    @Published private(set) var picked:Song?
    @Published private(set) var sounding = false
    @Published private(set) var record = false
    private(set) var song:Song?
    private var pool = [(song:Song,url:URL)](), left = [Int](), sound:AVAudioPlayer?, from = 0.0, stop:Task<Void,Never>?
    private weak var p:Player?
    var best:Int { UserDefaults.standard.integer(forKey:"brewGuessBest") }
    private func name(_ s:Song) -> String { Song.key(Song.baseTitle(s.title)) + "|" + Song.key(s.mainArtist) }

    func open(_ p:Player) {
        self.p = p
        var seen = Set<String>(); pool = []
        for s in p.songs.shuffled() where pool.count < 400 {
            guard let u = p.preview ? Bundle.main.url(forResource:"Preview",withExtension:"wav") : MyMusic.shared.file(s.id) ?? Downloads.shared.file(s.id)?.url, seen.insert(name(s)).inserted else { continue }
            pool.append((s,u))
        }
        stage = pool.count < 4 ? .few : .ready
    }
    func start() {
        if let p, p.playing { p.pauseForHandoff() }
        n = 0; score = 0; right = 0; record = false; left = Array(pool.indices).shuffled()
        next(silent:true)
        // switching the sound on can take a moment: never while the button waits
        stop = Task { [weak self] in
            await Task.detached { try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true) }.value
            if !Task.isCancelled, let self, self.stage == .ask { self.play() }
        }
    }
    func next(silent:Bool = false) {
        quiet()
        guard n < GuessRound.rounds else { finish(); return }
        var tries = 0
        while tries < 12 {
            tries += 1
            if left.isEmpty { left = Array(pool.indices).shuffled() }
            let i = left.removeFirst()
            guard let a = try? AVAudioPlayer(contentsOf:pool[i].url), a.duration > 4 else { continue }
            sound = a; a.prepareToPlay(); song = pool[i].song
            // from the middle part of the song: an intro gives nothing away
            from = a.duration < 45 ? 0 : a.duration * Double.random(in:0.22...0.6)
            var others = [Song](), names:Set<String> = [name(pool[i].song)]
            // two by the same artist when there are some, so it isn't too easy
            let same = pool.filter { Song.key($0.song.mainArtist) == Song.key(pool[i].song.mainArtist) }.shuffled().prefix(12)
            for x in Array(same) + pool.shuffled() where others.count < 3 { if others.count == 2 && same.contains(where:{ $0.song.id == x.song.id }) && pool.count > 12 { continue }; if names.insert(name(x.song)).inserted { others.append(x.song) } }
            for x in pool.shuffled() where others.count < 3 && names.insert(name(x.song)).inserted { others.append(x.song) }   // only one artist in the whole library
            guard others.count == 3 else { continue }
            options = (others + [pool[i].song]).shuffled()
            n += 1; step = 0; picked = nil; stage = .ask; if !silent { play() }; return
        }
        stage = .few
    }
    /// the piece again
    func play() {
        guard let s = sound else { return }
        stop?.cancel(); s.stop(); s.currentTime = from; s.volume = 1; s.play(); sounding = true
        let length = GuessRound.lengths[step]
        stop = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(length)) } catch { return }
            s.setVolume(0,fadeDuration:0.12)
            do { try await Task.sleep(for:.milliseconds(140)) } catch { return }
            s.stop(); self?.sounding = false
        }
    }
    func more() { guard step < 2, stage == .ask else { return }; step += 1; play() }
    func answer(_ s:Song) {
        guard stage == .ask, let song else { return }
        picked = s; stage = .told
        if s.id == song.id { score += GuessRound.worth[step]; right += 1; Haptics.success() } else { Haptics.firm() }
        // and now the song itself, a little longer
        stop?.cancel()
        if let a = sound { a.volume = 1; if !a.isPlaying { a.play() }; sounding = true; stop = Task { [weak self] in do { try await Task.sleep(for:.seconds(8)) } catch { return }; a.setVolume(0,fadeDuration:0.6); do { try await Task.sleep(for:.milliseconds(650)) } catch { return }; a.stop(); self?.sounding = false } }
    }
    private func finish() { record = score > best; if record { UserDefaults.standard.set(score,forKey:"brewGuessBest") }; stage = .end; Haptics.success() }
    func quiet() { stop?.cancel(); sound?.stop(); sounding = false }
}

struct GuessTile:View {
    let go:() -> Void
    @EnvironmentObject private var p:Player
    var body:some View {
        if p.songs.count >= 4 && !p.guest && !p.visitor {
            Button { Haptics.tap(); go() } label: {
                HStack(spacing:14) {
                    Image(systemName:"questionmark").font(.system(size:21,weight:.heavy)).foregroundStyle(Color.ink).frame(width:48,height:48).background(Color.rose,in:RoundedRectangle(cornerRadius:15,style:.continuous))
                    VStack(alignment:.leading,spacing:2) { Text("Guess the song").font(.brew(17,"ExtraBold")).foregroundStyle(Color.cream); Text("One second of your own music").font(.brew(13)).foregroundStyle(Color.latte) }
                    Spacer(); Image(systemName:"play.fill").foregroundStyle(Color.rose)
                }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:18,style:.continuous)).contentShape(Rectangle())
            }.padding(.top,22).accessibilityIdentifier("Guess")
        }
    }
}

struct GuessGame:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @StateObject private var g = GuessRound()
    var body:some View {
        ZStack {
            LinearGradient(colors:[Color.rose.opacity(0.3),Color.roast,Color.roast],startPoint:.top,endPoint:.bottom).background(Color.roast).ignoresSafeArea()
            VStack(spacing:0) {
                HStack {
                    Button { dismiss() } label: { Image(systemName:"xmark").font(.system(size:16,weight:.bold)).frame(width:44,height:44).background(Color.cream.opacity(0.1),in:Circle()) }.accessibilityLabel("Close")
                    Spacer()
                    if g.stage == .ask || g.stage == .told { Text(verbatim:"\(g.n) / \(GuessRound.rounds)").font(.brew(15,"Bold")).foregroundStyle(Color.latte); Spacer(); Text(verbatim:"\(g.score)").font(.brew(22,"ExtraBold")).monospacedDigit().frame(minWidth:44,alignment:.trailing) }
                }
                Spacer(minLength:12)
                switch g.stage {
                case .few: BearEmpty(title:"Not enough songs here yet",text:"Guess the song needs four songs whose files are on this iPhone.")
                case .ready: ready
                case .ask,.told: question
                case .end: end
                }
                Spacer(minLength:12)
            }.padding(18).frame(maxWidth:560)
        }.foregroundStyle(Color.cream).buttonStyle(BrewPress())
        .onAppear { g.open(p) }.onDisappear { g.quiet() }
        .onChange(of:phase) { if phase != .active { g.quiet() } }
    }
    private func big(_ t:LocalizedStringKey,_ go:@escaping () -> Void) -> some View { Button(action:go) { Text(t).font(.brew(18,"ExtraBold")).foregroundStyle(Color.ink).frame(maxWidth:.infinity,minHeight:56).background(Color.rose,in:Capsule()) } }
    private var ready:some View {
        VStack(spacing:18) {
            Text("Guess the song").font(.custom("BagelFatOne-Regular",size:42)).foregroundStyle(Color.rose).multilineTextAlignment(.center)
            Text("You hear one second of a song you have. Know it? 100 points. Hearing more costs points.").font(.brew(16)).foregroundStyle(Color.latte).multilineTextAlignment(.center)
            if g.best > 0 { Text(verbatim:String(format:L("Your best: %@"),g.best.formatted())).font(.brew(16,"ExtraBold")).foregroundStyle(Color.pale) }
            big("Start") { g.start() }.padding(.top,8)
        }
    }
    private var question:some View {
        VStack(spacing:22) {
            ZStack {
                if g.stage == .told, let s = g.song { Cover(song:s,large:true,radius:24).transition(.scale(scale:0.85).combined(with:.opacity)) }
                else {
                    Button { g.play() } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius:24,style:.continuous).fill(Color.mocha)
                            Image(systemName:g.sounding ? "waveform" : "play.fill").font(.system(size:64,weight:.bold)).foregroundStyle(Color.rose).symbolEffect(.variableColor.iterative,isActive:g.sounding && !reduce)
                        }.aspectRatio(1,contentMode:.fit)
                    }.accessibilityLabel("Hear it again")
                }
            }.frame(maxWidth:230,maxHeight:230)
            if g.stage == .told, let s = g.song {
                VStack(spacing:3) { Text(verbatim:s.title).font(.brew(21,"ExtraBold")); Text(verbatim:s.artist).font(.brew(15)).foregroundStyle(Color.latte) }.lineLimit(1)
            } else if g.step < 2 {
                Button { g.more() } label: { Text("Hear \(Int(GuessRound.lengths[g.step + 1])) seconds").font(.brew(15,"ExtraBold")).foregroundStyle(Color.pale).padding(.horizontal,20).frame(height:44).background(Color.cream.opacity(0.1),in:Capsule()) }
            } else { Text("That's all you get!").font(.brew(15,"Bold")).foregroundStyle(Color.latte).frame(height:44) }
            VStack(spacing:10) {
                ForEach(g.options) { s in
                    let told = g.stage == .told, good = told && s.id == g.song?.id, bad = told && s.id == g.picked?.id && !good
                    Button { withAnimation(reduce ? nil : .snappy(duration:0.25)) { g.answer(s) } } label: {
                        HStack {
                            VStack(alignment:.leading,spacing:1) { Text(verbatim:s.title).font(.brew(16.5,"ExtraBold")); Text(verbatim:s.artist).font(.brew(13)).opacity(0.7) }.lineLimit(1)
                            Spacer(minLength:6)
                            if good { Image(systemName:"checkmark") } else if bad { Image(systemName:"xmark") }
                        }.font(.system(size:16,weight:.heavy)).foregroundStyle(good ? Color.ink : Color.cream).padding(.horizontal,18).frame(maxWidth:.infinity,minHeight:58)
                            .background(good ? Color.rose : bad ? Color.cream.opacity(0.22) : Color.mocha,in:RoundedRectangle(cornerRadius:18,style:.continuous)).opacity(told && !good && !bad ? 0.45 : 1)
                    }.disabled(told).accessibilityIdentifier("GuessOption")
                }
            }
            big(g.n == GuessRound.rounds ? "See how you did" : "Next song") { g.next() }.opacity(g.stage == .told ? 1 : 0).disabled(g.stage != .told)
        }
    }
    private var end:some View {
        VStack(spacing:16) {
            Text(g.right >= 9 ? "You know your music!" : g.right >= 6 ? "Really good!" : g.right >= 3 ? "Not bad!" : "Listen more, guess again").font(.brew(26,"ExtraBold")).multilineTextAlignment(.center)
            Text(verbatim:"\(g.score)").font(.custom("BagelFatOne-Regular",size:84)).foregroundStyle(Color.rose)
            Text("\(g.right) of \(GuessRound.rounds) right").font(.brew(17,"Bold")).foregroundStyle(Color.latte)
            if g.record { Text("New personal best!").font(.brew(16,"ExtraBold")).foregroundStyle(Color.pale) }
            big("Play again") { g.start() }.padding(.top,8)
        }
    }
}
