import AVFoundation

/// (1.2) Where a song really starts and ends, like on the computer (edges.js): silence before the first sound and after the last
/// one is a gap too. Looked up once per file on this iPhone and remembered. Only at the very start and end, never a pause inside
/// a song, and the files aren't changed.
@MainActor final class Edges {
    static let shared = Edges()
    static let loud:Int16 = 33          // 0.001 of full, -60 dB
    private var known = (UserDefaults.standard.dictionary(forKey:"brewEdges") as? [String:[Double]] ?? [:])
    private var running = Set<String>()
    /// where the sound starts (0 = right away)
    nonisolated static func start(_ e:[Double]) -> Double { e.count == 3 && e[0] > 0.2 ? max(0,e[0] - 0.06) : 0 }
    /// where it ends, or nil when it goes to the end of the file
    nonisolated static func end(_ e:[Double]) -> Double? { e.count == 3 && e[2] - e[1] > 0.2 ? min(e[2],e[1] + 0.06) : nil }
    /// `next` songs start at their first sound; a song you start yourself starts at its beginning
    func fit(_ item:AVPlayerItem,_ id:String,_ file:URL,next:Bool) {
        if let e = known[id] { set(item,e,next:next); return }
        guard !running.contains(id) else { return }
        running.insert(id)
        Task { [weak item] in
            let e = await Task.detached(priority:.utility) { await Edges.measure(file) }.value
            running.remove(id)
            guard let e else { return }
            if known.count > 4000 { for k in known.keys.prefix(500) { known[k] = nil } }
            known[id] = e; UserDefaults.standard.set(known,forKey:"brewEdges")
            // not into the song that plays already: only its end may still be set
            if let item { set(item,e,next:next && item.currentTime().seconds < 0.01 && item.timebase.map { CMTimebaseGetRate($0) == 0 } ?? true) }
        }
    }
    private func set(_ item:AVPlayerItem,_ e:[Double],next:Bool) {
        if let end = Edges.end(e) { item.forwardPlaybackEndTime = CMTime(seconds:end,preferredTimescale:44100) }
        let start = Edges.start(e)
        if next && start > 0 { item.seek(to:CMTime(seconds:start,preferredTimescale:44100),toleranceBefore:.zero,toleranceAfter:.zero,completionHandler:nil) }
    }
    func start(of id:String) -> Double { known[id].map(Edges.start) ?? 0 }
    /// [first sound, last sound, length] in seconds
    nonisolated static func measure(_ file:URL) async -> [Double]? {
        let asset = AVURLAsset(url:file,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true])
        guard let track = try? await asset.loadTracks(withMediaType:.audio).first, let d = try? await asset.load(.duration).seconds, d.isFinite, d > 5, d < 7200 else { return nil }
        guard let first = scan(asset,track,0,min(d,40),last:false) else { return nil }
        var last = scan(asset,track,max(0,d - 25),d,last:true)
        if last == nil, d > 25 { last = scan(asset,track,max(0,d - 180),d,last:true) }
        guard let last, last > first else { return nil }
        return [first,last,d]
    }
    nonisolated private static func scan(_ asset:AVAsset,_ track:AVAssetTrack,_ from:Double,_ to:Double,last:Bool) -> Double? {
        guard let reader = try? AVAssetReader(asset:asset) else { return nil }
        let rate = 22050.0
        let out = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:2,
            AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { return nil }
        reader.add(out)
        reader.timeRange = CMTimeRange(start:CMTime(seconds:from,preferredTimescale:44100),end:CMTime(seconds:to,preferredTimescale:44100))
        guard reader.startReading() else { return nil }
        var hit:Double?
        while let sample = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let at = CMSampleBufferGetPresentationTimeStamp(sample).seconds, count = CMBlockBufferGetDataLength(block) / 2
            var v = [Int16](repeating:0,count:count)
            guard count > 0, v.withUnsafeMutableBytes({ CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:count * 2,destination:$0.baseAddress!) }) == noErr else { continue }
            let isLoud = { (x:Int16) in x > loud || x < -loud }
            if last { if let i = v.lastIndex(where:isLoud) { hit = at + Double(i / 2 + 1) / rate } }
            else if let i = v.firstIndex(where:isLoud) { reader.cancelReading(); return max(0,at + Double(i / 2) / rate) }
        }
        return reader.status == .completed ? hit : nil
    }
}
