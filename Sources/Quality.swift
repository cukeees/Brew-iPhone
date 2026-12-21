import SwiftUI
import AVFoundation
import AudioToolbox

// (0.11) How good the playing file is, like Brew on Windows: "FLAC · 24-bit · 96 kHz" with a LOSSLESS / HI-RES tag,
// or "MP3 · 320 kbps". Read from the file itself (your own music, a download, or the stream from cukees.com),
// so it says what is really playing.
struct FileQuality: Equatable {
    let id: String
    var codec: String
    var lossless: Bool
    var bits: Int?
    var sampleRate: Double?
    var kbps: Int?
    var channels: Int?

    var hiRes: Bool { lossless && ((bits ?? 0) > 16 || (sampleRate ?? 0) > 48000) }
    var tag: String? { hiRes ? "HI-RES" : lossless ? "LOSSLESS" : nil }
    private var kHz: String? {
        guard let r = sampleRate, r > 0 else { return nil }
        let k = r / 1000
        return (k.rounded() == k ? String(Int(k)) : String(format: "%.1f", k)) + " kHz"
    }
    // short: what matters most; long (tap): everything
    func text(long: Bool) -> String {
        var parts = [codec]
        if lossless {
            if let b = bits { parts.append("\(b)-bit") }
            if let k = kHz { parts.append(k) }
            if long, let r = kbps { parts.append(r.formatted() + " kbps") }
        } else {
            if let r = kbps { parts.append("\(r) kbps") }
            if long, let k = kHz { parts.append(k) }
        }
        if long, let c = channels { parts.append(c == 1 ? "mono" : c == 2 ? "stereo" : "\(c) channels") }
        return parts.joined(separator: " · ")
    }

    static func read(_ asset: AVAsset, id: String, file: URL?) async -> FileQuality? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let desc = try? await track.load(.formatDescriptions).first,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee else { return nil }
        let rate = try? await track.load(.estimatedDataRate)
        var q = FileQuality(id: id, codec: "Audio", lossless: false, bits: nil,
                            sampleRate: asbd.mSampleRate > 0 ? asbd.mSampleRate : nil, kbps: nil,
                            channels: asbd.mChannelsPerFrame > 0 ? Int(asbd.mChannelsPerFrame) : nil)
        // ALAC and FLAC keep the source bit depth in the format flags
        func losslessBits(_ flags: UInt32) -> Int? {
            switch flags {
            case kAppleLosslessFormatFlag_16BitSourceData: return 16
            case kAppleLosslessFormatFlag_20BitSourceData: return 20
            case kAppleLosslessFormatFlag_24BitSourceData: return 24
            case kAppleLosslessFormatFlag_32BitSourceData: return 32
            default: return nil
            }
        }
        switch asbd.mFormatID {
        case kAudioFormatMPEGLayer3: q.codec = "MP3"
        case kAudioFormatMPEG4AAC: q.codec = "AAC"
        case kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: q.codec = "HE-AAC"
        case kAudioFormatOpus: q.codec = "Opus"
        case kAudioFormatAC3: q.codec = "AC-3"
        case kAudioFormatEnhancedAC3: q.codec = "E-AC-3"
        case kAudioFormatAppleLossless: q.codec = "ALAC"; q.lossless = true; q.bits = losslessBits(asbd.mFormatFlags)
        case kAudioFormatFLAC: q.codec = "FLAC"; q.lossless = true; q.bits = losslessBits(asbd.mFormatFlags)
        case kAudioFormatLinearPCM:
            let ext = (file?.pathExtension ?? (asset as? AVURLAsset)?.url.pathExtension ?? "").lowercased()
            q.codec = ext == "aif" || ext == "aiff" ? "AIFF" : "WAV"
            q.lossless = true
            q.bits = asbd.mBitsPerChannel > 0 ? Int(asbd.mBitsPerChannel) : nil
        default: break
        }
        if let r = rate, r > 0 { q.kbps = Int((Double(r) / 1000).rounded()) }
        // no rate in the header (some FLAC and VBR MP3 files): size ÷ length, for files on this iPhone
        if q.kbps == nil, let file, let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           let d = try? await asset.load(.duration).seconds, d.isFinite, d > 1 {
            q.kbps = Int((Double(size) * 8 / d / 1000).rounded())
        }
        return q
    }
}

// The line under the artist on the Now Playing screen. Tap it for the full details.
struct QualityLine: View {
    let quality: FileQuality
    @State private var long = false
    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { long.toggle() } } label: {
            HStack(spacing: 6) {
                if let tag = quality.tag {
                    Text(tag).font(.brew(9.5, "ExtraBold")).tracking(0.6)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(quality.hiRes ? Color.rose : Color.veil.opacity(0.18)))
                        .foregroundStyle(quality.hiRes ? Color.roast : Color.cream)
                }
                Text(quality.text(long: long)).font(.brew(12, "Bold")).foregroundStyle(Color.veil.opacity(0.62))
                    .contentTransition(.interpolate)
            }.lineLimit(1).frame(minHeight: 22)
        }.buttonStyle(BrewPress())
            .accessibilityLabel("File quality: " + [quality.tag?.lowercased(), quality.text(long: true)].compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint(long ? "Shows less" : "Shows more")
    }
}
