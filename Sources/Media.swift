import Combine
import CryptoKit
import UniformTypeIdentifiers
import SwiftUI
import AVFoundation
import UIKit

@MainActor final class BrewSounds {
    static let shared = BrewSounds()
    var players = [String:AVAudioPlayer]()
    var last = Date.distantPast
    func stop() { for item in players.values { item.stop() } }
    func play(_ key:String) {
        guard UserDefaults.standard.object(forKey:"interfaceSounds") as? Bool != false,
              UIApplication.shared.applicationState == .active,
              !AVAudioSession.sharedInstance().isOtherAudioPlaying,
              Date().timeIntervalSince(last) > 0.095,
              let url = Bundle.main.url(forResource:"brew-"+key,withExtension:"wav") else { return }
        if players[key] == nil { players[key] = try? AVAudioPlayer(contentsOf:url) }
        players[key]?.currentTime = 0
        players[key]?.play()
        last = Date()
    }
}

extension Player {
    func sound(_ key:String) {
        if !playing && !isRunning { BrewSounds.shared.play(key) }
    }
}

final class MovieSurface:UIView {
    override class var layerClass:AnyClass { AVPlayerLayer.self }
    var screen:AVPlayerLayer { layer as! AVPlayerLayer }
}
struct VideoLayer:UIViewRepresentable {
    let player:AVPlayer
    func makeUIView(context:Context) -> MovieSurface {
        let v = MovieSurface()
        v.screen.videoGravity = .resizeAspect
        v.screen.player = player
        return v
    }
    func updateUIView(_ view:MovieSurface, context:Context) { view.screen.player = player }
    static func dismantleUIView(_ view:MovieSurface, coordinator:()) { view.screen.player = nil }
}

// Linked Brew videos use an independent, silent timeline. Music remains the transport.
struct BrewMovie:View {
    let key:String
    let mobile:Bool
    let offset:Double
    @ObservedObject var clock:PlaybackProgress
    // The song whose cover glows softly around the video (the full-screen player).
    var glow:Song? = nil
    var localMovie:URL? = nil
    @EnvironmentObject var p:Player
    @Environment(\.scenePhase) private var phase
    @State private var movieAspect: CGFloat = 16.0 / 9.0
    @State private var film = AVPlayer()
    @State private var triedOriginal = false
    @State private var failed = false
    @State private var visible = false
    @State private var lastSeek = Date.distantPast
    @State private var opened = Date()
    var body:some View {
        ZStack {
            Color.clear
            VideoLayer(player:film)
                .aspectRatio(movieAspect, contentMode:.fit)
                .modifier(SoftEdges(feather:26))
                .background { if let glow { AmbientGlow(song:glow) } }
                .opacity(visible ? 1 : 0)
            if !visible {
                if failed { Text("Video unavailable · audio continues").font(.brew(14)) }
                else if clock.time < offset { Text("Video starts in \(Int(ceil(offset-clock.time)))s") }
                else if let item = film.currentItem, item.duration.seconds.isFinite && clock.time-offset >= item.duration.seconds { Text("Video ended") }
                else { ProgressView() }
            }
        }
        .onAppear { open(mobile) }
        .onChange(of:clock.time) { sync() }
        .onChange(of:p.playing) { sync() }
        .onChange(of:phase) { sync() }
        .onReceive(Timer.publish(every:0.4,on:.main,in:.common).autoconnect()) { _ in sync() }
        .onDisappear { film.pause(); film.replaceCurrentItem(with:nil) }
    }
    func open(_ light:Bool) {
        opened = Date()
        triedOriginal = !light
        failed = false
        visible = false
        lastSeek = .distantPast
        film.isMuted = true
        film.allowsExternalPlayback = false
        film.preventsDisplaySleepDuringVideoPlayback = false
        #if DEBUG
        if p.preview, let local = Bundle.main.url(forResource:"Clock",withExtension:"mp4") {
            film.replaceCurrentItem(with:AVPlayerItem(url:local))
            return
        }
        #endif
        if let localMovie { film.replaceCurrentItem(with:AVPlayerItem(url:localMovie)); return }
        let url = API.root.appendingPathComponent("m/v/"+key+(light ? ".m" : ""))
        let cookies = HTTPCookieStorage.shared.cookies(for:url) ?? []
        let asset = AVURLAsset(url:url,options:[AVURLAssetHTTPCookiesKey:cookies])
        film.replaceCurrentItem(with:AVPlayerItem(asset:asset))
    }
    func sync() {
        guard let item = film.currentItem, phase == .active else { film.pause(); return }
        if item.status == .failed || (item.status == .unknown && Date().timeIntervalSince(opened)>14) {
            if !triedOriginal { open(false) }
            else { failed = true; visible = false; film.pause() }
            return
        }
        guard item.status == .readyToPlay else { return }
        let size = item.presentationSize
        if size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite {
            let ratio = size.width / size.height
            if movieAspect != ratio { movieAspect = ratio }
        }
        let target = clock.time-offset
        if target < 0 || (item.duration.seconds.isFinite && target >= item.duration.seconds) {
            visible = false
            film.pause()
            return
        }
        visible = true
        let drift = target-film.currentTime().seconds
        if abs(drift) > (p.playing ? 0.38 : 0.08), Date().timeIntervalSince(lastSeek)>0.35 {
            lastSeek = Date()
            let tolerance = CMTime(seconds:0.05,preferredTimescale:600)
            film.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:tolerance,toleranceAfter:tolerance)
        }
        if !p.playing { film.pause(); return }
        let rate = p.speed * (abs(drift)>0.12 ? (drift>0 ? 1.035 : 0.965) : 1)
        if film.rate != rate { film.rate = rate }
    }
}

// Videos are private copies on this phone. Never use a server key as a path.
@MainActor final class PhoneVideos:ObservableObject {
    static let shared = PhoneVideos()
    @Published var revision = 0
    private func dest(_ id:String,_ account:Int) -> URL {
        let name = SHA256.hash(data:Data("\(account):\(id)".utf8)).map { String(format:"%02x",$0) }.joined()
        return BrewFiles.folder.appendingPathComponent("videos").appendingPathComponent(name+".mp4")
    }
    func url(_ id:String,_ account:Int?) -> URL? {
        guard let account else { return nil }
        let file = dest(id,account)
        let mov = file.deletingPathExtension().appendingPathExtension("mov")
        if FileManager.default.fileExists(atPath:mov.path) { return mov }
        return FileManager.default.fileExists(atPath:file.path) ? file : nil
    }
    func unlink(_ id:String,_ account:Int) throws {
        while let file = url(id,account) {
            try FileManager.default.removeItem(at:file)
            revision &+= 1
        }
    }
    func link(_ source:URL,_ id:String,_ account:Int) async throws {
        let ext = source.pathExtension.lowercased()
        guard ["mov","mp4","m4v"].contains(ext) else { throw CocoaError(.fileReadCorruptFile) }
        let file = dest(id,account).deletingPathExtension().appendingPathExtension(ext == "mov" ? "mov" : "mp4")
        let old = url(id,account)
        try await Task.detached(priority:.utility) {
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default, dir = file.deletingLastPathComponent()
            try fm.createDirectory(at:dir,withIntermediateDirectories:true)
            let tmp = dir.appendingPathComponent(UUID().uuidString+"."+file.pathExtension)
            defer { try? fm.removeItem(at:tmp) }
            try fm.copyItem(at:source,to:tmp)
            let asset = AVURLAsset(url:tmp)
            guard try await asset.load(.isPlayable),
                  !(try await asset.loadTracks(withMediaType:.video)).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            if fm.fileExists(atPath:file.path) { _ = try fm.replaceItemAt(file,withItemAt:tmp) }
            else { try fm.moveItem(at:tmp,to:file) }
            if let old, old != file {
                do { try fm.removeItem(at:old) }
                catch { try? fm.removeItem(at:file); throw error }
            }
        }.value
        revision &+= 1
    }
}
