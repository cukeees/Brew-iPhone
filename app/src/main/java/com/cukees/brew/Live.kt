package com.cukees.brew

import android.media.AudioAttributes
import android.os.SystemClock
import androidx.compose.runtime.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import org.webrtc.*
import org.webrtc.audio.JavaAudioDeviceModule
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Live sound while listening together (WebRTC). What a friend sends plays as music; what you send is the song, never the microphone. */
object Rtc {
    /** the library's recorder runs without a microphone: what it hands out is the song that plays */
    const val canHost = true
    private val song = JavaAudioDeviceModule.AudioBufferCallback { b, _, ch, rate, _, at -> val n = b.capacity(); b.clear(); b.order(java.nio.ByteOrder.nativeOrder()); if (Tap.live && ch == 2 && rate == 48000) Tap.take(b, n / 4) else while (b.hasRemaining()) b.put(0); b.clear(); pace(n * 1_000_000_000L / (rate * ch * 2L)); at }
    /** (the library says 0 bytes when the microphone is off, so the buffer's own size counts.) Without a microphone nothing slows the library's loop down: this keeps it at the speed of the sound. Otherwise it fills the memory within seconds */
    private var due = 0L
    private fun pace(ns: Long) { val t = System.nanoTime(); due = if (due == 0L || t - due > 200_000_000L || due - t > 200_000_000L) t + ns else due + ns; val w = due - t; if (w > 0) runCatching { Thread.sleep(w / 1_000_000, (w % 1_000_000).toInt()) } }
    private var made: PeerConnectionFactory? = null
    private val factory: PeerConnectionFactory get() = made ?: run {
        PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions.builder(app).createInitializationOptions())
        val adm = JavaAudioDeviceModule.builder(app).setUseHardwareAcousticEchoCanceler(false).setUseHardwareNoiseSuppressor(false).setAudioBufferCallback(song).setUseStereoInput(true).setUseStereoOutput(true).setSampleRate(48000)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()).createAudioDeviceModule().also { it.setAudioRecordEnabled(false) }
        PeerConnectionFactory.builder().setAudioDeviceModule(adm).createPeerConnectionFactory().also { made = it }
    }
    private var ice: List<PeerConnection.IceServer>? = null; private var iceAt = 0L
    suspend fun connect(room: String, state: (PeerConnection.PeerConnectionState) -> Unit): PeerConnection? {
        if (ice == null || SystemClock.elapsedRealtime() - iceAt > 3 * 3600_000L) runCatching { API.obj("/api/together/$room/rtc", jo("op" to "ice"))["iceServers"].list.mapNotNull { e -> val o = e.obj; val u = o["urls"].let { if (it is JsonArray) it.map { x -> x.str } else listOf(it.str) }.filter { it.isNotEmpty() }
            if (u.isEmpty()) null else PeerConnection.IceServer.builder(u).setUsername(o["username"].str).setPassword(o["credential"].str).createIceServer() } }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { ice = it; iceAt = SystemClock.elapsedRealtime() }
        val c = PeerConnection.RTCConfiguration(ice ?: listOf(PeerConnection.IceServer.builder("stun:stun.cloudflare.com:3478").createIceServer())).apply { sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN; bundlePolicy = PeerConnection.BundlePolicy.MAXBUNDLE; continualGatheringPolicy = PeerConnection.ContinualGatheringPolicy.GATHER_ONCE }
        return factory.createPeerConnection(c, object : PeerConnection.Observer {
            override fun onConnectionChange(s: PeerConnection.PeerConnectionState) { ui.post { state(s) } }
            override fun onSignalingChange(s: PeerConnection.SignalingState?) {}
            override fun onIceConnectionChange(s: PeerConnection.IceConnectionState?) {}
            override fun onIceConnectionReceivingChange(b: Boolean) {}
            override fun onIceGatheringChange(s: PeerConnection.IceGatheringState?) {}
            override fun onIceCandidate(c: IceCandidate?) {}
            override fun onIceCandidatesRemoved(c: Array<out IceCandidate>?) {}
            override fun onAddStream(s: MediaStream?) {}
            override fun onRemoveStream(s: MediaStream?) {}
            override fun onDataChannel(d: DataChannel?) {}
            override fun onRenegotiationNeeded() {}
            override fun onAddTrack(r: RtpReceiver?, s: Array<out MediaStream>?) {}
        })
    }
    /** stereo and 256 kbit/s, as on the website */
    fun hifi(s: String) = s.split("\r\n").joinToString("\r\n") { l -> if (l.startsWith("a=fmtp:") && l.contains("useinbandfec=1") && !l.contains("stereo=")) "$l;stereo=1;sprop-stereo=1;maxaveragebitrate=256000;usedtx=0;cbr=0" else l }
    private class Sdp(val ok: (SessionDescription?) -> Unit, val no: (Throwable) -> Unit) : SdpObserver {
        override fun onCreateSuccess(d: SessionDescription?) = ok(d); override fun onSetSuccess() = ok(null)
        override fun onCreateFailure(e: String?) = no(RuntimeException(e)); override fun onSetFailure(e: String?) = no(RuntimeException(e))
    }
    private suspend fun wait(f: (Sdp) -> Unit): SessionDescription? = suspendCancellableCoroutine { k -> f(Sdp({ if (k.isActive) k.resume(it) }, { if (k.isActive) k.resumeWithException(it) })) }
    suspend fun remote(c: PeerConnection, type: SessionDescription.Type, s: String) { wait { c.setRemoteDescription(it, SessionDescription(type, s)) } }
    suspend fun local(c: PeerConnection, offer: Boolean): String { val d = wait { if (offer) c.createOffer(it, MediaConstraints()) else c.createAnswer(it, MediaConstraints()) }!!; val h = SessionDescription(d.type, hifi(d.description)); try { wait { c.setLocalDescription(it, h) } } catch (e: RuntimeException) { wait { c.setLocalDescription(it, d) } }; return c.localDescription?.description ?: h.description }
    fun track(c: PeerConnection): RtpTransceiver { val m = MediaConstraints().apply { listOf("googEchoCancellation", "googAutoGainControl", "googNoiseSuppression", "googHighpassFilter", "googTypingNoiseDetection", "googAudioMirroring").forEach { mandatory.add(MediaConstraints.KeyValuePair(it, "false")) } }
        return c.addTransceiver(factory.createAudioTrack("brew", factory.createAudioSource(m)), RtpTransceiver.RtpTransceiverInit(RtpTransceiver.RtpTransceiverDirection.SEND_ONLY, listOf("brew"))) }
}
object LiveSound {
    var state by mutableStateOf(""); private set
    private var pc: PeerConnection? = null; private var room = ""; private var key = ""; private var busy = false; private var fails = 0; private var wait = 0L
    fun sync(r: String, live: String?, want: Boolean) {
        if (!want || live.isNullOrEmpty()) { if (pc != null || state.isNotEmpty()) stop(); return }
        if (busy || SystemClock.elapsedRealtime() < wait || (key == live && room == r && pc != null && (state == "on" || state == "wait"))) return; go { listen(r, live) }
    }
    fun stop() { close(); key = ""; room = ""; state = ""; fails = 0; wait = 0 }
    private fun close() { pc?.let { c -> pc = null; runCatching { c.dispose() } } }
    private fun failed() { close(); key = ""; fails++; wait = SystemClock.elapsedRealtime() + minOf(60_000L, 4000L * fails); state = "retry" }
    private suspend fun listen(r: String, live: String) {
        busy = true; try { close(); room = r; key = live; state = "wait"
            val c = Rtc.connect(r) { s -> if (key == live) { if (s == PeerConnection.PeerConnectionState.CONNECTED) { state = "on"; fails = 0 } else if (s == PeerConnection.PeerConnectionState.FAILED) failed() } } ?: return failed(); if (key != live) { c.dispose(); return }; pc = c
            val o = API.obj("/api/together/$r/rtc", jo("op" to "listen")); val sid = o["sid"].strOrNull ?: return failed(); if (pc !== c) return
            Rtc.remote(c, SessionDescription.Type.OFFER, o["sdp"].str); val a = Rtc.local(c, false); if (pc !== c) return; API.call("/api/together/$r/rtc", jo("op" to "answer", "sid" to sid, "sig" to o["sig"].str, "sdp" to a))
        } catch (x: CancellationException) { throw x } catch (e: Throwable) { if (room != r) return; val code = (e as? BrewError)?.code; if (code == 409) { close(); key = ""; state = "full"; wait = SystemClock.elapsedRealtime() + 30_000 } else if (code == 503) stop() else failed() } finally { busy = false }
    }
}
object LiveHost {
    var on by Pref("brewLiveHost", true); var state by mutableStateOf(""); private set
    private var pc: PeerConnection? = null; private var room = ""; private var busy = false; private var fails = 0; private var wait = 0L
    fun sync(r: String, can: Boolean, need: Boolean) {
        if (!on || !can) { if (pc != null) stop(true); return }; if (!need) { if (pc != null && !busy) stop(true); return }
        if (busy || SystemClock.elapsedRealtime() < wait || (room == r && pc != null && (state == "on" || state == "wait"))) return; go { publish(r) }
    }
    fun stop(tell: Boolean) { val r = room; Tap.live = false; Tap.clear(); pc?.let { c -> pc = null; runCatching { c.dispose() } }; room = ""; state = ""; fails = 0; wait = 0; if (tell && r.isNotEmpty()) go { runCatching { API.call("/api/together/$r/rtc", jo("op" to "stop")) } } }
    private fun failed() { Tap.live = false; pc?.let { c -> pc = null; runCatching { c.dispose() } }; fails++; wait = SystemClock.elapsedRealtime() + minOf(60_000L, 4000L * fails); state = "retry" }
    private suspend fun publish(r: String) {
        busy = true; try { pc?.dispose(); pc = null; room = r; state = "wait"; Tap.clear(); Tap.live = true
            val c = Rtc.connect(r) { s -> if (room == r) { if (s == PeerConnection.PeerConnectionState.CONNECTED) { state = "on"; fails = 0 } else if (s == PeerConnection.PeerConnectionState.FAILED) failed() } } ?: return failed(); if (room != r) { c.dispose(); return }; pc = c
            val tr = Rtc.track(c); val s = Rtc.local(c, true); if (pc !== c) return
            val o = API.obj("/api/together/$r/rtc", jo("op" to "publish", "sdp" to s, "mid" to (tr.mid ?: "0"))); if (pc !== c) return
            try { Rtc.remote(c, SessionDescription.Type.ANSWER, Rtc.hifi(o["sdp"].str)) } catch (e: RuntimeException) { Rtc.remote(c, SessionDescription.Type.ANSWER, o["sdp"].str) }
        } catch (x: CancellationException) { throw x } catch (e: Throwable) { if (room != r) return; val code = (e as? BrewError)?.code; if (code == 503 || code == 409) stop(false) else failed() } finally { busy = false }
    }
}
