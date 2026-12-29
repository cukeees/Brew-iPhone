import SwiftUI
import QuartzCore

// (1.1) The rhythm game on the iPhone. On purpose the simple sister of the computer's: a flat road, four lanes, arrows falling to a
// line. No 3D, no video. Every arrow is one small ready-made picture that iOS moves; nothing is drawn while you play, so it stays
// cool and can't disturb the music. The notes are made by the computer version's own code (GameNotes), so a song has the same arrows
// everywhere. "Relaxed" leaves out arrows that come closer than two thumbs can manage.
@MainActor final class TapGame:ObservableObject {
    struct Note { let t:Double; let lane:Int; let word:String; var part = ""; var line = -1; var last = true; var all = 0; var hit:Character = " " } // p perfect, o okay, m missed; all = its place among every syllable
    enum Stage { case loading, start, play, pause, end, failed(String) }
    static let perfect = 0.085, okay = 0.17
    static let colors = [UIColor(red:1,green:0.5,blue:0.71,alpha:1),UIColor(red:1,green:0.7,blue:0.42,alpha:1),UIColor(red:0.95,green:0.89,blue:0.83,alpha:1),UIColor(red:0.79,green:0.63,blue:1,alpha:1)]
    let song:Song
    weak var p:Player?
    @Published var stage = Stage.loading
    @Published private(set) var score = 0
    @Published private(set) var combo = 0
    @Published private(set) var say = ""
    @Published private(set) var sayLane = 0
    @Published private(set) var newBest = false
    @Published private(set) var strip = [Int]()   // (1.2) the syllables of the line being sung, as places in `all`
    private(set) var ahead = [Int]()              // and of the next one
    private(set) var before = 0                   // your best until now
    private var lines = [[Int]](), at = -1
    private var offs = [Double]()                 // how early (−) or late (+) each hit was, in seconds
    func syllable(_ i:Int) -> Note { all[i] }
    /// ×1 to ×4: ten in a row each
    var times:Int { min(4,1 + combo / 10) }
    /// 21 steps of 15 ms, from early to late; nil when there were too few hits to say anything
    var spread:[Int]? { guard offs.count >= 12 else { return nil }; var h = [Int](repeating:0,count:21); for d in offs { h[max(0,min(20,Int((d * 1000 / 15).rounded()) + 10))] += 1 }; return h }
    /// how late (+) or early (−) you were in general, in steps of 10 ms: the middle one, so a few wild taps don't count
    var lean:Int { guard offs.count >= 12 else { return 0 }; return Int((offs.sorted()[offs.count / 2] * 100).rounded()) * 10 }
    var part:Double { guard let a = notes.first?.t, let b = notes.last?.t, b > a else { return 0 }; return max(0,min(1,(last - shift - a) / (b - a))) }
    private(set) var top = 0, good = 0, fine = 0, missed = 0
    private(set) var notes = [Note]()
    private var all = [Note]()
    private(set) var first = 0            // everything before this is over
    private var going = false, settled = false, lead = 0.0, last = 0.0, reported = 0.0, leftOver = 0.0
    var onHit:((Int,Bool) -> Void)?
    init(_ s:Song) { song = s }

    static var level:String { UserDefaults.standard.string(forKey:"brewGameLevel") ?? "easy" }
    var travel:Double { ["slow":2,"fast":1.1][UserDefaults.standard.string(forKey:"brewGameSpeed") ?? ""] ?? 1.5 }
    private var shift:Double { Double(UserDefaults.standard.integer(forKey:"brewGameOff")) / 1000 }
    var best:Int { (UserDefaults.standard.dictionary(forKey:"brewGameBest") as? [String:Int])?[song.id] ?? 0 }
    var accuracy:Double { notes.isEmpty ? 0 : (Double(good) + Double(fine) / 2) / Double(notes.count) }
    var points:Int { Int((accuracy * 10000).rounded()) }
    var playing:Bool { if case .play = stage { return true }; return false }

    func load() async {
        guard let p else { return }
        if p.preview {
            let words = ["pour","an-","oth-","er","cup","leave","the","light"], parts = ["pour","an","oth","er","cup","leave","the","light"], lanes = [0,2,1,3,2,0,3,1]
            all = []
            for i in 0..<60 { let k = i % 8; all.append(Note(t:1 + Double(i) * 0.42,lane:lanes[k],word:words[k],part:parts[k],line:i / 8,last:k != 1 && k != 2,all:i)) }
            group(); notes = thin(); stage = .start; return
        }
        var data = TempSongs.lyrics[song.id] ?? MyMusic.lyrics(song.id)
        if data == nil && !MyMusic.isLocal(song.id) { data = try? await API.call(API.lyricsPath(song.id)) }
        if data == nil { data = Downloads.localLyrics(song.id) }
        guard let data, let raw = (try? JSONSerialization.jsonObject(with:data)) as? [String:Any], let model = raw["model"] as? [String:Any] else { stage = .failed(L("The game needs a word-timed JSON for this song.")); return }
        var ask:[String:Any] = ["id":song.id,"title":song.title,"artist":song.artist,"lyrics":model,"lyricsOffset":(song.m.lyricsOffset ?? 0) + UserDefaults.standard.double(forKey:"lyric-offset-"+song.id)]
        if let tap = raw["sylTap"], !(tap is NSNull) { ask["sylTap"] = tap }
        guard model["kind"] as? String == "word", let input = try? JSONSerialization.data(withJSONObject:ask) else { stage = .failed(L("The game needs a word-timed JSON for this song.")); return }
        let made = await Task.detached(priority:.userInitiated) { GameNotes.make(input) }.value
        guard made.count >= 4 else { stage = .failed(L("There are too few words in this song's lyrics to make a game")); return }
        all = made.sorted { $0.t < $1.t }.enumerated().map { Note(t:$1.t,lane:$1.lane,word:$1.word,part:$1.part,line:$1.line,last:$1.last,all:$0) }
        group(); notes = thin(); stage = .start
    }
    /// the syllables of each line, in the order they are sung
    private func group() {
        lines = []; var place = [Int:Int](), loose = -1
        for i in all.indices {
            if all[i].line >= 0 { if let k = place[all[i].line] { lines[k].append(i) } else { place[all[i].line] = lines.count; lines.append([i]) } }
            else if loose >= 0, let last = lines[loose].last, all[i].t - all[last].t < 1, lines[loose].count < 12 { lines[loose].append(i) } // no line known: up to twelve, or until a pause
            else { loose = lines.count; lines.append([i]) }
        }
    }
    /// a line comes up as soon as the one before is sung (at most 1.6 s early), so there is time to read
    private func follow(_ t:Double) {
        var n = max(0,at)
        while n + 1 < lines.count, let next = lines[n + 1].first, let end = lines[n].last, all[next].t - 1.6 <= t, all[end].t + 0.2 <= t { n += 1 }
        guard n != at, lines.indices.contains(n) else { return }
        at = n; ahead = lines.indices.contains(n + 1) ? lines[n + 1] : []; strip = lines[n]
    }
    private func thin() -> [Note] {
        if TapGame.level == "all" { return all }
        var out = [Note](), t = -9.0
        for n in all where n.t - t >= 0.27 { out.append(n); t = n.t }
        return out
    }
    func start(after wait:Double = 2.6) {
        guard let p else { return }
        notes = thin(); score = 0; combo = 0; top = 0; good = 0; fine = 0; missed = 0; first = 0; newBest = false; say = ""
        for i in all.indices { all[i].hit = " " }; offs = []; at = -1; strip = []; ahead = []; before = best
        going = false; settled = false; last = 0; reported = 0
        if !p.preview {
            if p.current?.id != song.id || !p.loaded { p.begin([song],at:0,from:"Rhythm game") }
            p.pauseForHandoff(); p.seek(0)
        }
        lead = CACurrentMediaTime() + wait; stage = .play
    }
    /// the place in the song right now, in seconds (negative while counting down)
    func now(_ at:Double = CACurrentMediaTime()) -> Double {
        guard going, let p else { return at - lead }
        if p.preview { return at - lead }
        let v = p.lyricTime
        if !settled { if v < 3 { settled = true } else { return 0 } } // the jump to the start hasn't landed yet
        return v - (CACurrentMediaTime() - at) * Double(max(p.rate,0))
    }
    var countdown:Int { going ? 0 : max(0,Int(((lead - CACurrentMediaTime()) / 0.87).rounded(.up))) }
    /// once per picture
    func step() -> Double {
        guard let p, playing else { return 0 }
        let clock = CACurrentMediaTime()
        if !going && clock >= lead { going = true; if !p.preview { p.resume() } }
        let song = now(), t = song - shift
        if going && !p.preview && (p.current?.id != self.song.id || (settled && song < last - 4)) { finish(); return t } // the music went on to something else
        if settled || p.preview { last = song }
        #if DEBUG
        if p.preview && ProcessInfo.processInfo.arguments.contains("-gameBot") { // plays by itself, 40 ms late, for the picture of the results
            for i in notes.indices where i >= first && notes[i].hit == " " && i % 9 != 5 && t >= notes[i].t + (i % 7 == 3 ? 0.1 : 0.03) { tap(notes[i].lane,at:clock); break }
        }
        #endif
        while first < notes.count, notes[first].hit != " " || notes[first].t < t - TapGame.okay {
            if notes[first].hit == " " { notes[first].hit = "m"; all[notes[first].all].hit = "m"; missed += 1; if combo > 0 { combo = 0 }; tell("miss",notes[first].lane) }
            first += 1
        }
        follow(t)
        if clock - reported > 1.2 { reported = clock; DuelRoom.shared.points(points,combo:combo,part:notes.isEmpty ? 0 : first * 100 / notes.count) }
        if first >= notes.count, let end = notes.last, t > end.t + 1.6 { finish() }
        return t
    }
    private func tell(_ s:String,_ lane:Int) { say = s; sayLane = lane }
    func tap(_ lane:Int,at stamp:Double) {
        guard playing else { return }
        let t = now(stamp) - shift
        var pick:Int?, near = 9.0
        var i = first
        while i < notes.count, notes[i].t <= t + TapGame.okay {
            let d = abs(notes[i].t - t)
            if notes[i].hit == " " && notes[i].lane == lane && d < near { near = d; pick = i }
            i += 1
        }
        guard let pick, near <= TapGame.okay else { onHit?(lane,false); return }
        let great = near <= TapGame.perfect
        notes[pick].hit = great ? "p" : "o"; all[notes[pick].all].hit = notes[pick].hit; offs.append(t - notes[pick].t)
        let was = times
        if great { good += 1 } else { fine += 1 }
        combo += 1; top = max(top,combo); score += (great ? 300 : 100) * times
        tell(great ? "perfect" : t > notes[pick].t ? "late" : "early",lane)
        onHit?(lane,true); if times > was { Haptics.firm() } else if great { Haptics.tap(0.5) }
    }
    func pause() {
        guard playing, let p else { return }
        stage = .pause; leftOver = max(0.6,lead - CACurrentMediaTime()); if !p.preview { p.pauseForHandoff() }
    }
    func resume() {
        guard let p else { return }
        stage = .play
        if going && !p.preview {
            let back = max(0,p.lyricTime - 1.2); p.seek(back); last = back
            for i in notes.indices where notes[i].hit == "m" && notes[i].t > back { notes[i].hit = " "; all[notes[i].all].hit = " "; missed -= 1 }
            first = 0; p.resume()
        } else { going = false; lead = CACurrentMediaTime() + leftOver }
    }
    private func finish() {
        for i in notes.indices where notes[i].hit == " " { notes[i].hit = "m"; missed += 1 }
        if score > best {
            newBest = true
            var b = UserDefaults.standard.dictionary(forKey:"brewGameBest") as? [String:Int] ?? [:]; b[song.id] = score
            UserDefaults.standard.set(b,forKey:"brewGameBest")
        }
        stage = .end; DuelRoom.shared.finished(points)
    }
}

/// The road: four rings and the falling arrows, moved by iOS (layers). Takes several fingers at once.
final class LaneBoard:UIView {
    weak var game:TapGame?
    var calm = false
    private var link:CADisplayLink?
    private var rings = [CALayer](), lanes = [CAGradientLayer](), live = [Int:CALayer](), pool = [CALayer]()
    private let line = CALayer(), count = CATextLayer(), done = CALayer()
    private var press = [CAGradientLayer](), fingers = [ObjectIdentifier:Int]()
    private var arrows = [UIImage](), dead:UIImage?
    /// (1.2) the cover's colours, when it has any
    var colors = TapGame.colors { didSet {
        guard colors != oldValue, colors.count == 4 else { return }
        for i in 0..<4 { lanes[i].colors = [colors[i].withAlphaComponent(0).cgColor,colors[i].withAlphaComponent(0.14).cgColor]; rings[i].contents = LaneBoard.arrow(i,side,ring:true,color:colors[i]).cgImage; press[i].colors = [colors[i].withAlphaComponent(0).cgColor,colors[i].withAlphaComponent(0.42).cgColor] }
        done.backgroundColor = colors[0].withAlphaComponent(0.8).cgColor
        clear()
    } }
    private var made = CGSize.zero
    private let side:CGFloat = 78
    override init(frame:CGRect) {
        super.init(frame:frame)
        isMultipleTouchEnabled = true; backgroundColor = .clear; isAccessibilityElement = true; accessibilityIdentifier = "GameBoard"
        accessibilityTraits = .allowsDirectInteraction
        for c in TapGame.colors { let g = CAGradientLayer(); g.colors = [c.withAlphaComponent(0).cgColor,c.withAlphaComponent(0.14).cgColor]; layer.addSublayer(g); lanes.append(g) }
        for c in TapGame.colors { let g = CAGradientLayer(); g.colors = [c.withAlphaComponent(0).cgColor,c.withAlphaComponent(0.42).cgColor]; g.startPoint = CGPoint(x:0.5,y:0.45); g.opacity = 0; layer.addSublayer(g); press.append(g) } // under your finger
        line.backgroundColor = UIColor(white:1,alpha:0.16).cgColor; layer.addSublayer(line)
        done.backgroundColor = TapGame.colors[0].withAlphaComponent(0.8).cgColor; done.anchorPoint = .zero; layer.addSublayer(done) // how far the song is
        for i in 0..<4 { let r = CALayer(); r.contents = LaneBoard.arrow(i,side,ring:true,color:TapGame.colors[i]).cgImage; layer.addSublayer(r); rings.append(r) }
        arrows = (0..<4).map { LaneBoard.arrow($0,side,ring:false,color:TapGame.colors[$0]) }
        count.alignmentMode = .center; count.fontSize = 110; count.font = UIFont(name:"BagelFatOne-Regular",size:110); count.foregroundColor = UIColor(white:1,alpha:0.9).cgColor
        count.contentsScale = 3; layer.addSublayer(count)
    }
    required init?(coder:NSCoder) { nil }
    override func willMove(toWindow w:UIWindow?) {
        super.willMove(toWindow:w)
        link?.invalidate(); link = nil
        if w != nil { let l = CADisplayLink(target:self,selector:#selector(frameStep)); l.add(to:.main,forMode:.common); link = l }
    }
    private var road:CGFloat { min(bounds.width,520) }
    private var left:CGFloat { (bounds.width - road) / 2 }
    private var hit:CGFloat { bounds.height - max(120,bounds.height * 0.17) }
    private func x(_ lane:Int) -> CGFloat { left + (CGFloat(lane) + 0.5) * road / 4 }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for i in 0..<4 {
            lanes[i].frame = CGRect(x:left + CGFloat(i) * road / 4 + 2,y:0,width:road / 4 - 4,height:bounds.height)
            press[i].frame = lanes[i].frame
            rings[i].bounds = CGRect(x:0,y:0,width:side,height:side); rings[i].position = CGPoint(x:x(i),y:hit)
        }
        line.frame = CGRect(x:left,y:hit - 1,width:road,height:2)
        count.frame = CGRect(x:0,y:bounds.height * 0.32,width:bounds.width,height:140)
        CATransaction.commit()
    }
    // up, down, left, right: the same directions and colours as on the computer
    private static func arrow(_ lane:Int,_ side:CGFloat,ring:Bool,color:UIColor,word:String? = nil) -> UIImage {
        UIGraphicsImageRenderer(size:CGSize(width:side,height:side)).image { r in
            let c = r.cgContext, z = side * 0.72, turn = [-CGFloat.pi / 2,CGFloat.pi,0,CGFloat.pi / 2][lane]
            c.saveGState(); c.translateBy(x:side / 2,y:side / 2); c.rotate(by:turn)
            let path = UIBezierPath()
            for (i,p) in [(0,-0.47),(0.47,0.01),(0.215,0.01),(0.215,0.45),(-0.215,0.45),(-0.215,0.01),(-0.47,0.01)].enumerated() {
                let q = CGPoint(x:p.0 * z,y:p.1 * z); if i == 0 { path.move(to:q) } else { path.addLine(to:q) }
            }
            path.close(); path.lineJoinStyle = .round; path.lineWidth = ring ? 4 : 6
            (ring ? color.withAlphaComponent(0.6) : UIColor(white:1,alpha:0.85)).setStroke(); path.stroke()
            if !ring { color.setFill(); path.fill() }
            c.restoreGState()
            if let word {
                let style = NSMutableParagraphStyle(); style.alignment = .center
                let font = UIFont(name:"Figtree-ExtraBold",size:17) ?? .systemFont(ofSize:17,weight:.heavy)
                let t = NSAttributedString(string:word,attributes:[.font:font,.foregroundColor:UIColor.white,.strokeColor:UIColor(red:0.08,green:0.05,blue:0.04,alpha:1),.strokeWidth:-14,.paragraphStyle:style])
                let top = NSAttributedString(string:word,attributes:[.font:font,.foregroundColor:UIColor.white,.paragraphStyle:style])
                let box = CGRect(x:-10,y:side / 2 - 11,width:side + 20,height:24); t.draw(in:box); top.draw(in:box)
            }
        }
    }
    private func clear() { for (_,l) in live { l.removeFromSuperlayer(); pool.append(l) }; live.removeAll() }
    private var wasPlaying = false
    @objc private func frameStep() {
        guard let game, bounds.width > 0 else { return }
        guard game.playing else {
            if wasPlaying { wasPlaying = false; count.string = "" }
            if case .pause = game.stage { } else if !live.isEmpty { clear() }
            if !fingers.isEmpty { fingers.removeAll(); glow() }
            return
        }
        if !wasPlaying { wasPlaying = true; clear() }
        let t = game.step(), travel = game.travel
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let n = game.countdown, s = n > 0 && n < 4 ? "\(n)" : ""
        if count.string as? String != s { count.string = s }
        var keep = Set<Int>(), i = max(0,game.first - 8)
        while i < game.notes.count, game.notes[i].t <= t + travel {
            let note = game.notes[i]; defer { i += 1 }
            if note.hit == "p" || note.hit == "o" { continue }
            let y = hit - CGFloat((note.t - t) / travel) * (hit + side)
            if y > bounds.height + side { continue }
            keep.insert(i)
            let l:CALayer
            if let have = live[i] { l = have } else {
                l = pool.popLast() ?? CALayer(); l.bounds = CGRect(x:0,y:0,width:side,height:side); l.opacity = 1
                l.contents = LaneBoard.arrow(note.lane,side,ring:false,color:colors[note.lane],word:note.word).cgImage
                layer.addSublayer(l); live[i] = l
            }
            l.position = CGPoint(x:x(note.lane),y:y)
            if note.hit == "m" { l.opacity = 0.35 }
        }
        for (k,l) in live where !keep.contains(k) {
            live[k] = nil
            if !calm, game.notes.indices.contains(k), game.notes[k].hit == "p" || game.notes[k].hit == "o" { pop(l,game.notes[k].hit == "p") } else { l.removeFromSuperlayer(); pool.append(l) }
        }
        done.bounds = CGRect(x:0,y:0,width:bounds.width * game.part,height:4); done.position = CGPoint(x:0,y:bounds.height - 4)
        CATransaction.commit()
    }
    /// a hit arrow opens up and is gone; nothing is drawn again for it, iOS only scales its picture
    private func pop(_ l:CALayer,_ great:Bool) {
        l.position.y = hit; l.opacity = 0
        let a = CABasicAnimation(keyPath:"transform.scale"); a.fromValue = 1; a.toValue = great ? 1.55 : 1.25
        let o = CABasicAnimation(keyPath:"opacity"); o.fromValue = 1; o.toValue = 0
        let g = CAAnimationGroup(); g.animations = [a,o]; g.duration = great ? 0.22 : 0.16; g.timingFunction = CAMediaTimingFunction(name:.easeOut)
        CATransaction.begin(); CATransaction.setCompletionBlock { [weak self] in l.removeAllAnimations(); l.removeFromSuperlayer(); self?.pool.append(l) }; l.add(g,forKey:"pop"); CATransaction.commit()
    }
    /// the lane under a finger stays lit until it is lifted
    private func glow() { for i in press.indices { press[i].opacity = fingers.values.contains(i) ? 1 : 0 } }
    /// a ring jumps when its lane is tapped, and one light circle runs out of it on a hit
    func flash(_ lane:Int,_ good:Bool) {
        let k = CABasicAnimation(keyPath:"transform.scale"); k.fromValue = good ? 1.2 : 1.08; k.toValue = 1; k.duration = 0.18; rings[lane].add(k,forKey:"k")
        guard good, !calm else { return }
        let c = CALayer(); c.frame = CGRect(x:x(lane) - 30,y:hit - 30,width:60,height:60); c.cornerRadius = 30; c.borderWidth = 4; c.borderColor = colors[lane].cgColor; c.opacity = 0
        layer.addSublayer(c)
        let a = CABasicAnimation(keyPath:"transform.scale"); a.fromValue = 0.7; a.toValue = 2.1
        let o = CABasicAnimation(keyPath:"opacity"); o.fromValue = 0.9; o.toValue = 0
        let g = CAAnimationGroup(); g.animations = [a,o]; g.duration = 0.32; g.timingFunction = CAMediaTimingFunction(name:.easeOut)
        CATransaction.begin(); CATransaction.setCompletionBlock { c.removeFromSuperlayer() }; c.add(g,forKey:nil); CATransaction.commit()
    }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let game, road > 0 else { return }
        for t in touches { let lane = max(0,min(3,Int((t.location(in:self).x - left) / (road / 4)))); fingers[ObjectIdentifier(t)] = lane; game.tap(lane,at:t.timestamp) }
        glow()
    }
    private func lift(_ touches:Set<UITouch>) { for t in touches { fingers[ObjectIdentifier(t)] = nil }; glow() }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) { lift(touches) }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) { lift(touches) }
}
private struct Board:UIViewRepresentable {
    let game:TapGame; let calm:Bool; let colors:[UIColor]
    func makeUIView(context:Context) -> LaneBoard { let v = LaneBoard(); v.game = game; v.calm = calm; v.colors = colors; game.onHit = { [weak v] in v?.flash($0,$1) }; return v }
    func updateUIView(_ v:LaneBoard,context:Context) { v.calm = calm; v.colors = colors }
}

struct TapGameScreen:View {
    let open:GameOpen
    @StateObject private var game:TapGame
    @ObservedObject private var room = DuelRoom.shared
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("brewGameLevel") private var level = "easy"
    @AppStorage("brewGameSpeed") private var speed = "normal"
    @AppStorage("brewGameOff") private var off = 0
    @State private var picking = false
    @State private var colours = TapGame.colors
    init(open:GameOpen) { self.open = open; _game = StateObject(wrappedValue:TapGame(open.song)) }
    private var mine:DuelRoom.Duel? { room.duel?.song.id == open.song.id ? room.duel : nil }
    var body:some View {
        ZStack {
            LinearGradient(colors:[Color(uiColor:colours[0]).opacity(0.34),Color(red:0.1,green:0.066,blue:0.05),Color(red:0.066,green:0.043,blue:0.031)],startPoint:.top,endPoint:.bottom).background(Color.black).ignoresSafeArea()
            Board(game:game,calm:reduce,colors:colours).ignoresSafeArea()
            if game.playing && !game.say.isEmpty { said }
            VStack(spacing:10) {
                HStack(spacing:12) {
                    if game.playing { Button { game.pause() } label: { Image(systemName:"pause.fill").frame(width:44,height:44).background(.white.opacity(0.1),in:Circle()) }.accessibilityLabel("Pause") }
                    VStack(alignment:.leading,spacing:1) { Text(verbatim:open.song.title).font(.brew(15,"ExtraBold")); Text(verbatim:open.song.artist).font(.brew(12.5)).opacity(0.7) }.lineLimit(1)
                    Spacer()
                    VStack(alignment:.trailing,spacing:3) {
                        Text(verbatim:game.score.formatted()).font(.brew(20,"ExtraBold")).monospacedDigit()
                        if game.combo > 4 {
                            HStack(spacing:6) {
                                if game.times > 1 { Text(verbatim:"×\(game.times)").font(.brew(12.5,"ExtraBold")).foregroundStyle(Color.ink).padding(.horizontal,7).padding(.vertical,1).background(Color(uiColor:colours[0]),in:Capsule()) }
                                Text(verbatim:"\(game.combo)").font(.brew(13,"ExtraBold")).monospacedDigit().foregroundStyle(Color(uiColor:colours[0]))
                            }
                        }
                    }
                }
                if let d = mine, d.state != .asked { versus(d) }
                if game.playing && !game.strip.isEmpty { words }
                Spacer()
            }.padding(.horizontal,18).padding(.top,6).allowsHitTesting(game.playing)
            card
        }
        .foregroundStyle(Color(red:1,green:0.95,blue:0.9)).buttonStyle(BrewPress()).preferredColorScheme(.dark).statusBarHidden()
        .sheet(isPresented:$picking) { DuelPicker(song:open.song) }
        .task {
            game.p = p
            if let url = open.song.art, let img = await CoverStore.shared.load(url,200), let c = GameColours.from(img) { colours = c } // (1.2)
            if Together.shared.id != nil { game.stage = .failed(L("Leave the listening session first.")) } else { await game.load() }
            if case .failed = game.stage { room.left("song") }
            begin()
        }
        .onChange(of:mine?.state) { begin() }
        .onChange(of:phase) { if phase != .active { game.pause() } }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; room.left() }
    }
    private func begin() { // both said yes: the game starts by itself
        guard let d = mine, d.state == .play, case .start = game.stage else { return }
        picking = false; fixed = false; game.start(after:max(1.5,d.startAt - CACurrentMediaTime()))
    }
    /// (1.2) the line being sung, coloured by how each syllable was hit, and the next one to read ahead
    private var words:some View {
        VStack(spacing:4) {
            text(game.strip).font(.brew(21,"ExtraBold")).lineLimit(2).minimumScaleFactor(0.7)
            Text(verbatim:plain(game.ahead)).font(.brew(14,"Bold")).opacity(0.4).lineLimit(1)
        }.multilineTextAlignment(.center).frame(maxWidth:.infinity).padding(.horizontal,14).padding(.vertical,10).background(.black.opacity(0.32),in:RoundedRectangle(cornerRadius:18,style:.continuous))
            .allowsHitTesting(false).accessibilityElement(children:.ignore).accessibilityLabel(Text(verbatim:plain(game.strip)))
    }
    private func piece(_ n:TapGame.Note) -> String { n.part + (n.last ? " " : "") }
    private func plain(_ list:[Int]) -> String { list.map { piece(game.syllable($0)) }.joined().trimmingCharacters(in:.whitespaces) }
    private func text(_ list:[Int]) -> Text {
        list.reduce(Text(verbatim:"")) { out,i in
            let n = game.syllable(i), c = n.hit == "p" ? Color(uiColor:colours[0]) : n.hit == "o" ? Color(uiColor:colours[1]) : n.hit == "m" ? Color.white.opacity(0.28) : .white
            return out + Text(verbatim:piece(n)).foregroundColor(c)
        }
    }
    private var said:some View {
        GeometryReader { g in
            let road = min(g.size.width,520), hit = g.size.height - max(120,g.size.height * 0.17)
            Text(L(game.say)).font(.brew(15,"ExtraBold")).foregroundStyle(game.say == "perfect" ? Color.rose : game.say == "miss" ? .gray : .white)
                .position(x:(g.size.width - road) / 2 + (CGFloat(game.sayLane) + 0.5) * road / 4,y:hit - 62)
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func versus(_ d:DuelRoom.Duel) -> some View {
        HStack {
            Text("You").font(.brew(12)).opacity(0.7); Text(verbatim:d.me.formatted()).font(.brew(16,"ExtraBold")).monospacedDigit()
            Spacer(); Text(verbatim:"·"); Spacer()
            Text(verbatim:d.themLeft ? "—" : d.them.formatted()).font(.brew(16,"ExtraBold")).monospacedDigit(); Text(verbatim:"@" + d.who).font(.brew(12)).opacity(0.7).lineLimit(1)
        }.padding(.horizontal,14).padding(.vertical,8).background(.black.opacity(0.45),in:Capsule())
            .overlay(Capsule().stroke(d.me >= d.them ? Color.rose : .white.opacity(0.25),lineWidth:1.5))
    }
    @ViewBuilder private var card:some View {
        switch game.stage {
        case .play: EmptyView()
        case .loading: ProgressView().tint(.white)
        case .failed(let why): box { Text(verbatim:why).font(.brew(16)).multilineTextAlignment(.center); pill("Back",main:true) { dismiss() } }
        case .start: box {
            if let d = mine {
                if d.state == .asked {
                    Text(verbatim:String(format:L("Waiting for @%@…"),d.who)).font(.brew(21,"ExtraBold")).multilineTextAlignment(.center)
                    Text("They see your invitation now, for 10 minutes. The game starts by itself when they say yes.").font(.brew(14)).opacity(0.75).multilineTextAlignment(.center)
                    pill("Take it back") { room.left("later") }
                } else { Text("Get ready…").font(.brew(22,"ExtraBold")) }
            } else {
                Text("Rhythm game").font(.brew(23,"ExtraBold"))
                Text("Tap a lane when its arrow reaches the line.").font(.brew(14)).opacity(0.75).multilineTextAlignment(.center)
                if game.best > 0 { Text(verbatim:String(format:L("Your best: %@"),game.best.formatted())).font(.brew(14,"ExtraBold")).foregroundStyle(Color.rose) }
                options
                pill("Start",main:true) { game.start() }
                HStack { pill("Back") { dismiss() }; if !p.preview && !p.visitor && !p.sample { pill("Duel a friend") { picking = true } } }
            }
        }
        case .pause: box {
            Text("Paused").font(.brew(23,"ExtraBold")); options
            pill("Keep playing",main:true) { game.resume() }
            HStack { pill("Back") { dismiss() }; if mine == nil { pill("Start over") { game.start() } } }
        }
        case .end: box {
            let a = game.accuracy
            if let d = mine {
                let wait = !d.themDone && !d.themLeft
                Text(wait ? "Waiting for the other one to finish…" : d.themLeft ? "You win: they left." : d.me == d.them ? "A draw!" : d.me > d.them ? "You win!" : "So close. They win.").font(.brew(23,"ExtraBold")).multilineTextAlignment(.center)
                HStack(spacing:34) { number(d.me.formatted(),L("You")); number(d.themLeft ? "—" : d.them.formatted(),"@" + d.who) }
                Text("10,000 is every syllable hit perfectly.").font(.brew(12.5)).opacity(0.7)
            } else {
                Text(verbatim:a >= 0.95 ? "S" : a >= 0.9 ? "A" : a >= 0.8 ? "B" : a >= 0.7 ? "C" : "D").font(.custom("BagelFatOne-Regular",size:74)).foregroundStyle(Color.rose)
                Text(verbatim:game.score.formatted()).font(.brew(28,"ExtraBold")).monospacedDigit()
                if game.newBest { Text("New personal best!").font(.brew(14,"ExtraBold")).foregroundStyle(Color.rose) }
                if game.missed == 0 { Text("Not one missed!").font(.brew(14,"ExtraBold")).foregroundStyle(Color(uiColor:colours[0])) }
                if !game.newBest && game.before > 0 { Text(verbatim:String(format:L("Your best: %@"),game.before.formatted())).font(.brew(13)).opacity(0.7) }
                HStack(spacing:11) { number("\(game.good)",L("perfect")); number("\(game.fine)",L("okay")); number("\(game.missed)",L("missed")); number("\(game.top)",L("in a row")); number("\(Int((a * 100).rounded()))%",L("accuracy")) }
            }
            if let h = game.spread { timing(h) }
            HStack { pill("Back") { dismiss() }; pill("Play again",main:true) { room.left(); fixed = false; game.start() } }
        }
        }
    }
    /// (1.2) were you early or late? One tap moves the arrows to where you hit.
    @State private var fixed = false
    private func timing(_ h:[Int]) -> some View {
        let most = CGFloat(max(1,h.max() ?? 1)), lean = game.lean
        return VStack(spacing:6) {
            HStack(alignment:.bottom,spacing:3) { ForEach(h.indices,id:\.self) { i in Capsule().fill(i == 10 ? Color(uiColor:colours[0]) : .white.opacity(0.35)).frame(height:4 + CGFloat(h[i]) / most * 34) } }.frame(height:38,alignment:.bottom).accessibilityHidden(true)
            HStack { Text("early"); Spacer(); Text("late") }.font(.brew(11.5)).opacity(0.6)
            if fixed { Text("Done. It counts from the next round.").font(.brew(13,"Bold")) }
            else if abs(lean) >= 20 {
                Text(lean > 0 ? "You tap about \(abs(lean)) ms late." : "You tap about \(abs(lean)) ms early.").font(.brew(13))
                pill("Fix my timing") { off = max(-300,min(300,off + lean)); fixed = true; Haptics.success() }
            }
        }.padding(.top,2)
    }
    private func number(_ n:String,_ t:String) -> some View { VStack(spacing:0) { Text(verbatim:n).font(.brew(18,"ExtraBold")).monospacedDigit(); Text(verbatim:t).font(.brew(12)).opacity(0.7) }.lineLimit(1).minimumScaleFactor(0.6) }
    private func box<V:View>(@ViewBuilder _ v:() -> V) -> some View {
        VStack(spacing:14) { v() }.padding(22).frame(maxWidth:350)
            .background(Color(red:0.14,green:0.095,blue:0.075).opacity(0.96),in:RoundedRectangle(cornerRadius:28,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:28,style:.continuous).stroke(.white.opacity(0.1))).padding(22)
    }
    private func pill(_ t:LocalizedStringKey,main:Bool = false,_ act:@escaping () -> Void) -> some View {
        Button(action:act) { Text(t).font(.brew(15,"ExtraBold")).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity).padding(.vertical,12).padding(.horizontal,8)
            .foregroundStyle(main ? Color.ink : Color(red:1,green:0.95,blue:0.9)).background(main ? AnyShapeStyle(Color.rose) : AnyShapeStyle(.white.opacity(0.1)),in:Capsule()) }
    }
    private var options:some View {
        VStack(spacing:10) {
            Picker("Arrows",selection:$level) { Text("Relaxed").tag("easy"); Text("Every syllable").tag("all") }.pickerStyle(.segmented).disabled({ if case .pause = game.stage { return true }; return false }())
            Picker("Speed",selection:$speed) { Text("Slow").tag("slow"); Text("Normal").tag("normal"); Text("Fast").tag("fast") }.pickerStyle(.segmented)
            Stepper(value:$off,in:-300...300,step:10) { Text(verbatim:L("Timing") + "  \(off) ms").font(.brew(14)) }
        }
    }
}
