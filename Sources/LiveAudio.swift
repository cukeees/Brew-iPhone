import AVFoundation
import MediaToolbox
import WebRTC
import os

// (6.9 build 27) Brew's own sound device for live sound (WebRTC, the native library from github.com/stasel/WebRTC).
//
// WebRTC normally uses the iPhone's microphone and the "phone call" sound path (voice processing, mono, quieter, stops
// when the screen locks unless it's a call). Brew gives it its own device instead (`RTCAudioDevice`):
//  - what WebRTC receives (a friend's music) plays through Brew's own AVAudioEngine, as music: full quality, stereo, and
//    it keeps playing with the screen locked like Brew's songs do (the app has the "audio" background mode),
//  - what WebRTC sends when the iPhone hosts is the sound of Brew's own player, taken from each song as it plays
//    (an audio tap on the song, `LiveTap`), never the microphone.
// The sound WebRTC works with is 16-bit, stereo, interleaved (left first), 48 kHz.

/// A small thread-safe ring of 16-bit stereo samples (frames of two Int16) at 48 kHz.
final class LiveRing {
    private var data:[Int16]
    private var read = 0, count = 0          // in samples (two per frame)
    private var lock = os_unfair_lock()
    init(seconds:Double = 6) { data = [Int16](repeating:0,count:Int(48000 * seconds) * 2) }
    func write(_ p:UnsafePointer<Int16>,frames:Int,epoch expected:Int) {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        guard expected == epoch else { return }
        let n = frames * 2, cap = data.count
        if n > cap { return }
        if count + n > cap { let drop = count + n - cap; read = (read + drop) % cap; count -= drop } // too much waiting: oldest goes
        var w = (read + count) % cap
        data.withUnsafeMutableBufferPointer { d in for i in 0..<n { d[w] = p[i]; w += 1; if w == cap { w = 0 } } }
        count += n
    }
    /// Fills `frames` frames; returns how many came from the ring (the rest is silence).
    @discardableResult func read(into p:UnsafeMutablePointer<Int16>,frames:Int) -> Int {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        let want = frames * 2, cap = data.count, got = min(want,count)
        data.withUnsafeBufferPointer { d in var r = read; for i in 0..<got { p[i] = d[r]; r += 1; if r == cap { r = 0 } } }
        read = (read + got) % cap; count -= got
        if got < want { for i in got..<want { p[i] = 0 } }
        return got / 2
    }
    private var epoch = 0
    var generation:Int { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return epoch }
    var frames:Int { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return count / 2 }
    func clear() { os_unfair_lock_lock(&lock); epoch &+= 1; read = 0; count = 0; os_unfair_lock_unlock(&lock) }
}

final class BrewAudioDevice:NSObject,RTCAudioDevice {
    static let shared = BrewAudioDevice()
    static let rate = 48000.0
    /// What the host's player plays, waiting to be sent (filled by LiveTap).
    let outgoing = LiveRing(seconds:10)

    private var adm:RTCAudioDeviceDelegate?  // kept strongly: read on the sound threads (released in terminateDevice)
    private var engine:AVAudioEngine?
    private var source:AVAudioSourceNode?
    private var scratch = UnsafeMutablePointer<Int16>.allocate(capacity:8192 * 2)
    private var recTimer:DispatchSourceTimer?
    private let recQueue = DispatchQueue(label:"brew.live.send",qos:.userInteractive)
    private var recChunk = UnsafeMutablePointer<Int16>.allocate(capacity:480 * 2)
    private var recSent:Int64 = 0
    private var gate = LiveGate()
    private var generation = 0
    private var recStart:UInt64 = 0
    private var interruption:NSObjectProtocol?

    // ---- what WebRTC asks about the device ----
    var deviceInputSampleRate:Double { Self.rate }
    var inputIOBufferDuration:TimeInterval { 0.01 }
    var inputNumberOfChannels:Int { 2 }
    var inputLatency:TimeInterval { 0.01 }
    var deviceOutputSampleRate:Double { Self.rate }
    var outputIOBufferDuration:TimeInterval { 0.01 }
    var outputNumberOfChannels:Int { 2 }
    var outputLatency:TimeInterval { 0.02 }
    private(set) var isInitialized = false
    private(set) var isPlayoutInitialized = false
    private(set) var isPlaying = false
    private(set) var isRecordingInitialized = false
    private(set) var isRecording = false

    func initialize(with delegate:RTCAudioDeviceDelegate) -> Bool { adm = delegate; isInitialized = true; return true }
    func terminateDevice() -> Bool { _ = stopPlayout(); _ = stopRecording(); adm = nil; isInitialized = false; return true }

    // ---- receiving: WebRTC's sound → Brew's audio engine ----
    func initializePlayout() -> Bool { isPlayoutInitialized = true; return true }
    func startPlayout() -> Bool {
        if isPlaying { return true }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback,mode:.default)
        try? s.setActive(true)
        guard let format = AVAudioFormat(standardFormatWithSampleRate:Self.rate,channels:2) else { return false }
        let e = AVAudioEngine()
        let buf = scratch
        let node = AVAudioSourceNode(format:format) { [weak self] silence,stamp,frames,out -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(out)
            let n = Int(min(frames,8192))
            guard let self, let adm = self.adm, list.count >= 2,
                  let l = list[0].mData?.assumingMemoryBound(to:Float.self),
                  let r = list[1].mData?.assumingMemoryBound(to:Float.self) else {
                for b in list { if let m = b.mData { memset(m,0,Int(b.mDataByteSize)) } }
                silence.pointee = true
                return noErr
            }
            var flags = AudioUnitRenderActionFlags()
            var abl = AudioBufferList(mNumberBuffers:1,mBuffers:AudioBuffer(mNumberChannels:2,mDataByteSize:UInt32(n * 4),mData:UnsafeMutableRawPointer(buf)))
            let st = adm.getPlayoutData(&flags,stamp,0,UInt32(n),&abl)
            if st != noErr { for i in 0..<n { l[i] = 0; r[i] = 0 }; return noErr }
            for i in 0..<n { l[i] = Float(buf[2 * i]) / 32768; r[i] = Float(buf[2 * i + 1]) / 32768 }
            return noErr
        }
        e.attach(node)
        e.connect(node,to:e.mainMixerNode,format:format)
        do { try e.start() } catch { return false }
        engine = e; source = node; isPlaying = true
        // a call or Siri stops the engine; afterwards it comes back
        interruption = NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { [weak self] note in
            guard let self, self.isPlaying,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue:raw) == .ended else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            try? self.engine?.start()
        }
        return true
    }
    func stopPlayout() -> Bool {
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        engine?.stop()
        if let source { engine?.detach(source) }
        engine = nil; source = nil; isPlaying = false
        return true
    }
    /// Volume of a friend's live sound (0…1), follows Brew's own volume setting.
    func setVolume(_ v:Float) { engine?.mainMixerNode.outputVolume = max(0,min(1,v)) }

    // ---- sending: Brew's player → WebRTC, in 10 ms pieces on a steady clock ----
    func initializeRecording() -> Bool { isRecordingInitialized = true; return true }
    func startRecording() -> Bool {
        if isRecording { return true }
        gate = LiveGate(); generation = outgoing.generation
        recSent = 0; recStart = DispatchTime.now().uptimeNanoseconds
        let t = DispatchSource.makeTimerSource(flags:.strict,queue:recQueue)
        t.schedule(deadline:.now(),repeating:.milliseconds(10),leeway:.milliseconds(1))
        t.setEventHandler { [weak self] in self?.sendDue() }
        t.resume()
        recTimer = t; isRecording = true
        return true
    }
    func stopRecording() -> Bool { recTimer?.cancel(); recTimer = nil; isRecording = false; return true }
    private func sendDue() {
        guard let adm else { return }
        // as many 10 ms pieces as the wall clock says are due (a late timer catches up, it never drifts)
        let due = Int64((DispatchTime.now().uptimeNanoseconds - recStart) / 10_000_000) + 1
        var n = 0
        if due - recSent > 4 { recSent = due - 1 }
        while recSent < due && n < 4 {
            let current = outgoing.generation
            if current != generation { gate = LiveGate(); generation = current }
            let buffered = outgoing.frames
            if gate.ready(buffered) {
                _ = outgoing.read(into:recChunk,frames:480)
            } else {
                memset(recChunk,0,480 * 4)
            }
            if recSent % 500 == 499 {
                let missed = gate.underruns, target = gate.target
                DispatchQueue.global(qos:.utility).async {
                    NSLog("Brew live: queued=%d ms, reserve=%d ms, underruns=%d",buffered/48,target/48,missed)
                }
            }
            var flags = AudioUnitRenderActionFlags()
            var stamp = AudioTimeStamp()
            stamp.mSampleTime = Double(recSent * 480)
            stamp.mHostTime = mach_absolute_time()
            stamp.mFlags = [.sampleTimeValid,.hostTimeValid]
            var abl = AudioBufferList(mNumberBuffers:1,mBuffers:AudioBuffer(mNumberChannels:2,mDataByteSize:480 * 4,mData:UnsafeMutableRawPointer(recChunk)))
            _ = adm.deliverRecordedData(&flags,&stamp,1,480,&abl,nil,nil)
            recSent += 1; n += 1
        }
        
    }
}

/// Takes the sound of Brew's songs as they play, for hosting with live sound. Each song (AVPlayerItem) gets an audio tap;
/// only the song that plays right now sends (during a crossfade the new song takes over at the handover).
enum LiveTap {
    private static var lock = os_unfair_lock()
    private static var _current:ObjectIdentifier?
    private static var _on = false
    static var on:Bool { get { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return _on } set { os_unfair_lock_lock(&lock); _on = newValue; os_unfair_lock_unlock(&lock); if !newValue { BrewAudioDevice.shared.outgoing.clear() } } }
    static func setCurrent(_ item:AVPlayerItem?) {
        let next = item.map(ObjectIdentifier.init)
        os_unfair_lock_lock(&lock)
        if next != _current {
            _current = next
            if _on { BrewAudioDevice.shared.outgoing.clear() }
        }
        os_unfair_lock_unlock(&lock)
    }
    static func sends(_ id:ObjectIdentifier) -> Bool { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return _on && _current == id }

    /// What one tap keeps: its song, and the converter from the song's format to 48 kHz 16-bit stereo.
    final class Box {
        let item:ObjectIdentifier
        var converter:AVAudioConverter?
        var inFormat:AVAudioFormat?
        var out:AVAudioPCMBuffer?
        let shaper = SoundShaper()   // (1.0.1) equalizer and Even volume
        init(_ item:ObjectIdentifier) { self.item = item }
    }

    /// Adds the tap to a song if it has none yet. Safe to call more than once; the sound itself is unchanged.
    static func attach(_ item:AVPlayerItem,song:String? = nil) {
        if item.audioMix != nil { return }
        Task {
            guard let track = try? await item.asset.loadTracks(withMediaType:.audio).first else { return }
            await MainActor.run { install(item,track,song) }
        }
    }
    @MainActor private static func install(_ item:AVPlayerItem,_ track:AVAssetTrack,_ song:String?) {
        if item.audioMix != nil { return }
        let box = Box(ObjectIdentifier(item))
        // (1.0.1) Even volume: only for files on this iPhone; the level arrives a moment later and is faded in
        if let song, let url = (item.asset as? AVURLAsset)?.url, url.isFileURL {
            let shaper = box.shaper
            Task.detached(priority:.utility) { if let db = await Loudness.shared.gain(song,url) { shaper.setGain(db:db) } }
        }
        var callbacks = MTAudioProcessingTapCallbacks(
            version:kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo:UnsafeMutableRawPointer(Unmanaged.passRetained(box).toOpaque()),
            init:{ _,clientInfo,storage in storage.pointee = clientInfo },
            finalize:{ tap in Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare:{ tap,maxFrames,format in
                let box = Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                var asbd = format.pointee
                guard let inF = AVAudioFormat(streamDescription:&asbd),
                      let outF = AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:BrewAudioDevice.rate,channels:2,interleaved:true) else { return }
                box.shaper.prepare(rate:asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0 && asbd.mBitsPerChannel == 32 ? asbd.mSampleRate : 0)
                box.inFormat = inF
                box.converter = AVAudioConverter(from:inF,to:outF)
                let cap = AVAudioFrameCount(Double(max(4096,Int(maxFrames))) * BrewAudioDevice.rate / max(8000,inF.sampleRate)) + 512
                box.out = AVAudioPCMBuffer(pcmFormat:outF,frameCapacity:cap)
            },
            unprepare:{ tap in
                let box = Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                box.converter = nil; box.out = nil; box.inFormat = nil
            },
            process:{ tap,frames,_,bufferList,framesOut,flagsOut in
                // the song's own sound passes on unchanged; a copy goes to the friends when this song is the one playing
                guard MTAudioProcessingTapGetSourceAudio(tap,frames,bufferList,flagsOut,nil,framesOut) == noErr else { return }
                let box = Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                // (1.0.1) your own equalizer comes last, after the friends' copy was taken
                defer { box.shaper.run(UnsafeMutableAudioBufferListPointer(bufferList),frames:Int(framesOut.pointee)) }
                let stream = BrewAudioDevice.shared.outgoing
                let epoch = stream.generation
                guard LiveTap.sends(box.item), let conv = box.converter, let inF = box.inFormat, let out = box.out,
                      let input = AVAudioPCMBuffer(pcmFormat:inF,bufferListNoCopy:bufferList,deallocator:nil) else { return }
                input.frameLength = AVAudioFrameCount(framesOut.pointee)
                out.frameLength = 0
                var given = false
                var error:NSError?
                _ = conv.convert(to:out,error:&error) { _,status in
                    if given { status.pointee = .noDataNow; return nil }
                    given = true; status.pointee = .haveData; return input
                }
                if out.frameLength > 0, let p = out.int16ChannelData?[0] { stream.write(p,frames:Int(out.frameLength),epoch:epoch) }
            })
        // Apple changed this function's last argument: older SDKs (Xcode 16) hand back an Unmanaged tap, the iOS 26 SDK
        // (Xcode 26, used for TestFlight) hands back the tap itself.
        #if compiler(>=6.2)
        var made:MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault,&callbacks,kMTAudioProcessingTapCreationFlag_PostEffects,&made) == noErr, let tap = made else {
            Unmanaged<Box>.fromOpaque(callbacks.clientInfo!).release()
            return
        }
        #else
        var made:Unmanaged<MTAudioProcessingTap>?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault,&callbacks,kMTAudioProcessingTapCreationFlag_PostEffects,&made) == noErr, let made else {
            Unmanaged<Box>.fromOpaque(callbacks.clientInfo!).release()
            return
        }
        let tap = made.takeRetainedValue()
        #endif
        let params = AVMutableAudioMixInputParameters(track:track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
    }
}
 
// The tap can deliver several seconds in a burst. Never drop a full burst just
// because more than four seconds are waiting. Re-prime only after a real gap.
struct LiveGate {
    private(set) var target = 36_000
    private(set) var underruns = 0
    private var priming = true
    private var waited = 0
    private var stable = 0
    mutating func ready(_ frames:Int) -> Bool {
        if !priming && frames < 480 {
            priming = true
            underruns += 1
            target = min(96_000, target + 24_000)
            stable = 0
        }
        if priming {
            if frames >= 480 { waited += 1 }
            guard frames >= target || (frames >= 480 && waited >= 210) else { return false }
            priming = false
            waited = 0
        }
        stable += 1
        if stable >= 1500 {
            target = max(36_000, target - 12_000)
            stable = 0
        }
        return true
    }
}
