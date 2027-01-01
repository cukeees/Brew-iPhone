package com.cukees.brew

import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import androidx.compose.runtime.*
import androidx.media3.common.*
import androidx.media3.common.util.Util
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.mp3.Mp3Extractor
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import java.io.File
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

class Ask(val title: String, val text: String? = null, val button: String = "OK", val danger: Boolean = true, val go: () -> Unit)
class GameOpen(val song: Song, val duel: JsonObject? = null)

/** The one player. Everything on screen, the lock screen, widgets, the car and the friends' sessions go through here. */
object P {
    // ---------------- library
    var songs by mutableStateOf<List<Song>>(emptyList()); private set
    var catalog by mutableStateOf(Catalog()); private set
    private var art: Map<String, String> = emptyMap()
    var name by mutableStateOf("Brew")
    var username by mutableStateOf<String?>(null)
    var accountId by mutableStateOf<Int?>(null); private set
    var owner by mutableStateOf(false); private set
    var own by mutableStateOf(false); private set
    var guest by mutableStateOf(false); private set
    var sample by mutableStateOf(false); private set
    var visitor by mutableStateOf(false); private set
    var signedIn by mutableStateOf(false); private set
    var ready by mutableStateOf(false); private set
    var busy by mutableStateOf(false); private set
    var mixes by mutableStateOf<List<Mix>>(emptyList())
    var likes by mutableStateOf<Set<String>>(emptySet())
    var recent by mutableStateOf<Map<String, Double>>(emptyMap())
    var plays by mutableStateOf<Map<String, Int>>(emptyMap())
    var likedAt by mutableStateOf<Map<String, Double>>(emptyMap())
    private var sharedSongs: List<Song> = emptyList()
    private var session = 0
    val sync get() = session
    // ---------------- what plays
    var current by mutableStateOf<Song?>(null); private set
    var queue by mutableStateOf<List<Song>>(emptyList()); private set
    var index by mutableIntStateOf(0); private set
    var playing by mutableStateOf(false); private set
    var loading by mutableStateOf(false); private set
    var seconds by mutableDoubleStateOf(0.0); private set
    var duration by mutableDoubleStateOf(0.0); private set
    var source by mutableStateOf("Songs")
    var speed by mutableFloatStateOf(1f); private set
    var repeat by mutableIntStateOf(0); private set
    var shuffled by mutableStateOf(false); private set
    var queuedAhead = 0; private set
    private var original: List<Song> = emptyList()
    var quality by mutableStateOf<FileQuality?>(null); private set
    var aura by mutableStateOf<Aura?>(null); private set
    var forward = true; private set
    var celebration by mutableIntStateOf(0)
    // ---------------- messages and sheets, shown from the top of the app
    var notice by mutableStateOf<String?>(null); private set
    var message by mutableStateOf<String?>(null)
    var ask by mutableStateOf<Ask?>(null)
    var sheet by mutableStateOf<Sheet?>(null)
    var playerOpen by mutableStateOf(false)
    var game by mutableStateOf<GameOpen?>(null)
    private var noticeJob: Job? = null
    fun say(t: String) { noticeJob?.cancel(); notice = t; noticeJob = main.launch { delay(2100); notice = null } }

    // ---------------- sound
    private class Slot(val at: Int, val song: Song, val token: String, val cut: Double, val tail: Double?)
    private val slots = HashMap<String, Slot>()
    private var serial = 0L
    private val http by lazy { OkHttpDataSource.Factory(API.songs) }
    private fun resolve(u: Uri): Uri {
        if (u.scheme != "brew") return u
        val id = u.getQueryParameter("id") ?: ""; val key = u.getQueryParameter("k") ?: ""
        TempSongs.audio[id]?.let { return Uri.parse(it) }
        MyMusic.file(id)?.let { return Uri.fromFile(it) }
        Downloads.file(id)?.let { return Uri.fromFile(it) }
        return Uri.parse(API.root + "/m/" + key)
    }
    private val sources by lazy {
        val f = ResolvingDataSource.Factory(DefaultDataSource.Factory(app, http)) { s -> s.buildUpon().setUri(resolve(s.uri)).build() }
        DefaultMediaSourceFactory(f, DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true).setMp3ExtractorFlags(Mp3Extractor.FLAG_ENABLE_INDEX_SEEKING).let { it })
    }
    private fun build(tap: BrewProcessor?): ExoPlayer {
        val r = object : DefaultRenderersFactory(app) {
            override fun buildAudioSink(c: android.content.Context, f: Boolean, p: Boolean): AudioSink = DefaultAudioSink.Builder(app).setAudioProcessors(if (tap != null) arrayOf(tap) else emptyArray()).build()
        }
        return ExoPlayer.Builder(app, r).setMediaSourceFactory(sources).setWakeMode(C.WAKE_MODE_NETWORK).setHandleAudioBecomingNoisy(tap != null)
            .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(30_000, 60_000, 700, 2000).build())
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), tap != null).build()
    }
    private var made = false
    val exo: ExoPlayer by lazy { made = true; build(Tap.main).also { it.addListener(listener) } }
    private var ghost: ExoPlayer? = null
    private val listener = object : Player.Listener {
        override fun onMediaItemTransition(i: MediaItem?, reason: Int) { arrived(i, reason) }
        override fun onIsPlayingChanged(p: Boolean) { playing = exo.playWhenReady && exo.playbackState != Player.STATE_ENDED && exo.playbackState != Player.STATE_IDLE; note() ; if (!p) saveSession(); ticker() }
        override fun onPlaybackStateChanged(s: Int) {
            loading = s == Player.STATE_BUFFERING; onIsPlayingChanged(exo.isPlaying)
            if (s == Player.STATE_ENDED) { playing = false; if (sleepSong) sleep(null) ; Social.tick(null) }
            if (s == Player.STATE_READY) measure()
        }
        override fun onPlayWhenReadyChanged(p: Boolean, reason: Int) { onIsPlayingChanged(exo.isPlaying) }
        override fun onPlayerError(e: PlaybackException) { failed(e) }
        override fun onTracksChanged(t: Tracks) { readQuality() }
    }
    private var failures = 0
    private fun failed(e: PlaybackException) {
        stopBlend(); val t = current ?: return
        val offline = e.errorCode in listOf(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED, PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT)
        playing = false
        if (offline) { resumeAt = seconds; parked = true; message = "“${t.title}” streams, and there is no connection right now."; return }
        failures++
        say("“${t.title}” couldn't be played"); if (failures < 4 && index + 1 < queue.size && Together.id == null) start(queue, index + 1) else { resumeAt = 0.0; parked = true }
    }
    private var parked = false
    private fun item(s: Song, at: Int, next: Boolean): MediaItem {
        val token = "b" + (++serial); val e = if (Together.id == null && game == null && S.tidyEdges && (next || true)) Edges.known(s.id) else null
        val cut = if (next && e != null) Edges.start(e) else 0.0; val tail = e?.let { Edges.end(it) }
        slots[token] = Slot(at, s, token, cut, tail)
        val b = MediaItem.Builder().setMediaId(token).setUri(Uri.Builder().scheme("brew").authority("song").appendQueryParameter("id", s.id).appendQueryParameter("k", s.akey).build()).setMediaMetadata(meta(s, null))
        if (cut > 0 || tail != null) b.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder().setStartPositionMs((cut * 1000).toLong()).setEndPositionMs(tail?.let { (it * 1000).toLong() } ?: C.TIME_END_OF_SOURCE).build())
        return b.build()
    }
    fun meta(s: Song, line: String?): MediaMetadata = MediaMetadata.Builder().setTitle(line ?: s.title).setArtist(if (line != null) s.title + " · " + s.artist else s.artist).setAlbumTitle(s.m.album)
        .setDurationMs(s.m.duration?.let { (it * 1000).toLong() }).setIsPlayable(true).setIsBrowsable(false).setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
        .setArtworkUri(Art.uri(s)).build()
    private val slot get() = if (made && exo.currentMediaItem != null) slots[exo.currentMediaItem!!.mediaId] else null
    private fun upcoming(step: Int): Int? {
        if (repeat == 1) return if (queue.indices.contains(index)) index else null
        val i = index + step
        return if (i < queue.size) i else if (repeat == 2 && queue.isNotEmpty()) i % queue.size else null
    }
    private fun fill() {
        if (sleepSong) return
        while (exo.mediaItemCount - exo.currentMediaItemIndex in 1..2) {
            val i = upcoming(exo.mediaItemCount - exo.currentMediaItemIndex) ?: break
            val s = queue[i]; exo.addMediaItem(item(s, i, true))
            if (S.tidyEdges && Edges.known(s.id) == null) (MyMusic.file(s.id) ?: Downloads.file(s.id))?.let { f -> Edges.measure(s.id, f) { if (made && Together.id == null) refreshNext(s.id) } }
        }
    }
    private fun refreshNext(id: String) {
        val c = exo.currentMediaItemIndex; if (exo.mediaItemCount <= c + 1 || ghost != null) return
        val n = slots[exo.getMediaItemAt(c + 1).mediaId] ?: return
        // not in the last seconds: the next song is waiting ready then
        if (n.song.id == id && (duration - seconds > 12)) reloadUpcoming()
    }
    fun reloadUpcoming() { if (!made || exo.mediaItemCount == 0) return; stopBlend(); val c = exo.currentMediaItemIndex; if (exo.mediaItemCount > c + 1) exo.removeMediaItems(c + 1, exo.mediaItemCount); fill() }
    private fun arrived(i: MediaItem?, reason: Int) {
        val s = i?.let { slots[it.mediaId] } ?: return
        if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED) return
        if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO && fade != null) stopBlend()   // the song ended before the fade got ready: don't skip one
        forward = s.at >= index
        land(s)
        val c = exo.currentMediaItemIndex
        if (c > 0) ui.post { if (made && exo.currentMediaItemIndex > 0) { exo.removeMediaItems(0, exo.currentMediaItemIndex); slots.keys.retainAll((0 until exo.mediaItemCount).map { exo.getMediaItemAt(it).mediaId }.toSet()) }; fill() } else fill()
    }
    private fun land(s: Slot) {
        heard = 0.0; lastTime = 0.0; counted = false; lastTick = 0
        if (s.at == index + 1) { if (queuedAhead > 0) queuedAhead-- } else if (s.at != index) queuedAhead = 0
        index = s.at; seconds = s.cut; duration = s.song.m.duration ?: 0.0; show(s.song)
        failures = 0; Together.changed(); note(); saveSession()
    }
    private var extrasJob: Job? = null
    private fun show(s: Song) {
        val same = current?.id == s.id; current = s
        if (same) return
        quality = null; lockLines = emptyList(); lockLine = null; beat = null; extrasJob?.cancel()
        extrasJob = main.launch {
            launch { aura = Aura.of(s) ; Widgets.update() }
            launch { Loudness.prepare(s) }
            if (s.hasLyrics && !visitor) launch { runCatching { Lyrics.raw(s) }.getOrNull()?.let { r -> val l = Lyrics.of(r); if (current?.id == s.id && l?.synced == true) lockLines = withContext(Dispatchers.Default) { LockLines.make(l.lines) } } }
            if (!BrewFiles.isLocal(s.id) && !BrewFiles.isCloud(s.id) && !s.host) launch {
                val t = Downloads.bass(s.id) ?: runCatching { API.call("/api/bass/" + s.id).decodeToString() }.getOrNull()
                val d = t?.parseObj()?.get("d").strOrNull ?: return@launch
                val m = runCatching { android.util.Base64.decode(d, 0) }.getOrNull(); if (current?.id == s.id && m != null && m.isNotEmpty()) beat = m
            }
        }
        Widgets.update()
    }
    var beat by mutableStateOf<ByteArray?>(null); private set
    fun bass(t: Double): Float { val b = beat ?: return 0f; val i = (t * 20).toInt(); return if (i in b.indices) (b[i].toInt() and 255) / 255f else 0f }

    // ---------------- playing
    var driven = false
    fun hostControls(): Boolean { if (driven || Together.id == null || Together.host) return false; say("The host controls the music while you listen together."); return true }
    fun drive(f: () -> Unit) { driven = true; try { f() } finally { driven = false } }
    val loaded get() = made && exo.mediaItemCount > 0 && !parked
    /** exactly where the song is, for lyrics and games */
    val precise: Double get() = if (!loaded) seconds else exo.currentPosition / 1000.0 + (slot?.cut ?: 0.0)
    fun begin(l: List<Song>, at: Int, from: String, shuffle: Boolean = false, position: Double = 0.0) {
        if (at !in l.indices || hostControls()) return
        source = from; shuffled = shuffle; original = l
        if (shuffle) { val x = l.shuffled(); start(x, 0, position) } else start(l, at, position)
    }
    fun start(l: List<Song>, at: Int, position: Double = 0.0, play: Boolean = true) {
        if (at !in l.indices) return
        stopBlend(); PlayService.wake(); parked = false; resumeAt = 0.0; forward = at >= index; queue = l; val s = l[at]; slots.clear()
        val m = item(s, at, false); val sl = slots[m.mediaId]!!
        if (at != index + 1) queuedAhead = 0 else if (queuedAhead > 0) queuedAhead--
        index = at; heard = 0.0; lastTime = 0.0; counted = false
        exo.setMediaItem(m, (position * 1000).toLong()); exo.setPlaybackSpeed(speed); exo.prepare(); exo.playWhenReady = play; if (play) BrewSounds.stop()
        seconds = position; duration = s.m.duration ?: 0.0; show(sl.song); fill(); Together.changed(); note(); saveSession()
    }
    private var resumeAt = 0.0
    fun resume() { if (!loaded) { if (queue.isNotEmpty()) start(queue, index, resumeAt) } else { BrewSounds.stop(); if (exo.playbackState == Player.STATE_IDLE) exo.prepare(); if (exo.playbackState == Player.STATE_ENDED) exo.seekTo(0, 0); exo.play() } }
    fun pause() { stopBlend(); if (made) exo.pause() }
    fun toggle() { if (hostControls()) return; if (playing) pause() else resume(); Haptics.tap(); Together.changed() }
    fun next() {
        if (hostControls()) return; stopBlend()
        if (index + 1 < queue.size) { val c = if (made) exo.currentMediaItemIndex else 0
            if (loaded && exo.mediaItemCount > c + 1 && slots[exo.getMediaItemAt(c + 1).mediaId]?.at == index + 1) { exo.seekToNextMediaItem(); resume() } else start(queue, index + 1) }
        else if (repeat == 2 && queue.isNotEmpty()) start(queue, 0)
    }
    fun previous() { if (hostControls()) return; stopBlend(); if (seconds > 3 || index == 0) seek(0.0) else start(queue, index - 1) }
    fun seek(t: Double) {
        if (hostControls() || !t.isFinite()) return
        stopBlend(); val to = t.coerceIn(0.0, if (duration > 0) maxOf(0.0, duration - 0.05) else t); seconds = to; lastTime = to
        if (loaded) exo.seekTo((maxOf(0.0, to - (slot?.cut ?: 0.0)) * 1000).toLong()) else resumeAt = to
        Together.changed()
    }
    fun jumpTo(i: Int) { if (i in queue.indices && !hostControls()) start(queue, i) }
    fun speed(v: Float) { stopBlend(); speed = v; if (made) exo.setPlaybackSpeed(v); note() }
    fun cycleRepeat() { repeat = (repeat + 1) % 3; Haptics.tick(); reloadUpcoming() }
    fun shuffle() {
        val t = current ?: return; Haptics.tick(); shuffled = !shuffled
        if (shuffled) { original = queue; val keep = minOf(queue.size, index + 1 + queuedAhead); queue = queue.take(keep) + queue.drop(keep).shuffled() }
        else { queue = original.map { catalog.lookup[it.id] ?: it }; index = queue.indexOfFirst { it.id == t.id }.coerceAtLeast(0); queuedAhead = 0; reindex() }
        reloadUpcoming()
    }
    /** the song that plays keeps its sound when its place in the queue changes */
    private fun reindex() { val s = slot ?: return; slots[s.token] = Slot(index, s.song, s.token, s.cut, s.tail) }
    fun playNext(s: Song) { if (!loaded) { begin(listOf(s), 0, "Queue"); return }; insert(s, 1); queuedAhead++; reloadUpcoming() }
    fun append(s: Song) { if (!loaded) { begin(listOf(s), 0, "Queue"); return }; insert(s, 1 + queuedAhead); queuedAhead++; reloadUpcoming(); say("Added to queue") }
    fun appendAll(l: List<Song>) { if (l.isEmpty()) return; if (!loaded) { begin(l, 0, "Queue"); return }; l.forEachIndexed { k, s -> insert(s, 1 + queuedAhead + k) }; queuedAhead += l.size; reloadUpcoming(); say(count(l.size, "song") + " added to queue") }
    private fun insert(s: Song, ahead: Int) {
        queue = queue.toMutableList().also { it.add(minOf(it.size, index + ahead), s) }
        original = if (!shuffled) queue else original.toMutableList().also { val i = it.indexOfFirst { x -> x.id == current?.id }; it.add(if (i < 0) it.size else minOf(it.size, i + ahead), s) }
    }
    /** the song most people in the session want: right after this one, in place of the last winner */
    fun putNext(s: Song, instead: String?): Boolean {
        if (!loaded) return false; val a = queue.drop(index + 1).toMutableList(); if (instead != null && a.firstOrNull()?.id == instead) a.removeAt(0)
        val i = a.indexOfFirst { it.id == s.id }; if (i >= 0) a.removeAt(i); queue = queue.take(index + 1) + s + a; if (!shuffled) original = queue; reloadUpcoming(); return i >= 0
    }
    fun moveUpcoming(from: Int, to: Int) { if (from <= index || to <= index || from !in queue.indices || to !in queue.indices) return; queue = queue.toMutableList().also { it.add(to, it.removeAt(from)) }; original = queue; shuffled = false; queuedAhead = 0 }
    fun removeUpcoming(i: Int) { if (i <= index || i !in queue.indices) return; queue = queue.toMutableList().also { it.removeAt(i) }; original = queue; shuffled = false; queuedAhead = 0; reloadUpcoming() }
    fun clearUpcoming() { if (queue.size <= index + 1) return; queue = queue.take(index + 1); original = queue; shuffled = false; queuedAhead = 0; reloadUpcoming() }
    fun stopAll() {
        stopBlend(); if (made) { exo.stop(); exo.clearMediaItems() }; slots.clear(); playing = false; seconds = 0.0; duration = 0.0; index = 0; current = null; queue = emptyList(); original = emptyList(); parked = false; resumeAt = 0.0; aura = null; lockLine = null; Widgets.update()
    }
    /** the host's copy leaves the phone when the session ends */
    fun dropSessionCopy() {
        recent = recent.filterKeys { !it.startsWith("tog:") }; plays = plays.filterKeys { !it.startsWith("tog:") }
        if (current?.host == true || queue.any { it.host }) { stopAll(); Prefs.put("brewSession", null) }
    }

    /** the host's cover and lyrics arrived for the song that plays */
    fun refreshHostCopy(id: String, cover: String?, lyrics: Boolean) { val c = current ?: return; if (c.id != id) return; val n = c.copy(cover = cover, hasLyrics = lyrics); queue = queue.map { if (it.id == id) n else it }; current = null; show(n); note() }

    // ---------------- sleep timer
    var sleepAt by mutableStateOf<Long?>(null); private set
    var sleepSong by mutableStateOf(false); private set
    private var sleepJob: Job? = null
    fun sleep(minutes: Int?) {
        sleepJob?.cancel(); sleepAt = null; if (sleepSong) { sleepSong = false; if (made && exo.playbackState != Player.STATE_ENDED) reloadUpcoming() else if (made && index + 1 < queue.size) { resumeAt = 0.0 } }
        val m = minutes ?: return; Haptics.success(); sleepAt = System.currentTimeMillis() + m * 60_000L
        sleepJob = main.launch { delay(m * 60_000L - 8000L.coerceAtMost(m * 60_000L)); for (k in 40 downTo 0) { if (made) exo.volume = k / 40f; delay(200) }; pause(); if (made) exo.volume = 1f; sleepAt = null }
    }
    fun sleepAtEnd() { sleep(null); stopBlend(); sleepSong = true; if (made) { val c = exo.currentMediaItemIndex; if (exo.mediaItemCount > c + 1) exo.removeMediaItems(c + 1, exo.mediaItemCount) }; Haptics.success() }

    // ---------------- the clock
    private var heard = 0.0; private var lastTime = 0.0; private var counted = false; private var lastTick = 0
    private var tickJob: Job? = null
    private fun ticker() {
        if (tickJob?.isActive == true) return
        tickJob = main.launch { while (isActive) { tick(); if (!playing && ghost == null) break; delay(100) } }
    }
    private fun measure() { val d = exo.duration; val s = slot; if (d > 0 && s != null) { val real = d / 1000.0 + s.cut; val known = s.song.m.duration
        duration = if (known != null && known > 20 && (s.tail != null || abs(real - known) > known * 0.25)) known else real } }
    private fun tick() {
        if (!made || parked) return; val t = precise
        if (exo.playbackState == Player.STATE_READY && duration <= 0) measure()
        val d = t - lastTime; if (playing && d > 0 && d < 1.5) heard += d
        unstick(t); lastTime = t; seconds = maxOf(0.0, t)
        val s = current ?: return
        if (!counted && duration > 0 && heard >= minOf(30.0, duration / 2)) { counted = true; countPlay(s) }
        line(); Social.tick(heard); if (playing) blend()
        if (++lastTick % 50 == 0) saveSession()
    }
    /** the sound output can get stuck (another app took it, a Bluetooth switch): a song that says it plays but stands still is started again */
    private var stillAt = -1.0; private var stillFrom = 0L; private var nudges = 0
    val unstuck get() = nudges
    private fun unstick(t: Double) {
        val now = SystemClock.elapsedRealtime(); if (!exo.playWhenReady || exo.playbackState != Player.STATE_READY || exo.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE || abs(t - stillAt) > 0.02) { stillAt = t; stillFrom = now; return }
        if (now - stillFrom < 2500) return; stillFrom = now; nudges++; val at = exo.currentPosition; stopBlend(); exo.stop(); exo.seekTo(at); exo.prepare(); exo.play()
    }
    private fun countPlay(s: Song) {
        val at = now(); recent = recent + (s.id to at); plays = plays + (s.id to (plays[s.id] ?: 0) + 1); Widgets.update()
        if (own && MyMusic.fp(s.id) != null) MyMusic.played(s.id, at)
        else if (!visitor && !s.host) { val mine = session; go { runCatching { API.call("/api/play", jo("id" to s.id, "at" to at)) }.onFailure { if (mine == session) keepPlay(s.id, at) } } }
    }
    private val playsKey get() = "brewPendingPlays.${accountId ?: -1}"
    private fun keepPlay(id: String, at: Double) { val l = runCatching { Json.parseToJsonElement(Prefs.str(playsKey, "[]")).jsonArray }.getOrDefault(JsonArray(emptyList())); Prefs.put(playsKey, JsonArray((l + j(listOf(id, at))).takeLast(500)).toString()) }
    private suspend fun sendPlays() {
        if (!signedIn || visitor || own) return; val k = playsKey; val l = runCatching { Json.parseToJsonElement(Prefs.str(k, "[]")).jsonArray }.getOrNull() ?: return; if (l.isEmpty()) return
        Prefs.put(k, null); for (r in l) { val a = r.list; if (runCatching { API.call("/api/play", jo("id" to a[0].str, "at" to a[1].num)) }.isFailure) keepPlay(a[0].str, a[1].num) }
    }

    // ---------------- blending into the next song (off unless you set it)
    private var fade: Job? = null
    private var readyFor: String? = null
    /** this song ends without a fade: the second player didn't get ready */
    private fun noBlend() { val t = readyFor; stopBlend(); readyFor = t }
    private fun stopBlend() { fade?.cancel(); fade = null; readyFor = null; ghost?.let { it.stop(); it.release() }; ghost = null; if (made && sleepAt == null) exo.volume = 1f }
    private fun blend() {
        val len = S.crossfade.toDouble(); if (len <= 0 || fade != null) return
        val s = slot ?: return; val end = s.tail ?: duration; val left = end - precise
        if (speed != 1f || repeat == 1 || game != null || sleepSong || Together.id != null || duration < maxOf(10.0, len * 2) || exo.mediaItemCount <= exo.currentMediaItemIndex + 1) { if (ghost != null) stopBlend(); return }
        if (left <= len + 8 && left > len && readyFor != s.token) {   // the end of this song waits on a second player
            stopBlend(); readyFor = s.token; val m = MediaItem.Builder().setUri(exo.currentMediaItem!!.localConfiguration!!.uri)
            if (s.tail != null) m.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder().setEndPositionMs((s.tail * 1000).toLong()).build())
            ghost = build(null).apply { volume = 0f; setMediaItem(m.build(), ((end - len) * 1000).toLong()); prepare() }; return
        }
        val g = ghost ?: return; if (left > len || g.playbackState != Player.STATE_READY) return
        fade = main.launch {
            g.seekTo((precise * 1000).toLong() + 60); while (g.playbackState != Player.STATE_READY) { delay(4); if (duration - precise < 0.4) { stopBlend(); return@launch } }
            g.play(); val patience = SystemClock.elapsedRealtime() + 700; while (!g.isPlaying) { if (SystemClock.elapsedRealtime() > patience || g.playerError != null) { noBlend(); return@launch }; delay(2) }
            val off = (precise * 1000).toLong() - g.currentPosition; if (abs(off) > 25) { delay(0); g.seekTo((precise * 1000).toLong() + 30); while (g.playbackState != Player.STATE_READY) { if (SystemClock.elapsedRealtime() > patience || g.playerError != null) { noBlend(); return@launch }; delay(3) } }
            for (k in 1..5) { g.volume = k / 5f; exo.volume = 1 - k / 5f; delay(12) }
            if (slot !== s || duration - precise < 0.1) { noBlend(); return@launch }
            exo.volume = 0f; exo.seekToNextMediaItem(); val from = SystemClock.elapsedRealtime(); val total = len * 1000
            while (isActive) { val m = ((SystemClock.elapsedRealtime() - from) / total).coerceIn(0.0, 1.0); exo.volume = sin(m * PI / 2).toFloat(); g.volume = cos(m * PI / 2).toFloat(); if (m >= 1 || !exo.playWhenReady) break; delay(20) }
            exo.volume = 1f; g.stop(); g.release(); ghost = null; fade = null; readyFor = null
        }
    }

    // ---------------- lyrics on the lock screen
    private var lockLines: List<Pair<Double, String>> = emptyList()
    var lockLine: String? = null; private set
    private fun line() {
        val t = current ?: return; var l: String? = null
        if (S.lockLyrics && lockLines.isNotEmpty()) { val at = seconds - offset(t) + 0.15; val i = lockLines.indexOfLast { it.first <= at }; if (i >= 0 && lockLines[i].second != "♪") l = lockLines[i].second }
        if (l != lockLine) { lockLine = l; note(); Widgets.line() }
    }
    fun offset(s: Song) = (s.m.lyricsOffset ?: 0.0) + Prefs.dbl("lyric-offset-" + s.id)
    fun lyricsChanged() { val s = current ?: return; current = null; show(catalog.lookup[s.id] ?: s) }
    private fun note() { PlayService.changed() }

    private fun readQuality() { val f = exo.audioFormat ?: return; val s = current ?: return; go { quality = FileQuality.of(s, f) } }

    // ---------------- pick up where you left off
    fun saveSession() {
        if (visitor || current == null || current!!.host || queue.isEmpty()) return; val lo = maxOf(0, index - 200); val hi = minOf(queue.size, index + 300)
        Prefs.put("brewSession", jo("ids" to queue.subList(lo, hi).map { it.id }, "at" to index - lo, "time" to seconds, "source" to source, "account" to (accountId ?: -1)).toString())
    }
    private fun restoreSession() {
        if (visitor || current != null || queue.isNotEmpty()) return; val o = Prefs.obj("brewSession"); if (o["account"].int != (accountId ?: -1) || o["ids"].list.isEmpty()) return
        val ids = o["ids"].list.map { it.str }; val want = ids.getOrNull(o["at"].int) ?: return; val l = ids.mapNotNull { catalog.lookup[it] }; val at = l.indexOfFirst { it.id == want }; if (at < 0) return
        queue = l; original = l; index = at; source = o["source"].str; resumeAt = maxOf(0.0, o["time"].num); parked = true; seconds = resumeAt; duration = l[at].m.duration ?: 0.0; show(l[at]); note()
    }

    // ---------------- account and library
    private val started by lazy { Downloads.start(); Pictures.start(); true }
    suspend fun refresh(password: String? = null, username: String? = null, entered: Boolean = false, taste: Boolean = false) {
        started; if (busy) return
        if (S.left && password == null && !entered && !taste) { API.Jar.clear(); ready = true; return }
        busy = true; val mine = session
        try {
            if (taste) API.call("/api/taste", jo())
            else if (password != null && username.isNullOrEmpty()) API.call("/api/enter", jo("password" to password, "device" to "Brew for Android"))   // accounts from before usernames
            else if (password != null) API.call("/api/login", jo("username" to username, "password" to password, "device" to "Brew for Android"))
            if (mine != session) return
            if (API.Jar.token() == null && password == null && !entered && !taste) { ready = true; return }
            if (!signedIn && password == null && !entered && !taste) openKept()   // your music at once, the newest from cukees.com a moment later
            val raw = API.call("/api/library?view=phone"); if (mine != session) return
            val lib = withContext(Dispatchers.Default) { Library.of(raw.decodeToString().parseObj() ?: throw java.io.IOException("Brew's answer couldn't be read.")) }
            S.left = false; Downloads.offline = false
            if (lib.me.kind == "owner") withContext(IO) { runCatching { Downloads.libraryFile.writeBytes(raw) } } else Downloads.libraryFile.delete()
            install(lib); restoreSession(); go { sendPlays() }
        } catch (e: CancellationException) { throw e } catch (e: Throwable) {
            if (mine != session) return
            if (e is BrewError && e.code == 401) { if (password != null || entered || taste) message = e.said() else { reset(); message = null }; return }
            if (signedIn) { Downloads.offline = true; return }
            message = e.said()
        } finally { if (mine == session) { busy = false; ready = true } }
    }
    private suspend fun openKept() {
        val o = Prefs.obj("brewOwnAccount"); val id = o["id"].numOrNull?.toInt()
        if (id != null) { openOwn(id, o["name"].str.ifEmpty { "Brew" }, o["username"].str); ready = true; restoreSession(); return }
        val f = Downloads.libraryFile; if (f.exists()) { val l = withContext(IO) { runCatching { f.readText().parseObj()?.let { Library.of(it) } }.getOrNull() } ?: return; if (l.me.kind == "owner") { install(l); ready = true; restoreSession() } }
    }
    private suspend fun install(l: Library) {
        val m = l.me
        if (m.own && m.id != null) {
            Prefs.put("brewOwnAccount", jo("id" to m.id, "name" to m.name, "username" to (m.username ?: "")).toString())
            sharedSongs = if (m.shared) l.tracks.filter { it.shared && it.akey.isNotEmpty() } else emptyList(); MyMusic.setShared(sharedSongs)
            art = if (sharedSongs.isNotEmpty()) l.art else emptyMap(); openOwn(m.id, m.name, m.username ?: "")
            if (sharedSongs.isNotEmpty()) { val theirs = sharedSongs.map { it.id }.toSet(); val st = l.state.filter { it.id in theirs }
                recent = recent + st.filter { it.last > 0 }.associate { it.id to it.last }; plays = plays + st.filter { it.plays > 0 }.associate { it.id to it.plays }; likes = likes - theirs + st.filter { it.liked }.map { it.id }; likedAt = likedAt + st.filter { it.liked }.associate { it.id to it.likedAt } }
            MyMusic.cloudOn = m.cloud
            go { if (S.phoneMusic) MyMusic.scanPhone(true)?.let { if (it.added > 0 || it.gone > 0) applyOwn() }; MyMusic.sync(true); applyOwn() }
            return
        }
        Prefs.put("brewOwnAccount", null); own = false; username = m.username; art = l.art; accountId = m.id; name = m.name; guest = m.kind == "biscuit"; sample = m.sample; visitor = m.visit; owner = m.kind == "owner"
        putSongs(l.tracks); recent = l.state.filter { it.last > 0 }.associate { it.id to it.last }; plays = l.state.associate { it.id to it.plays }; likedAt = l.state.associate { it.id to it.likedAt }
        mixes = inMyOrder(l.mixes); likes = l.state.filter { it.liked }.map { it.id }.toSet(); signedIn = true; Widgets.update()
    }
    private suspend fun openOwn(id: Int, n: String, u: String) {
        own = true; owner = false; guest = false; sample = false; visitor = false; accountId = id; name = n; username = u.ifEmpty { null }
        MyMusic.open(id); applyOwn(); signedIn = true; Widgets.update()
    }
    private var catalogJob: Job? = null
    private fun putSongs(l: List<Song>) {
        songs = l; val first = catalog.lookup.isEmpty()
        if (first || l.size < 1500) { catalog = Catalog(l, art) { Pictures.key(it) }; fresh() }
        else { catalogJob?.cancel(); catalogJob = main.launch { val a = art; val c = withContext(Dispatchers.Default) { Catalog(l, a) { Pictures.key(it) } }; catalog = c; fresh() } }
    }
    /** songs already in the queue follow a new title or cover */
    private fun fresh() { if (queue.isEmpty()) return; queue = queue.map { catalog.lookup[it.id] ?: it }; original = original.map { catalog.lookup[it.id] ?: it }; current?.let { c -> catalog.lookup[c.id]?.let { n -> if (n != c) { current = n; note() } } } }
    fun rebuild() { catalog = Catalog(songs, art) { Pictures.key(it) } }
    fun applyOwn() {
        if (!own) return; val l = MyMusic.songs() + sharedSongs; if (l != songs) putSongs(l)
        val d = HashMap<String, Double>(); val c = HashMap<String, Int>(); val h = HashMap<String, Double>(); val k = HashSet<String>()
        for (s in songs) if (s.shared) { recent[s.id]?.let { d[s.id] = it }; plays[s.id]?.let { c[s.id] = it }; if (s.id in likes) { k.add(s.id); h[s.id] = likedAt[s.id] ?: 0.0 } }
            else { val m = MyMusic.mark(s.id); if (m.lp > 0) d[s.id] = m.lp; if (m.pc > 0) c[s.id] = m.pc; if (m.lk) { k.add(s.id); h[s.id] = m.la } }
        recent = d; plays = c; likedAt = h; likes = k; mixes = inMyOrder(MyMusic.mixes())
    }
    val hasCloud get() = own && MyMusic.saved.cloud.isNotEmpty()
    fun lostLogin() { if (!signedIn) return; reset(); message = "You were signed out. Sign in again and everything is back." }
    private fun reset() {
        if (Together.id != null) Together.leave(); Social.signedOut(); Relay.reset(); session++; busy = false; stopAll(); if (own) Downloads.removeCloud(); Downloads.cancel()
        own = false; owner = false; guest = false; sample = false; visitor = false; sharedSongs = emptyList(); MyMusic.setShared(emptyList()); MyMusic.close(); Prefs.put("brewOwnAccount", null); Prefs.put("brewSession", null); Downloads.libraryFile.delete()
        art = emptyMap(); songs = emptyList(); catalog = Catalog(); mixes = emptyList(); likes = emptySet(); recent = emptyMap(); plays = emptyMap(); likedAt = emptyMap(); accountId = null; username = null; signedIn = false; repeat = 0; speed = 1f; sheet = null; playerOpen = false; sleep(null); Friends.reset(); Widgets.update(); PlayService.stop()
    }
    /** here and now, also with no internet; cukees.com is told right after, or at the next start */
    fun signOut() {
        val t = API.Jar.token(); S.left = true; API.Jar.clear(); reset(); coil.Coil.imageLoader(app).let { it.memoryCache?.clear(); it.diskCache?.clear() }; API.client.dispatcher.cancelAll()
        if (t != null) Prefs.put("brewSignedOut", (Prefs.str("brewSignedOut").split("\n") + t).filter { it.isNotEmpty() }.takeLast(5).joinToString("\n")); go { flushSignOut() }
    }
    suspend fun flushSignOut() {
        val l = Prefs.str("brewSignedOut").split("\n").filter { it.isNotEmpty() }; if (l.isEmpty()) return; val bare = API.client.newBuilder().cookieJar(okhttp3.CookieJar.NO_COOKIES).build(); val left = ArrayList<String>()
        for (t in l) { val r = okhttp3.Request.Builder().url(API.root + "/api/logout").header("X-Brew", "1").header("Cookie", "brew_s=$t").post(okhttp3.RequestBody.create(null, "{}")).build()
            val code = runCatching { API.raw(r, bare).use { it.code } }.getOrDefault(0); if (code !in 200..299 && code != 401) left.add(t) }
        Prefs.put("brewSignedOut", left.joinToString("\n"))
    }

    // ---------------- likes, versions, playlists
    private val pending = HashSet<String>()
    fun like(s: Song) { if (s.host || !pending.add(s.id)) return; val on = s.id !in likes; val mine = session
        go { try { if (own && MyMusic.fp(s.id) != null) MyMusic.like(s.id, on) else API.call("/api/like", jo("id" to s.id, "on" to on)); if (mine != session) return@go
            if (on) { likes = likes + s.id; likedAt = likedAt + (s.id to now()); celebration++; BrewSounds.play("pop"); Haptics.success() } else { likes = likes - s.id; Haptics.tick() }; note() } catch (e: CancellationException) { throw e } catch (e: Throwable) { message = e.said() } finally { pending.remove(s.id) } } }
    var mainVersions by mutableStateOf<Map<String, String>>(emptyMap()); private set
    fun loadPrefs() { mainVersions = Prefs.obj("brewMainV").mapValues { it.value.str } }
    fun versions(s: Song): List<Song> = catalog.versions[catalog.versionKeys[s.id] ?: ""] ?: listOf(s)
    fun isMain(s: Song) = catalog.versionKeys[s.id] == null || catalog.grouped(versions(s), plays, mainVersions).firstOrNull()?.main?.id == s.id
    fun makeMain(s: Song) { val k = catalog.versionKeys[s.id] ?: return; mainVersions = mainVersions + (k to s.id); Prefs.put("brewMainV", j(mainVersions).toString()); say("Main version: " + s.versionLabel) }
    fun mains(l: List<Song>) = if (S.versions) catalog.grouped(l, plays, mainVersions).map { it.main } else l
    fun inMyOrder(l: List<Mix>): List<Mix> { val o = Prefs.str("brewMixOrder").split("\n").withIndex().associate { it.value to it.index }; return l.withIndex().sortedWith(compareBy({ o[it.value.id] ?: (100000 + it.index) })).map { it.value } }
    fun orderMixes(l: List<Mix>) { mixes = l; Prefs.put("brewMixOrder", l.joinToString("\n") { it.id }) }
    suspend fun createPlaylist(t: String, ids: List<String> = emptyList()): Mix? {
        val n = t.trim().take(120); if (n.isEmpty()) return null; if (guest || sample) { say("Sign in with your own account to make playlists."); return null }
        return try { val m = if (own) MyMusic.newList(n, ids) else Mix.of(API.obj("/api/playlists", jo("name" to n, "ids" to ids))) ?: return null; mixes = mixes + m; Haptics.tap(); m } catch (e: CancellationException) { throw e } catch (e: Throwable) { message = e.said(); null }
    }
    /** the picture is on cukees.com now: every device shows it */
    fun pictured(id: String, cover: String) { mixes = mixes.map { if (it.id == id) it.copy(cover = cover, coverId = null) else it } }
    fun editPlaylist(id: String, name: String? = null, ids: List<String>? = null) {
        val old = mixes.firstOrNull { it.id == id } ?: return; mixes = mixes.map { if (it.id == id) it.copy(name = name ?: it.name, ids = ids ?: it.ids) else it }
        if (own) { MyMusic.updateList(id, name, ids); return }
        go { runCatching { API.call("/api/playlists/$id", JsonObject(listOfNotNull(name?.let { "name" to j(it) }, ids?.let { "ids" to j(it) }).toMap()), "PUT") }.onFailure { e -> mixes = mixes.map { if (it.id == id) old else it }; message = e.said() } }
    }
    fun addTo(id: String, l: List<String>) { val m = mixes.firstOrNull { it.id == id } ?: return; val f = l.filter { it !in m.ids }; if (f.isEmpty()) { say("Already in “${m.name}”"); return }; editPlaylist(id, ids = m.ids + f); say("Added to “${m.name}”"); Haptics.tap() }
    fun removeFrom(id: String, l: Set<String>) { val m = mixes.firstOrNull { it.id == id } ?: return; editPlaylist(id, ids = m.ids.filter { it !in l }) }
    fun deletePlaylist(id: String) {
        val at = mixes.indexOfFirst { it.id == id }; if (at < 0) return; val old = mixes[at]; mixes = mixes - old; Pictures.remove("mix:$id"); if (own) { MyMusic.deleteList(id); say("In Recently deleted for 30 days"); return }
        go { runCatching { API.call("/api/playlists/$id", null, "DELETE") }.onFailure { e -> mixes = mixes.toMutableList().also { it.add(minOf(at, it.size), old) }; message = e.said() } }
    }
    fun removeOwn(ids: Set<String>) { go { if (current?.id in ids) { if (index + 1 < queue.size) next() else stopAll() }; queue.indices.reversed().filter { it > index && queue[it].id in ids }.forEach { removeUpcoming(it) }; MyMusic.remove(ids); applyOwn(); say(if (ids.size == 1) "In Recently deleted for 30 days" else "${ids.size} songs are in Recently deleted") } }
    suspend fun deleteAccount(pw: String) { API.call("/api/me", jo("password" to pw), "DELETE"); if (own) { MyMusic.removeAll(); Downloads.removeCloud() }; signOut() }
    val mixCards: List<Card> get() = mixes.map { card(it) }
    fun card(m: Mix): Card { val t = m.ids.mapNotNull { catalog.lookup[it] }; val pic = Pictures.key("mix:" + m.id) ?: m.picture; return Card("mix:" + m.id, m.name, count(t.size, "song"), t, pic?.let { (t.firstOrNull() ?: Song("x")).pictured(it) }) }
    val liked: List<Song> get() = likes.mapNotNull { catalog.lookup[it] }.sortedByDescending { likedAt[it.id] ?: 0.0 }
}

/** What opens over everything else */
sealed class Sheet {
    data class SongMenu(val song: Song, val mix: String? = null, val list: String? = null) : Sheet()
    data class AddTo(val ids: List<String>) : Sheet()
    data class NewList(val ids: List<String> = emptyList()) : Sheet()
    data class Edit(val song: Song) : Sheet()
    data class FixLyrics(val song: Song, val line: Int? = null) : Sheet()
    data class LyricCard(val song: Song) : Sheet()
    data class Profile(val who: String) : Sheet()
    data class FullPage(val name: String, val arg: Any? = null) : Sheet()
}
