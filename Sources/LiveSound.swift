import SwiftUI
import AVFoundation
import WebRTC

// (6.9 build 27) Live sound on the iPhone for listening together, with the native WebRTC library.
//
// Listening: when you join a session and don't have the song, you hear the host's sound live (Cloudflare Realtime), like
// on the computer and on cukees.com/app. Hosting: friends who don't have the song hear what this iPhone plays.
// The sound goes through Brew's own sound device (LiveAudio.swift), so it plays as music and keeps going when the
// screen locks. The steps with cukees.com are the same as on the website: POST /api/together/<id>/rtc with
//   listen  → the server's offer;  answer → this phone's answer        (listening)
//   publish → this phone's offer, the server's answer;  stop            (hosting)

/// One factory for the whole app, built on Brew's sound device.
enum LiveRTC {
    static let factory:RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(encoderFactory:nil,decoderFactory:nil,audioDevice:BrewAudioDevice.shared)
    }()
    /// (build 31) relay addresses from cukees.com (Cloudflare TURN), so live sound gets through work and school Wi-Fi that
    /// blocks WebRTC's direct way. Asked once per session and kept for 3 hours (they are good for 6).
    private static var iceKeep:(at:Date,servers:[RTCIceServer])?
    static func config(room rid:String) async -> RTCConfiguration {
        if iceKeep == nil || Date().timeIntervalSince(iceKeep!.at) > 3 * 3600 {
            if let d = try? await API.call("/api/together/\(rid)/rtc",["op":"ice"]),
               let j = try? JSONSerialization.jsonObject(with:d) as? [String:Any], let list = j["iceServers"] as? [[String:Any]] {
                let servers:[RTCIceServer] = list.compactMap { e in
                    let urls = (e["urls"] as? [String]) ?? ((e["urls"] as? String).map { [$0] } ?? [])
                    guard !urls.isEmpty else { return nil }
                    return RTCIceServer(urlStrings:urls,username:e["username"] as? String,credential:e["credential"] as? String)
                }
                if !servers.isEmpty { iceKeep = (Date(),servers) }
            }
        }
        return config(iceKeep?.servers)
    }
    static func config(_ servers:[RTCIceServer]? = nil) -> RTCConfiguration {
        let c = RTCConfiguration()
        c.iceServers = servers ?? [RTCIceServer(urlStrings:["stun:stun.cloudflare.com:3478"])]
        c.sdpSemantics = .unifiedPlan
        c.bundlePolicy = .maxBundle
        c.continualGatheringPolicy = .gatherOnce
        return c
    }
    @MainActor static func monitor(_ connection:RTCPeerConnection) {
        Task { [weak connection] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(5)) } catch { return }
                guard let connection, connection.connectionState != .closed else { return }
                connection.statistics { report in
                    for stat in report.statistics.values where stat.type == "remote-inbound-rtp" || stat.type == "inbound-rtp" {
                        let lost = stat.values["packetsLost"] as? NSNumber
                        let jitter = stat.values["jitter"] as? NSNumber
                        NSLog("Brew live %@: lost=%@ jitterSeconds=%@",stat.type,lost?.stringValue ?? "?",jitter?.stringValue ?? "?")
                    }
                }
            }
        }
    }
    static let none = RTCMediaConstraints(mandatoryConstraints:nil,optionalConstraints:nil)
    /// Music, not a phone call: no echo cancelling, no noise removal, no automatic loudness, no low cut.
    static let music = RTCMediaConstraints(mandatoryConstraints:[
        "googEchoCancellation":"false","googAutoGainControl":"false","googNoiseSuppression":"false",
        "googHighpassFilter":"false","googTypingNoiseDetection":"false","googAudioMirroring":"false"],optionalConstraints:nil)
    /// Stereo and 256 kbit/s for Opus (the same change the website makes to the connection text).
    static func hifi(_ sdp:String) -> String {
        sdp.components(separatedBy:"\r\n").map { line in
            guard line.hasPrefix("a=fmtp:"), line.contains("useinbandfec=1"), !line.contains("stereo=") else { return line }
            return line + ";stereo=1;sprop-stereo=1;maxaveragebitrate=256000;usedtx=0;cbr=0"
        }.joined(separator:"\r\n")
    }
    static func setRemote(_ pc:RTCPeerConnection,_ type:RTCSdpType,_ sdp:String) async throws {
        try await withCheckedThrowingContinuation { (c:CheckedContinuation<Void,Error>) in
            pc.setRemoteDescription(RTCSessionDescription(type:type,sdp:sdp)) { e in if let e { c.resume(throwing:e) } else { c.resume() } }
        }
    }
    static func setLocal(_ pc:RTCPeerConnection,_ d:RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (c:CheckedContinuation<Void,Error>) in
            pc.setLocalDescription(d) { e in if let e { c.resume(throwing:e) } else { c.resume() } }
        }
    }
    static func answer(_ pc:RTCPeerConnection) async throws -> RTCSessionDescription {
        try await withCheckedThrowingContinuation { (c:CheckedContinuation<RTCSessionDescription,Error>) in
            pc.answer(for:none) { d,e in if let d { c.resume(returning:d) } else { c.resume(throwing:e ?? NSError(domain:"Brew",code:-1)) } }
        }
    }
    static func offer(_ pc:RTCPeerConnection) async throws -> RTCSessionDescription {
        try await withCheckedThrowingContinuation { (c:CheckedContinuation<RTCSessionDescription,Error>) in
            pc.offer(for:none) { d,e in if let d { c.resume(returning:d) } else { c.resume(throwing:e ?? NSError(domain:"Brew",code:-1)) } }
        }
    }
}

/// Watches one connection and says when it is up or has dropped.
final class LiveWatch:NSObject,RTCPeerConnectionDelegate {
    let changed:(RTCPeerConnectionState) -> Void
    init(_ changed:@escaping (RTCPeerConnectionState) -> Void) { self.changed = changed }
    func peerConnection(_ peerConnection:RTCPeerConnection,didChange newState:RTCPeerConnectionState) { changed(newState) }
    func peerConnection(_ peerConnection:RTCPeerConnection,didChange stateChanged:RTCSignalingState) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didAdd stream:RTCMediaStream) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didRemove stream:RTCMediaStream) { }
    func peerConnectionShouldNegotiate(_ peerConnection:RTCPeerConnection) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didChange newState:RTCIceConnectionState) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didChange newState:RTCIceGatheringState) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didGenerate candidate:RTCIceCandidate) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didRemove candidates:[RTCIceCandidate]) { }
    func peerConnection(_ peerConnection:RTCPeerConnection,didOpen dataChannel:RTCDataChannel) { }
}

/// Listening to a friend's live sound.
@MainActor final class LiveSound:ObservableObject {
    static let shared = LiveSound()
    /// "" = off, "wait" = connecting, "on" = you hear the host, "retry" = it dropped and is tried again, "full" = no room
    @Published var state = ""
    private var pc:RTCPeerConnection?
    private var watch:LiveWatch?
    private var room = "", key = ""
    private var busy = false, fails = 0
    private var waitUntil = Date.distantPast

    /// Called on every check of the session. `live` is the id of the host's stream (nil when the host sends none);
    /// `want` is true while this phone doesn't have the song that plays.
    func sync(room rid:String,live:String?,want:Bool) {
        guard want, let live, !live.isEmpty else { if pc != nil || !state.isEmpty || !room.isEmpty { stop() }; return }
        if busy || Date() < waitUntil { return }
        if key == live && room == rid && pc != nil && (state == "on" || state == "wait") { return }
        Task { await listen(rid,live) }
    }
    func stop() {
        close()
        key = ""; room = ""; state = ""; fails = 0; waitUntil = .distantPast
    }
    /// Kept for the screen: with the native library iOS never asks for a tap first.
    func tapToHear() { }

    private func close() { pc?.close(); pc = nil; watch = nil }
    private func failed() {
        close(); key = ""; fails += 1
        waitUntil = Date().addingTimeInterval(min(60,4 * Double(fails)))
        state = "retry"
    }
    private func listen(_ rid:String,_ live:String) async {
        busy = true; defer { busy = false }
        close()
        room = rid; key = live; state = "wait"
        let w = LiveWatch { [weak self] s in
            Task { @MainActor in
                guard let self, self.key == live else { return }
                if s == .connected { self.state = "on"; self.fails = 0 }
                else if s == .failed || s == .closed { self.failed() }
            }
        }
        let cfg = await LiveRTC.config(room:rid)
        guard room == rid, key == live else { return }
        guard let conn = LiveRTC.factory.peerConnection(with:cfg,constraints:LiveRTC.none,delegate:w) else { failed(); return }
        pc = conn; watch = w
        LiveRTC.monitor(conn)
        do {
            let got = try await API.call("/api/together/\(rid)/rtc",["op":"listen"])
            guard let j = try JSONSerialization.jsonObject(with:got) as? [String:Any],
                  let offer = j["sdp"] as? String, let sid = j["sid"] as? String, let sig = j["sig"] as? String else { failed(); return }
            guard room == rid, key == live, pc === conn else { return }
            try await LiveRTC.setRemote(conn,.offer,offer)
            let ans = try await LiveRTC.answer(conn)
            let mine = RTCSessionDescription(type:.answer,sdp:LiveRTC.hifi(ans.sdp))
            do { try await LiveRTC.setLocal(conn,mine) } catch { try await LiveRTC.setLocal(conn,ans) }
            guard room == rid, key == live, pc === conn else { return }
            _ = try await API.call("/api/together/\(rid)/rtc",["op":"answer","sid":sid,"sig":sig,"sdp":conn.localDescription?.sdp ?? mine.sdp])
        } catch {
            guard room == rid, pc === conn || pc == nil else { return }
            let code = (error as NSError).code
            if code == 409 { close(); key = ""; state = "full"; waitUntil = Date().addingTimeInterval(30) } // full, or the host stopped sending
            else if code == 503 { stop() }                                                                 // live sound isn't switched on
            else { failed() }
        }
    }
}

/// Hosting with live sound: friends without the song hear what this iPhone plays.
@MainActor final class LiveHost:ObservableObject {
    static let shared = LiveHost()
    /// The host's own switch (on by default), like "Turn off" on the computer.
    @Published var on = UserDefaults.standard.object(forKey:"brewLiveHost") as? Bool ?? true { didSet { UserDefaults.standard.set(on,forKey:"brewLiveHost"); if !on { stop(tell:true) } } }
    /// "" = off, "wait" = starting, "on" = friends can hear you, "retry" = it dropped, "no" = live sound isn't available
    @Published var state = ""
    weak var player:Player?
    private var pc:RTCPeerConnection?
    private var watch:LiveWatch?
    private var track:RTCAudioTrack?
    private var room = ""
    private var busy = false, fails = 0
    private var waitUntil = Date.distantPast

    /// Called on every check while hosting. `canLive`: the server has live sound switched on. `need` (build 31): a friend
    /// without the song is listening right now. Sound is only sent then: nothing is sent to nobody.
    func sync(room rid:String,canLive:Bool,need:Bool) {
        guard on, canLive else { if pc != nil { stop(tell:true) }; if !canLive { state = "no" }; return }
        guard need else { if pc != nil && !busy { stop(tell:true) }; if state != "no" { state = "idle" }; return }
        if busy || Date() < waitUntil { return }
        if room == rid && pc != nil && (state == "on" || state == "wait") { return }
        Task { await publish(rid) }
    }
    func stop(tell:Bool) {
        let rid = room
        pc?.close(); pc = nil; watch = nil; track = nil
        LiveTap.on = false
        room = ""; if state != "no" { state = "" }; fails = 0; waitUntil = .distantPast
        if tell && !rid.isEmpty { Task { _ = try? await API.call("/api/together/\(rid)/rtc",["op":"stop"]) } }
    }
    private func failed() {
        pc?.close(); pc = nil; watch = nil; track = nil; LiveTap.on = false
        fails += 1; waitUntil = Date().addingTimeInterval(min(60,4 * Double(fails))); state = "retry"
    }
    private func publish(_ rid:String) async {
        busy = true; defer { busy = false }
        pc?.close(); pc = nil
        room = rid; state = "wait"
        // the songs start giving their sound (the ones already queued too)
        LiveTap.on = true
        player?.liveTaps()
        let w = LiveWatch { [weak self] s in
            Task { @MainActor in
                guard let self, self.room == rid else { return }
                if s == .connected { self.state = "on"; self.fails = 0 }
                else if s == .failed || s == .closed { self.failed() }
            }
        }
        let cfg = await LiveRTC.config(room:rid)
        guard room == rid else { return }
        guard let conn = LiveRTC.factory.peerConnection(with:cfg,constraints:LiveRTC.none,delegate:w) else { failed(); return }
        pc = conn; watch = w
        LiveRTC.monitor(conn)
        let source = LiveRTC.factory.audioSource(with:LiveRTC.music)
        let t = LiveRTC.factory.audioTrack(with:source,trackId:"brew")
        track = t
        let ti = RTCRtpTransceiverInit()
        ti.direction = .sendOnly
        ti.streamIds = ["brew"]
        let tr = conn.addTransceiver(with:t,init:ti)
        do {
            let off = try await LiveRTC.offer(conn)
            let mine = RTCSessionDescription(type:.offer,sdp:LiveRTC.hifi(off.sdp))
            do { try await LiveRTC.setLocal(conn,mine) } catch { try await LiveRTC.setLocal(conn,off) }
            guard room == rid, pc === conn else { return }
            let mid = tr?.mid.isEmpty == false ? tr!.mid : "0"
            let got = try await API.call("/api/together/\(rid)/rtc",["op":"publish","sdp":conn.localDescription?.sdp ?? mine.sdp,"mid":mid])
            guard let j = try JSONSerialization.jsonObject(with:got) as? [String:Any], let ans = j["sdp"] as? String else { failed(); return }
            guard room == rid, pc === conn else { return }
            do { try await LiveRTC.setRemote(conn,.answer,LiveRTC.hifi(ans)) } catch { try await LiveRTC.setRemote(conn,.answer,ans) }
        } catch {
            guard room == rid else { return }
            let code = (error as NSError).code
            if code == 503 { stop(tell:false); state = "no" }
            else if code == 409 { pc?.close(); pc = nil; watch = nil; track = nil; LiveTap.on = false; state = "idle" } // nobody needs it after all
            else { failed() }
        }
    }
}
