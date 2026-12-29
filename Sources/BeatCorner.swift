import SwiftUI
import AVFoundation
import Accelerate

// (1.2) The Beat corner, tucked away in the speed menu of the player: tempo and key of the song (worked out on this iPhone), a
// metronome, and loops of whole bars. For making beats. Nothing is changed and nothing is sent.
enum BeatLab {
    struct Answer:Equatable { var bpm:Double; var key:String; var camelot:String }
    static let rate = 11025.0
    static func read(_ file:URL) async -> [Float]? {
        let asset = AVURLAsset(url:file)
        guard let track = try? await asset.loadTracks(withMediaType:.audio).first, let d = try? await asset.load(.duration).seconds, d.isFinite, d > 4, let reader = try? AVAssetReader(asset:asset) else { return nil }
        let out = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        guard reader.canAdd(out) else { return nil }
        reader.add(out)
        let from = d > 60 ? d * 0.2 : 0
        reader.timeRange = CMTimeRange(start:CMTime(seconds:from,preferredTimescale:44100),duration:CMTime(seconds:min(90,d - from),preferredTimescale:44100))
        guard reader.startReading() else { return nil }
        var all = [Float]()
        while let s = out.copyNextSampleBuffer() {
            guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
            let n = CMBlockBufferGetDataLength(b) / 4; var v = [Float](repeating:0,count:n)
            guard n > 0, v.withUnsafeMutableBytes({ CMBlockBufferCopyDataBytes(b,atOffset:0,dataLength:n * 4,destination:$0.baseAddress!) }) == noErr else { continue }
            all += v
        }
        return all.count > Int(rate * 4) ? all : nil
    }
    /// how strong every tone is, for windows of `size` every `hop`
    private static func spectra(_ x:[Float],_ size:Int,_ hop:Int,_ each:([Float]) -> Void) {
        let log2n = vDSP_Length(log2(Double(size))); guard let fft = vDSP_create_fftsetup(log2n,FFTRadix(kFFTRadix2)) else { return }
        defer { vDSP_destroy_fftsetup(fft) }
        var window = [Float](repeating:0,count:size); vDSP_hann_window(&window,vDSP_Length(size),Int32(vDSP_HANN_NORM))
        var re = [Float](repeating:0,count:size / 2), im = re, mag = re, cut = [Float](repeating:0,count:size), at = 0
        while at + size <= x.count {
            x.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + at,1,window,1,&cut,1,vDSP_Length(size)) }
            re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
                var z = DSPSplitComplex(realp:r.baseAddress!,imagp:i.baseAddress!)
                cut.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to:DSPComplex.self).baseAddress!,2,&z,1,vDSP_Length(size / 2)) }
                vDSP_fft_zrip(fft,&z,1,log2n,FFTDirection(FFT_FORWARD)); z.imagp[0] = 0
                vDSP_zvabs(&z,1,&mag,1,vDSP_Length(size / 2))
            } }
            each(mag); at += hop
        }
    }
    static func tempo(_ x:[Float]) -> Double? {
        let hop = 64, r = rate / Double(hop)
        var before = [Float](), rise = [Float]()
        spectra(x,512,hop) { m in
            let l = m.map { log1p($0) }
            if !before.isEmpty { var s:Float = 0; for i in 1..<l.count { s += max(0,l[i] - before[i]) }; rise.append(s) }
            before = l
        }
        guard rise.count > Int(r * 4) else { return nil }
        // only what stands out from its surroundings
        let w = Int(r * 0.4); var sum = [Float](repeating:0,count:rise.count + 1); for i in rise.indices { sum[i + 1] = sum[i] + rise[i] }
        let e = rise.indices.map { i -> Float in let a = max(0,i - w), b = min(rise.count,i + w); return max(0,rise[i] - (sum[b] - sum[a]) / Float(b - a)) }
        let far = min(e.count - 1,Int(r * 60 / 60 * 8.2)); var ac = [Double](repeating:0,count:far + 2)
        e.withUnsafeBufferPointer { p in for lag in 1...far { var v:Float = 0; vDSP_dotpr(p.baseAddress!,1,p.baseAddress! + lag,1,&v,vDSP_Length(e.count - lag)); ac[lag] = Double(v) / Double(e.count - lag) } }
        guard let top = ac.max(), top > 0 else { return nil }
        func at(_ l:Double) -> Double { let i = Int(l); return i + 1 < ac.count ? ac[i] + (ac[i + 1] - ac[i]) * (l - Double(i)) : 0 }
        var best = (0.0,0.0)
        for step in 0...2400 { // 60 to 180
            let bpm = 60 + Double(step) * 0.05, lag = r * 60 / bpm
            var s = 0.0; for k in 1...8 { s += at(lag * Double(k)) * (k == 4 || k == 8 ? 1.3 : 1) }
            let t = log2(bpm / 118); s *= exp(-0.5 * t * t / 0.45)
            if s > best.1 { best = (bpm,s) }
        }
        return abs(best.0 - best.0.rounded()) < 0.26 ? best.0.rounded() : (best.0 * 10).rounded() / 10
    }
    static func key(_ x:[Float]) -> (String,String)? {
        var chroma = [Double](repeating:0,count:12); let size = 8192, w = rate / Double(size)
        spectra(x,size,4096) { m in
            var c = [Double](repeating:0,count:12)
            for i in 2..<m.count - 1 where m[i] > m[i - 1] && m[i] >= m[i + 1] {
                let f = Double(i) * w; if f < 60 || f > 2100 { continue }
                let n = 69 + 12 * log2(f / 440), near = n.rounded(); if abs(n - near) > 0.35 { continue }
                c[((Int(near) % 12) + 12) % 12] += Double(m[i]).squareRoot()
            }
            if let t = c.max(), t > 0 { for i in 0..<12 { chroma[i] += c[i] / t } }
        }
        guard chroma.contains(where:{ $0 > 0 }) else { return nil }
        let major = [6.35,2.23,3.48,2.33,4.38,4.09,2.52,5.19,2.39,3.66,2.29,2.88], minor = [6.33,2.68,3.52,5.38,2.60,3.53,2.54,4.75,3.98,2.69,3.34,3.17]
        func like(_ p:[Double],_ k:Int) -> Double {
            let a = (0..<12).map { chroma[($0 + k) % 12] }, ma = a.reduce(0,+) / 12, mp = p.reduce(0,+) / 12
            var t = 0.0, u = 0.0, v = 0.0; for i in 0..<12 { t += (a[i] - ma) * (p[i] - mp); u += (a[i] - ma) * (a[i] - ma); v += (p[i] - mp) * (p[i] - mp) }
            return u > 0 ? t / (u * v).squareRoot() : 0
        }
        var best = (k:0,small:false,v:-2.0)
        for k in 0..<12 { let a = like(major,k), b = like(minor,k); if a > best.v { best = (k,false,a) }; if b > best.v { best = (k,true,b) } }
        let names = best.small ? ["C","C♯","D","E♭","E","F","F♯","G","G♯","A","B♭","B"] : ["C","D♭","D","E♭","E","F","F♯","G","A♭","A","B♭","B"]
        let wheel = best.small ? [5,12,7,2,9,4,11,6,1,8,3,10] : [8,3,10,5,12,7,2,9,4,11,6,1]
        return (names[best.k] + (best.small ? " minor" : " major"),"\(wheel[best.k])" + (best.small ? "A" : "B"))
    }
    static func look(_ file:URL) async -> Answer? {
        guard let x = await read(file), let b = tempo(x) else { return nil }
        let k = key(x); return Answer(bpm:b,key:k?.0 ?? "",camelot:k?.1 ?? "")
    }
}

/// Four clicks, the first one higher, round and round.
@MainActor final class Metronome:ObservableObject {
    @Published private(set) var on = false
    private var engine:AVAudioEngine?, node:AVAudioPlayerNode?
    func start(_ bpm:Double) {
        stop()
        guard bpm > 20, let f = AVAudioFormat(standardFormatWithSampleRate:44100,channels:1) else { return }
        let beat = Int(44100 * 60 / bpm); guard let b = AVAudioPCMBuffer(pcmFormat:f,frameCapacity:AVAudioFrameCount(beat * 4)), let d = b.floatChannelData?[0] else { return }
        b.frameLength = AVAudioFrameCount(beat * 4); for i in 0..<beat * 4 { d[i] = 0 }
        for k in 0..<4 { let tone = k == 0 ? 1760.0 : 1175.0; for i in 0..<min(beat,1800) { d[k * beat + i] = Float(sin(Double(i) / 44100 * tone * 2 * .pi) * exp(-Double(i) / 320) * 0.55) } }
        let e = AVAudioEngine(), n = AVAudioPlayerNode(); e.attach(n); e.connect(n,to:e.mainMixerNode,format:f)
        engine = e; node = n; on = true
        // starting the sound can take a moment: never while the button waits. A second try when the phone was just busy with it
        Task { [weak self] in
            let ok = await Task.detached(priority:.userInitiated) { () -> Bool in
                for go in 0..<2 { if (try? e.start()) != nil { return true }; if go == 0 { try? await Task.sleep(for:.milliseconds(300)) } }
                return false
            }.value
            guard let self, self.engine === e else { e.stop(); return }   // stopped again in the meantime
            guard ok else { self.stop(); return }
            self.click(n,b)
        }
    }
    private func click(_ n:AVAudioPlayerNode,_ b:AVAudioPCMBuffer) { n.scheduleBuffer(b,at:nil,options:.loops,completionHandler:nil); n.play() }
    func stop() { node?.stop(); engine?.stop(); engine = nil; node = nil; if on { on = false } }
}

struct BeatCorner:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var practice = BrewPractice.shared
    @StateObject private var click = Metronome()
    @State private var found:BeatLab.Answer?
    @State private var bpm = 120.0
    @State private var looking = true
    @State private var taps = [Date]()
    @State private var bars = 4
    private static var kept = [String:BeatLab.Answer]()
    var body:some View {
        ScrollView {
            VStack(spacing:20) {
                Text("Beat corner").font(.brew(19,"ExtraBold")).padding(.top,24)
                HStack(spacing:12) {
                    box("Tempo") { if looking { ProgressView() } else { Text(verbatim:bpm.formatted(.number.precision(.fractionLength(0...1)))).font(.custom("BagelFatOne-Regular",size:46)).foregroundStyle(Color.rose).contentTransition(.numericText()) } }
                    box("Key") { if looking { ProgressView() } else { VStack(spacing:0) { Text(verbatim:found?.key.isEmpty == false ? found!.key.replacingOccurrences(of:" minor",with:" " + L("minor")).replacingOccurrences(of:" major",with:" " + L("major")) : "–").font(.brew(23,"ExtraBold")); if let c = found?.camelot, !c.isEmpty { Text(verbatim:c).font(.brew(14,"Bold")).foregroundStyle(Color.latte) } } } }
                }
                HStack(spacing:8) { pill("Half") { set(bpm / 2) }; pill("Double") { set(bpm * 2) }; pill("Tap") { tap() } }
                Button { if click.on { click.stop() } else { click.start(bpm) }; Haptics.tap() } label: { Label(click.on ? "Stop the metronome" : "Metronome",systemImage:"metronome").font(.brew(16,"ExtraBold")).foregroundStyle(click.on ? Color.ink : Color.rose).frame(maxWidth:.infinity,minHeight:52).background(click.on ? Color.rose : Color.rose.opacity(0.15),in:Capsule()) }
                VStack(alignment:.leading,spacing:10) {
                    Text("Loop a part").font(.brew(16,"ExtraBold"))
                    Picker("Bars",selection:$bars) { ForEach([1,2,4,8,16],id:\.self) { Text(verbatim:"\($0)").tag($0) } }.pickerStyle(.segmented)
                    if practice.range != nil { pill("Stop the loop",on:true) { practice.stop(p) } }
                    else { pill("Loop \(bars) bars from here") { let a = p.lyricTime; BrewPractice.shared.part(p,from:a,to:min(p.duration - 0.15,a + Double(bars) * 240 / bpm)) }.disabled(p.current == nil) }
                }.padding(16).background(Color.mocha,in:RoundedRectangle(cornerRadius:18))
                if !looking && found == nil { Text("Tempo and key need the song's file on this iPhone. Tap the tempo yourself instead.").font(.brew(13)).foregroundStyle(Color.latte).multilineTextAlignment(.center) }
            }.padding(20)
        }.foregroundStyle(Color.cream).buttonStyle(BrewPress()).background(Color.roast.ignoresSafeArea()).presentationDetents([.height(630),.large]).presentationDragIndicator(.visible).tint(.rose)
        .task(id:p.current?.id) { await look() }.onDisappear { click.stop() }
    }
    private func box<V:View>(_ t:LocalizedStringKey,@ViewBuilder _ v:() -> V) -> some View { VStack(spacing:4) { Text(t).font(.brew(13,"Bold")).foregroundStyle(Color.latte); v().frame(height:60) }.frame(maxWidth:.infinity).padding(.vertical,14).background(Color.mocha,in:RoundedRectangle(cornerRadius:18)) }
    private func pill(_ t:LocalizedStringKey,on:Bool = false,_ go:@escaping () -> Void) -> some View { Button(action:go) { Text(t).font(.brew(15,"ExtraBold")).foregroundStyle(on ? Color.ink : Color.cream).frame(maxWidth:.infinity,minHeight:46).background(on ? Color.rose : Color.cream.opacity(0.1),in:Capsule()) } }
    private func set(_ v:Double) { guard v >= 30, v <= 320 else { return }; withAnimation { bpm = (v * 10).rounded() / 10 }; Haptics.tick(); if click.on { click.start(bpm) } }
    private func tap() {
        let now = Date(); if let l = taps.last, now.timeIntervalSince(l) > 2 { taps = [] }
        taps = Array((taps + [now]).suffix(9)); Haptics.tap(0.6)
        if taps.count > 2, let a = taps.first { set((60 / (now.timeIntervalSince(a) / Double(taps.count - 1))).rounded()) }
    }
    private func look() async {
        guard let s = p.current else { looking = false; return }
        looking = true; found = nil; click.stop(); defer { looking = false }
        if let k = Self.kept[s.id] { found = k; bpm = k.bpm; return }
        guard let file = p.preview ? Bundle.main.url(forResource:"Preview",withExtension:"wav") : MyMusic.shared.file(s.id) ?? Downloads.shared.file(s.id)?.url else { return }
        let a = await Task.detached(priority:.userInitiated) { await BeatLab.look(file) }.value
        guard !Task.isCancelled, p.current?.id == s.id, let a else { return }
        Self.kept[s.id] = a; found = a; bpm = a.bpm
    }
}
