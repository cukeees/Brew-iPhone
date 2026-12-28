import AVFoundation
import SwiftUI
import os

// (1.0.1) The equalizer and Even volume. Same bands, presets and target as Brew on the PC (app/js/sound.js), but on the
// iPhone you only pick a preset. Both work inside the song's audio tap (LiveTap in LiveAudio.swift); friends in a listening
// session get the sound before this, as the song is. With both off, songs play without a tap, exactly as before.

enum BrewSoundPreset:String,CaseIterable,Identifiable {
    case off,bass,warm,vocal,bright,late,own
    var id:String { rawValue }
    var name:LocalizedStringKey {
        switch self {
        case .off: return "Normal"
        case .bass: return "Bass boost"
        case .warm: return "Warm"
        case .vocal: return "Vocals"
        case .bright: return "Bright"
        case .late: return "Late night"
        case .own: return "My own"
        }
    }
    var icon:String {
        switch self {
        case .off: return "waveform"
        case .bass: return "speaker.wave.3.fill"
        case .warm: return "cup.and.saucer.fill"
        case .vocal: return "music.mic"
        case .bright: return "sun.max.fill"
        case .late: return "moon.fill"
        case .own: return "slider.vertical.3"
        }
    }
    /// (1.2) the five sliders you set yourself
    static var mine:[Double] { get { let v = UserDefaults.standard.array(forKey:"brewSoundOwn") as? [Double] ?? []; return v.count == 5 ? v.map { min(12,max(-12,$0)) } : [0,0,0,0,0] } set { UserDefaults.standard.set(newValue,forKey:"brewSoundOwn") } }
    /// dB for bass, low mids, mids, presence, treble
    var gains:[Double] {
        switch self {
        case .off: return [0,0,0,0,0]
        case .bass: return [6,3,0,0,0]
        case .warm: return [3,2,0,-1,-2]
        case .vocal: return [-2,0,3,3,1]
        case .bright: return [0,0,0,2,5]
        case .late: return [4,1,0,-2,-4]
        case .own: return BrewSoundPreset.mine
        }
    }
}

/// One second-order filter (the usual "cookbook" formulas), kept separately for left and right.
struct Biquad {
    var b0:Float = 1, b1:Float = 0, b2:Float = 0, a1:Float = 0, a2:Float = 0
    enum Kind { case low,peak,high }
    static func make(_ kind:Kind,_ f:Double,gain db:Double,rate:Double) -> Biquad {
        guard abs(db) > 0.01, rate > 8000, f < rate * 0.45 else { return Biquad() }
        let A = pow(10,db/40), w = 2 * Double.pi * f / rate, c = cos(w), s = sin(w)
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0
        switch kind {
        case .peak:
            let al = s / 2
            b0 = 1 + al*A; b1 = -2*c; b2 = 1 - al*A; a0 = 1 + al/A; a1 = -2*c; a2 = 1 - al/A
        case .low:
            let k = 2 * sqrt(A) * s / 2 * sqrt(2.0)
            b0 = A*((A+1)-(A-1)*c+k); b1 = 2*A*((A-1)-(A+1)*c); b2 = A*((A+1)-(A-1)*c-k)
            a0 = (A+1)+(A-1)*c+k; a1 = -2*((A-1)+(A+1)*c); a2 = (A+1)+(A-1)*c-k
        case .high:
            let k = 2 * sqrt(A) * s / 2 * sqrt(2.0)
            b0 = A*((A+1)+(A-1)*c+k); b1 = -2*A*((A-1)+(A+1)*c); b2 = A*((A+1)+(A-1)*c-k)
            a0 = (A+1)-(A-1)*c+k; a1 = 2*((A-1)-(A+1)*c); a2 = (A+1)-(A-1)*c-k
        }
        return Biquad(b0:Float(b0/a0),b1:Float(b1/a0),b2:Float(b2/a0),a1:Float(a1/a0),a2:Float(a2/a0))
    }
}

/// What the sound thread works with, for one playing file. The settings are read once per piece of sound (a few hundred
/// times a minute, under a lock held for an instant); nothing is allocated there.
final class SoundShaper {
    private var filters = [Biquad](repeating:Biquad(),count:5)
    private var z = [Float](repeating:0,count:5 * 2 * 2)   // two memories per filter and side
    private var rate = 0.0, version = -1, now:Float = 1, pre:Float = 1, flat = true
    private var lock = os_unfair_lock()
    private var wanted:Float = 1                            // Even volume for this song
    func setGain(db:Double) { let v = Float(pow(10,db/20)); os_unfair_lock_lock(&lock); wanted = v; os_unfair_lock_unlock(&lock) }
    func prepare(rate:Double) { self.rate = rate; version = -1; for i in z.indices { z[i] = 0 } }
    func run(_ list:UnsafeMutableAudioBufferListPointer,frames:Int) {
        guard rate > 0, frames > 0 else { return }
        let (gains,even,v) = BrewSound.settings()
        if v != version {
            version = v
            let spec:[(Biquad.Kind,Double)] = [(.low,60),(.peak,250),(.peak,1000),(.peak,4000),(.high,12000)]
            for i in 0..<5 { filters[i] = Biquad.make(spec[i].0,spec[i].1,gain:gains[i],rate:rate) }
            flat = gains.allSatisfy { abs($0) < 0.01 }
            pre = Float(pow(10,-max(0,gains.max() ?? 0) * 0.5 / 20))   // room for the boosted band, so loud songs don't distort
        }
        os_unfair_lock_lock(&lock); let song = even ? wanted : 1; os_unfair_lock_unlock(&lock)
        let target = song * (flat ? 1 : pre)
        if flat && abs(target - 1) < 0.0005 && abs(now - 1) < 0.0005 { return }
        let step = (target - now) / Float(max(frames,1))
        let interleaved = list.count == 1 && list[0].mNumberChannels >= 2
        let sides = interleaved ? Int(list[0].mNumberChannels) : list.count
        z.withUnsafeMutableBufferPointer { z in
            for side in 0..<min(2,sides) {
                guard let data = list[interleaved ? 0 : side].mData?.assumingMemoryBound(to:Float.self) else { continue }
                let stride = interleaved ? sides : 1, offset = interleaved ? side : 0
                var g = now
                for n in 0..<frames {
                    var x = data[n * stride + offset] * g
                    g += step
                    if !flat {
                        for i in 0..<5 {
                            let k = (i * 2 + side) * 2, f = filters[i]
                            let y = f.b0 * x + z[k]
                            z[k] = f.b1 * x - f.a1 * y + z[k+1]
                            z[k+1] = f.b2 * x - f.a2 * y
                            x = y
                        }
                    }
                    // above 0.9 the peaks are rounded off softly instead of cut
                    let m = abs(x)
                    if m > 0.9 { x = (x < 0 ? -1 : 1) * (0.9 + 0.1 * tanhf((m - 0.9) * 10)) }
                    data[n * stride + offset] = x
                }
            }
        }
        now = target
    }
}

enum BrewSound {
    static let presetKey = "brewSoundPreset", evenKey = "brewEvenVolume"
    private static var lock = os_unfair_lock()
    private static var gains = (BrewSoundPreset(rawValue:UserDefaults.standard.string(forKey:presetKey) ?? "") ?? .off).gains
    private static var even = UserDefaults.standard.bool(forKey:evenKey)
    private static var version = 0
    static func settings() -> ([Double],Bool,Int) { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return (gains,even,version) }
    /// true when songs need the tap
    static var active:Bool { let s = settings(); return s.1 || s.0.contains { $0 != 0 } }
    static func reload() {
        let d = UserDefaults.standard
        let g = (BrewSoundPreset(rawValue:d.string(forKey:presetKey) ?? "") ?? .off).gains, e = d.bool(forKey:evenKey)
        os_unfair_lock_lock(&lock); gains = g; even = e; version += 1; os_unfair_lock_unlock(&lock)
    }
}

/// How loud a song is, measured once from its file on this iPhone and remembered. Songs that stream keep their own level.
actor Loudness {
    static let shared = Loudness()
    static let target = -16.0, up = 9.0, down = -12.0
    private let key = "brewLoudness"
    private lazy var known:[String:Double] = UserDefaults.standard.dictionary(forKey:key) as? [String:Double] ?? [:]
    private var running = [String:Task<Double?,Never>]()
    /// the change in dB for this song, or nil when it can't be measured
    func gain(_ id:String,_ file:URL) async -> Double? {
        if let v = known[id] { return Loudness.change(v) }
        // measured once, also when the queue asks for the same song twice in a row
        let work = running[id] ?? Task.detached(priority:.utility) { await Loudness.measure(file) }
        running[id] = work
        let level = await work.value
        running[id] = nil
        guard let level else { return nil }
        if known.count > 4000 { for k in known.keys.prefix(500) { known[k] = nil } }
        known[id] = level
        UserDefaults.standard.set(known,forKey:key)
        return Loudness.change(level)
    }
    static func change(_ level:Double) -> Double { min(up,max(down,target - level)) }
    /// the level of the parts that aren't quiet (blocks of 0.4 s; the quietest ones don't count), in dB
    static func measure(_ file:URL) async -> Double? {
        let asset = AVURLAsset(url:file)
        guard let track = try? await asset.loadTracks(withMediaType:.audio).first, let reader = try? AVAssetReader(asset:asset) else { return nil }
        let out = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:16000,AVNumberOfChannelsKey:1,
            AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { return nil }
        reader.add(out)
        guard reader.startReading() else { return nil }
        var blocks = [Double](), sum = 0.0, n = 0
        while let sample = out.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); return nil }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var bytes = [Int16](repeating:0,count:length / 2)
            let ok = bytes.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:(length / 2) * 2,destination:$0.baseAddress!) }
            guard ok == noErr else { continue }
            for v in bytes { let x = Double(v) / 32768; sum += x * x; n += 1; if n == 6400 { blocks.append(sum / 6400); sum = 0; n = 0 } }
        }
        guard reader.status == .completed, !blocks.isEmpty else { return nil }
        return level(blocks)
    }
    static func level(_ blocks:[Double]) -> Double? {
        let loud = blocks.filter { $0 > 1e-7 }                       // silence never counts
        guard !loud.isEmpty else { return nil }
        let first = loud.reduce(0,+) / Double(loud.count), gate = first * 0.1   // 10 dB under the average
        let kept = loud.filter { $0 > gate }
        let mean = kept.reduce(0,+) / Double(max(1,kept.count))
        return mean > 0 ? 10 * log10(mean) : nil
    }
}

/// Settings → Sound: tap a preset, that's all.
struct SoundSettings:View {
    @EnvironmentObject private var p:Player
    @AppStorage(BrewSound.presetKey) private var preset = "off"
    @AppStorage(BrewSound.evenKey) private var even = false
    @State private var own = BrewSoundPreset.mine
    private var sliders:some View {
        VStack(spacing:4) {
            ForEach(Array(["Bass","Low mids","Mids","Voices","Treble"].enumerated()),id:\.offset) { i,name in
                HStack(spacing:10) {
                    Text(L(name)).font(.brew(13,"Bold")).frame(width:74,alignment:.leading).lineLimit(1).minimumScaleFactor(0.7)
                    Slider(value:Binding(get:{ own[i] },set:{ own[i] = $0; BrewSoundPreset.mine = own; BrewSound.reload() }),in:-12...12,step:0.5) { moving in if !moving { p.soundChanged() } }.accessibilityLabel(L(name))
                    Text(verbatim:String(format:"%+.1f",own[i])).font(.brew(12.5)).monospacedDigit().foregroundStyle(Color.latte).frame(width:42,alignment:.trailing)
                }.frame(height:40)
            }
            Button("Reset") { own = [0,0,0,0,0]; BrewSoundPreset.mine = own; p.soundChanged(); Haptics.tick() }.font(.brew(13,"Bold")).foregroundStyle(Color.rose).frame(maxWidth:.infinity,alignment:.trailing)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:98),spacing:8)],spacing:8) {
                ForEach(BrewSoundPreset.allCases) { s in
                    let on = (BrewSoundPreset(rawValue:preset) ?? .off) == s
                    Button { preset = s.rawValue; Haptics.tap(); p.soundChanged() } label: {
                        VStack(spacing:6) {
                            Image(systemName:s.icon).font(.system(size:18,weight:.semibold)).frame(height:22)
                            Text(s.name).font(.brew(13,"Bold")).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(on ? Color.ink : Color.cream)
                        .frame(maxWidth:.infinity,minHeight:64)
                        .background(on ? Color.rose : Color.roast.opacity(0.55),in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(BrewPress()).accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
            if BrewSoundPreset(rawValue:preset) == .own { sliders }
            Toggle("Even volume",isOn:$even).onChange(of:even) { p.soundChanged() }
            Text("Quiet and loud songs play at the same level. Works with songs on this iPhone. Your files aren't changed.").font(.brew(13)).foregroundStyle(Color.latte)
        }.padding().background(Color.mocha,in:RoundedRectangle(cornerRadius:16))
    }
}
