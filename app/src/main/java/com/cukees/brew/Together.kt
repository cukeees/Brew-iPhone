package com.cukees.brew

import android.net.Uri
import android.os.SystemClock
import androidx.compose.runtime.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.asRequestBody
import java.io.File
import kotlin.math.abs

/** Listening together: the host sends what plays; a guest plays their own copy of the song (or the host's, for the session only) in sync. */
object Together {
    data class Chat(val id: String, val mine: Boolean, val username: String, val text: String, val pending: Boolean)
    data class Wish(val id: String, val title: String, val artist: String, val by: String, val votes: Int, val mine: Boolean, val have: Boolean?)
    data class Member(val id: Int, val username: String, val animal: String?, val av: Int)
    var id by mutableStateOf<String?>(null); private set
    var host by mutableStateOf(false); private set
    var song by mutableStateOf(""); private set
    var missing by mutableStateOf(false); private set
    var otherDevice by mutableStateOf(false); private set
    var ended by mutableStateOf(""); var endsIn by mutableIntStateOf(0); var alone by mutableStateOf(false)
    var chat by mutableStateOf<List<Chat>>(emptyList()); var wishes by mutableStateOf<List<Wish>>(emptyList()); var canWish by mutableStateOf(false); var knowsWishes by mutableStateOf(false)
    var members by mutableStateOf<List<Member>>(emptyList()); var hostId by mutableIntStateOf(0); var myId by mutableIntStateOf(0)
    var copy by mutableStateOf(false); var part by mutableDoubleStateOf(-1.0); var slow by mutableStateOf(false)
    val hostName get() = members.firstOrNull { it.id == hostId }?.username ?: ""
    var liveUp = false
    private val dev = (1..16).map { "abcdefghijklmnopqrstuvwxyz0123456789".random() }.joinToString("")
    private var job: Job? = null; private var take = false; private var n = 0L; private var sent: JsonObject? = null; private var sentAt = 0L; private var lastKey = ""
    private var waiting = ArrayList<Pair<Long, String>>(); private var served: List<JsonObject> = emptyList()
    private var kick = true; private var gotAt = 0L; private var lastAsk = ""; private var lastSong: JsonObject? = null; private var lastNow = 0.0; private var lastX: String? = null
    private var files: Map<String, String> = emptyMap(); private val local = HashMap<String, File>(); private val fetching = HashSet<String>(); private val fetchWait = HashMap<String, Long>()
    private val shareWait = HashMap<String, Long>(); private val shareTries = HashMap<String, Int>(); private var upJob: Job? = null; private var upFp: String? = null
    private var limBytes = 70L shl 20; private var limSec = 600.0; private var lag = 0.1; private var nudged = 0L; private var nudges = 0; private var nudgeSong = ""
    private var extraFor = ""; private val firstSeen = HashMap<String, Long>(); private var wantFp = ""; private var canLive = false; private var xSent = ""
    private var mine = HashMap<String, Song>(); private var mineOf: List<Song>? = null
    private fun t() = SystemClock.elapsedRealtime()
    private val dir by lazy { File(app.cacheDir, "together").also { it.deleteRecursively(); it.mkdirs() } }
    private fun my(k: String): Song? { if (mineOf !== P.songs) { mineOf = P.songs; mine = HashMap(); for (s in P.songs) mine.putIfAbsent(nk(s.title) + "|" + nk(s.artist), s) }; return mine[k] }

    fun status(): String = when {
        song.isEmpty() -> if (host) "Play something: friends hear it with you." else "Waiting for the host to play something."
        host -> if (alone) "Nobody else is here yet." else "Friends hear what you play."
        part >= 0 -> "Getting the song from the host: ${(part * 100).toInt()} %. " + if (slow) "The connection is slow, so this takes a moment." else "It starts when it's all here."
        slow -> "Slow connection: you may be a moment behind the host."
        copy -> "You hear the host's copy, for this session only."
        missing -> if (LiveSound.state == "on") "Live sound until the host's copy is here." else "Getting the host's copy…"
        else -> "Your own copy, in sync with the host."
    }
    suspend fun start(): String? = try { begin(API.obj("/api/together", jo())["id"].str, true); null } catch (c: CancellationException) { throw c } catch (e: Throwable) { e.said() }
    fun join(r: String) = begin(r, false)
    suspend fun joinLink(r: String) { try { API.call("/api/together/$r/join", jo()); join(r) } catch (c: CancellationException) { throw c } catch (e: Throwable) { P.message = e.said() } }
    private fun begin(r: String, h: Boolean) {
        if (r.isEmpty()) return; job?.cancel(); endCopies(); id = r; host = h; sent = null; lastKey = ""; otherDevice = false; take = false; ended = ""; alone = false; endsIn = 0; clearChat(); kick = true; gotAt = 0; lastAsk = ""; lastSong = null; song = ""; missing = false
        PlayService.wake(); job = main.launch { while (isActive && id == r) { tick(); withTimeoutOrNull(if (host) 1500L else 2500L) { poked.receive() } } }
    }
    private val poked = kotlinx.coroutines.channels.Channel<Unit>(kotlinx.coroutines.channels.Channel.CONFLATED)
    fun poke() { if (id != null) { kick = true; poked.trySend(Unit) } }
    /** the player changed something: friends hear about it at once */
    fun changed() { if (id != null && host && !otherDevice) { Tap.clear(); poke() } }
    fun hostHere() { otherDevice = false; take = true; sent = null; poke() }
    fun leave() { val r = id ?: return; go { runCatching { API.call("/api/together/$r/leave", jo()) } }; over("") }
    private fun over(said: String) { ended = said; job?.cancel(); job = null; id = null; song = ""; missing = false; otherDevice = false; alone = false; endsIn = 0; clearChat(); LiveSound.stop(); LiveHost.stop(false); endCopies(); PlayService.changed() }
    private fun clearChat() { chat = emptyList(); waiting.clear(); served = emptyList(); wishes = emptyList(); canWish = false; wishSig = ""; wishNext = null; wishAsked = false; knowsWishes = false }
    private fun endCopies() { upJob?.cancel(); upJob = null; upFp = null; xSent = ""; copy = false; files = emptyMap(); extraFor = ""; local.clear(); fetchWait.clear(); shareWait.clear(); shareTries.clear(); wantFp = ""; part = -1.0; slow = false; members = emptyList(); hostId = 0; firstSeen.clear(); P.dropSessionCopy(); TempSongs.clear(); dir.listFiles()?.forEach { it.delete() } }

    suspend fun say(x: String): String? { val r = id ?: return null; val m = x.take(240); waiting.add(System.currentTimeMillis() to m); showChat(served)
        return try { API.call("/api/together/$r/chat", jo("text" to m)); poke(); null } catch (c: CancellationException) { throw c } catch (e: Throwable) { waiting.removeAll { it.second == m }; showChat(served); e.said() } }
    private fun showChat(l: List<JsonObject>) { served = l
        val out = l.mapIndexedNotNull { i, c -> val x = c["text"].strOrNull ?: return@mapIndexedNotNull null; val u = c["id"].int; Chat("${c["at"].num.toLong()}:$u:$i", myId != 0 && u == myId, c["username"].str, x, false) }
        val t = System.currentTimeMillis(); waiting.removeAll { w -> t - w.first > 8000 || out.any { it.mine && it.text == w.second } }; chat = out + waiting.mapIndexed { i, w -> Chat("w${w.first}:$i", true, "", w.second, true) } }

    // ---- what plays next is voted on
    private var wishSig = ""; private var wishNext: String? = null; private var wishAsked = false; private var wishBusy = false; private var wishWaited = false
    private suspend fun sendWish(b: JsonObject): String? { val r = id ?: return null; return try { API.call("/api/together/$r/wish", b); poke(); null } catch (c: CancellationException) { throw c } catch (e: Throwable) { e.said() } }
    suspend fun wish(t: String, a: String) = sendWish(jo("add" to jo("title" to t, "artist" to a)))
    suspend fun vote(w: Wish) = sendWish(jo("vote" to w.id, "on" to !w.mine))
    suspend fun allowWishes(on: Boolean): String? { wishSig = ""; return sendWish(jo("open" to on)) }
    private fun showWishes(o: JsonObject) {
        val on = (o["wish"] as? JsonPrimitive)?.booleanOrNull ?: return; knowsWishes = true
        val l = o["wishes"].list.mapNotNull { w -> val x = w.obj; val f = x["fp"].strOrNull ?: return@mapNotNull null; Wish(f, x["title"].str, x["artist"].str, x["by"].str, x["votes"].int, x["mine"].yes, (x["have"] as? JsonPrimitive)?.booleanOrNull) }; wishes = l; canWish = on
        if (!host || otherDevice || wishBusy || !(on || !wishAsked)) return
        fun have(w: Wish) = my(nk(w.title) + "|" + nk(w.artist))
        val cur = o["song"].obj["fp"].str; val ask = LinkedHashMap<String, Any?>(); val new = l.filter { it.have == null }
        if (new.isNotEmpty()) { ask["have"] = new.filter { have(it) != null }.map { it.id }; ask["no"] = new.filter { have(it) == null }.map { it.id } }; if (cur.isNotEmpty() && l.any { it.id == cur }) ask["done"] = cur
        val next = P.queue.drop(P.index + 1).take(4); val sig = "$cur|${next.isEmpty()}"; if (next.isNotEmpty() && sig != wishSig) { wishSig = sig; ask["offer"] = next.map { jo("title" to it.title, "artist" to it.artist) } }
        if (ask.isNotEmpty()) { wishBusy = true; wishAsked = true; go { try { sendWish(j(ask) as JsonObject) } finally { wishBusy = false } } }
        val best = l.firstOrNull { it.votes > 0 && it.have != false && it.id != cur }; val s = best?.let { have(it) }
        if (s != null && s.id != P.current?.id) { if (wishNext != s.id) { wishWaited = P.putNext(s, if (wishWaited) null else wishNext); wishNext = s.id } } else if (wishNext != null && (best == null || wishNext == P.current?.id)) wishNext = null
    }

    private fun quiet(ask: String): Boolean { if (liveUp && !kick && t() - gotAt < 8000 && ask == lastAsk) return true; kick = false; lastAsk = ask; return false }
    private fun fileOf(s: Song) = MyMusic.file(s.id) ?: Downloads.file(s.id)
    private fun tell(s: Song, full: Boolean): JsonObject { val m = linkedMapOf<String, Any?>("title" to s.title, "artist" to s.artist); if (full) { m["dur"] = P.duration; m["pos"] = P.precise; m["playing"] = P.playing }; if (s.akey.isNotEmpty() && !BrewFiles.isLocal(s.id)) m["tid"] = s.id; return j(m) as JsonObject }
    private suspend fun tick() {
        val r = id ?: return
        try {
            val o: JsonObject
            if (host && otherDevice) { if (quiet("")) return; o = API.obj("/api/together/$r") }
            else if (host) {
                val s = P.current?.let { c -> JsonObject(tell(c, true) + (P.queue.getOrNull(P.index + 1)?.let { mapOf("next" to tell(it, false)) } ?: emptyMap())) }; val old = sent
                val expect = old?.get("pos").num + if (old?.get("playing").yes) (t() - sentAt) / 1000.0 else 0.0
                val diff = (old == null) != (s == null) || s?.get("title") != old?.get("title") || s?.get("artist") != old?.get("artist") || s?.get("playing") != old?.get("playing") || abs(s?.get("pos").num - expect) > 1.2
                if (diff || t() - sentAt > 8000) { n = maxOf(System.currentTimeMillis(), n + 1); val k = take; take = false; kick = false; val at = t(); o = API.obj("/api/together/$r", jo("song" to s, "n" to n, "dev" to dev, "take" to k)); sent = s; sentAt = at } else { if (quiet("")) return; o = API.obj("/api/together/$r") }
            } else {
                val ask = if (missing && song.isNotEmpty()) "?need=1" else ""; val at = t()
                if (quiet(ask)) { lastSong?.let { follow(it, lastNow + (t() - gotAt), r, lastX) }; return }
                o = API.obj("/api/together/$r$ask"); lag = ((t() - at) / 2000.0).coerceIn(0.03, 1.0)
            }
            if (id != r) return
            gotAt = t(); lastSong = o["song"] as? JsonObject; lastNow = o["now"].numOrNull ?: now(); lastX = o["xfp"].strOrNull; canLive = o["canLive"].yes
            o["lim"].obj.let { l -> if (l["mb"].int > 0) limBytes = l["mb"].int.toLong() shl 20; if (l["sec"].num > 0) limSec = l["sec"].num }
            files = o["files"].obj.mapValues { it.value.str }; hostId = o["host"].int; if (o["me"].int > 0) myId = o["me"].int
            members = o["members"].list.mapNotNull { m -> val x = m.obj; x["username"].strOrNull?.let { Member(x["id"].int, it, x["animal"].strOrNull, x["av"].int) } }
            alone = host && o["alone"].yes; val left = o["endsAt"].num - lastNow; endsIn = if (o["endsAt"].num > 0 && left < 600_000) maxOf(1, Math.round(left / 60000).toInt()) else 0
            val s = lastSong
            if (s != null && s["title"].strOrNull != null) { song = s["title"].str + " — " + s["artist"].str
                if (!host) follow(s, lastNow, r, lastX) else if (!otherDevice) { if (members.size > 1 || o["needLive"].yes) { share(s, r); extrasUp(s, r) } else { upJob?.cancel(); upJob = null; upFp = null } }
            } else { song = ""; missing = false; copy = false; upJob?.cancel(); upFp = null }
            showChat(o["chat"].list.map { it.obj }); showWishes(o)
            val fp = s?.get("fp").str; val live = o["live"].strOrNull
            LiveSound.sync(r, live, !host && missing && song.isNotEmpty() && !copy && part < 0 && firstSeen[fp]?.let { t() - it > 12000 } == true)
            if (host) LiveHost.sync(r, Rtc.canHost && canLive && !otherDevice, o["needLive"].yes && (files[fp] == null || o["wantLive"].yes))
            val stuck = wantFp.isNotEmpty() && (firstSeen["w$wantFp"]?.let { t() - it > 8000 } ?: run { firstSeen["w$wantFp"] = t(); false }); val sl = stuck || (!host && lag > 0.5); if (sl && !slow) P.say("Slow connection: listening together may lag."); slow = sl
        } catch (c: CancellationException) { throw c } catch (e: BrewError) {
            if (e.code == 409 && host) { if (!otherDevice) { otherDevice = true; LiveHost.stop(false) } } else if (e.code == 404 || e.code == 403) { val m = e.message ?: ""; over(if (m.contains("4 hours") || m.contains("15 minutes")) m else "The session has ended.") }
        } catch (_: Throwable) { }
    }
    private fun follow(s: JsonObject, now: Double, r: String, x: String?) {
        val key = nk(s["title"].str) + "|" + nk(s["artist"].str); val own = my(key); val play = s["playing"].yes; val at = s["at"].numOrNull ?: now; val want = s["pos"].num + if (play) maxOf(0.0, (now - at) / 1000) + lag else 0.0; val fp = s["fp"].str
        (s["next"] as? JsonObject)?.let { nx -> val f = nx["fp"].str; if (f.isNotEmpty() && my(nk(nx["title"].str) + "|" + nk(nx["artist"].str)) == null) files[f]?.let { fetch(f, it) } }
        var pick = own; var wait = ""
        if (pick == null && fp.isNotEmpty() && (files[fp] != null || local[fp] != null)) { if (x == fp) extras(fp, r)
            if (local[fp] == null) { wait = fp; files[fp]?.let { fetch(fp, it) }; if (P.current?.host == true && P.current?.id != "tog:$fp" && P.playing) P.drive { P.pause() } } else pick = temp(fp, s) }
        if (wantFp != wait) { wantFp = wait; part = if (wait.isEmpty()) -1.0 else 0.0 }
        if (pick == null && fp.isNotEmpty()) firstSeen.getOrPut(fp) { t() }; copy = own == null && pick != null
        if (key != lastKey) { lastKey = key; missing = own == null; if (own == null && P.playing && P.current?.id != pick?.id) P.drive { P.pause() } }
        val go = pick ?: return
        if (P.current?.id != go.id || !P.loaded) { nudged = t(); P.drive { P.source = "Listening together"; P.start(listOf(go), 0, want, play) }; return }
        val off = abs(P.precise - want); val small = off <= 0.75; if (nudgeSong != go.id) { nudgeSong = go.id; nudges = 0 }
        val jump = off > 0.75 && !P.loading || off > 0.35 && !P.loading && (!play || t() - nudged > 5000)
        if (jump && !(small && play && nudges >= 3) && (P.duration <= 0 || want < P.duration - 0.3)) { nudged = t(); if (small && play) nudges++; P.drive { P.seek(want + if (play) 0.08 else 0.0) } }
        if (play != P.playing) P.drive { if (play) P.resume() else P.pause() }
    }
    private fun temp(fp: String, s: JsonObject): Song { val sid = "tog:$fp"; val hex = fp.drop(2); TempSongs.audio[sid] = Uri.fromFile(local[fp]!!).toString()
        return Song(sid, "", if (TempSongs.art["tog_$hex"] != null) "tog_$hex" else null, Meta(s["title"].strOrNull, s["artist"].strOrNull, s["album"].strOrNull?.ifEmpty { null }, duration = s["dur"].numOrNull), hasLyrics = TempSongs.lyrics[sid] != null) }
    private fun fetch(fp: String, path: String) {
        if (local[fp] != null || fp in fetching || t() < (fetchWait[fp] ?: 0)) return; fetching.add(fp); val r = id
        go { val f = File(dir, fp.drop(2).filter { it.isLetterOrDigit() } + ".audio"); val ok = withContext(IO) { runCatching { API.raw(Request.Builder().url(API.url(path)).build()).use { x -> if (!x.isSuccessful) return@use false; val b = x.body!!; val all = b.contentLength(); var got = 0L; var said = 0L
                b.byteStream().use { i -> f.outputStream().use { o -> val buf = ByteArray(1 shl 16); while (true) { val k = i.read(buf); if (k < 0) break; o.write(buf, 0, k); got += k; if (all > 0 && got - said > all / 50) { said = got; ui.post { if (wantFp == fp) part = got.toDouble() / all } } } } }; all <= 0 || got == all } }.getOrDefault(false) }
            fetching.remove(fp); if (id != r || r == null) { f.delete(); return@go }; if (ok) { local[fp] = f; if (wantFp == fp) poke() } else { f.delete(); fetchWait[fp] = t() + 3000 } }
    }
    private fun extras(fp: String, r: String) {
        if (extraFor == fp) return; extraFor = fp
        go { val o = runCatching { API.obj("/api/together/$r/extra") }.getOrNull(); if (o == null || o["fp"].str != fp) { extraFor = ""; return@go }; val hex = fp.drop(2); val sid = "tog:$fp"
            o["cover"].strOrNull?.substringAfter(',', "")?.takeIf { it.isNotEmpty() }?.let { c -> runCatching { val f = File(dir, hex.filter { it.isLetterOrDigit() } + ".jpg"); f.writeBytes(android.util.Base64.decode(c, 0)); TempSongs.art["tog_$hex"] = f } }
            (o["lyrics"] as? JsonObject)?.let { ly -> val l = ly["lines"].list.map { q -> val y = q.obj; val w = y["w"].list.mapNotNull { a -> val z = a.list; if (z.size < 3) null else jo("text" to z[2].str, "start" to z[0].num, "end" to z[1].num, "space" to true) }; JsonObject(mapOf("text" to j(y["x"].str)) + (y["t"].numOrNull?.let { mapOf("start" to j(it)) } ?: emptyMap()) + (if (w.isNotEmpty()) mapOf("words" to JsonArray(w)) else emptyMap())) }
                TempSongs.lyrics[sid] = jo("model" to jo("synced" to ly["synced"].yes, "lines" to l)).toString() }
            P.refreshHostCopy(sid, if (TempSongs.art["tog_$hex"] != null) "tog_$hex" else null, TempSongs.lyrics[sid] != null) }
    }
    /** hosting: the song that plays and the next one go up for friends who don't have them */
    private fun share(s: JsonObject, r: String) {
        val cur = P.current ?: return; if (nk(cur.title) != nk(s["title"].str) || nk(cur.artist) != nk(s["artist"].str)) return; val nx = s["next"] as? JsonObject; val fp0 = s["fp"].str; val fp1 = nx?.get("fp").str
        upFp?.let { if (it == fp0 || (it == fp1 && files[fp0] != null)) return; upJob?.cancel(); upFp = null }
        for ((k, pair) in listOf(fp0 to cur, fp1 to P.queue.getOrNull(P.index + 1)).withIndex()) {
            val (fp, so) = pair; if (k == 1 && (files[fp0] == null || so == null || nk(so.title) != nk(nx!!["title"].str))) return
            if (fp.isEmpty() || so == null || files[fp] != null || t() < (shareWait[fp] ?: 0)) continue; val len = if (k == 0) P.duration else so.m.duration ?: 0.0; val f = fileOf(so)
            if (len > limSec || f == null || f.length() !in 1..limBytes) { shareWait[fp] = t() + 300_000; continue }; upFp = fp
            val type = when ((MyMusic.item(so.id)?.origin ?: f.name).substringAfterLast('.').lowercase()) { "mp3" -> "audio/mpeg"; "m4a", "mp4", "alac", "m4b" -> "audio/mp4"; "aac" -> "audio/aac"; "flac" -> "audio/flac"; "wav" -> "audio/wav"; "ogg", "oga", "opus" -> "audio/ogg"; "aif", "aiff" -> "audio/aiff"; else -> sniff(f) }
            upJob = go { val code = runCatching { API.raw(Request.Builder().url(API.url("/api/together/$r/file?fp=${API.enc(fp)}&dur=${Math.round(len)}")).header("X-Brew", "1").put(f.asRequestBody(type.toMediaType())).build(), API.client.newBuilder().writeTimeout(5, java.util.concurrent.TimeUnit.MINUTES).callTimeout(8, java.util.concurrent.TimeUnit.MINUTES).build()).use { it.code } }.getOrDefault(0)
                ensureActive(); if (upFp == fp) { upFp = null; upJob = null }; if (id != r) return@go; val tries = shareTries[fp] ?: 0
                if (code == 200) { shareTries.remove(fp); shareWait[fp] = t() + 3000; poke() } else if (code in listOf(400, 403, 413, 415) || tries >= 5) shareWait[fp] = t() + 300_000 else { shareTries[fp] = tries + 1; shareWait[fp] = t() + listOf(2, 5, 12, 25, 40)[minOf(tries, 4)] * 1000L } }; return
        }
    }
    private fun sniff(f: File): String = runCatching { f.inputStream().use { val b = ByteArray(12); it.read(b); val s = b.toString(Charsets.ISO_8859_1); when { s.startsWith("fLaC") -> "audio/flac"; s.startsWith("OggS") -> "audio/ogg"; s.startsWith("RIFF") -> "audio/wav"; s.contains("ftyp") -> "audio/mp4"; else -> "audio/mpeg" } } }.getOrDefault("audio/mpeg")
    private fun extrasUp(s: JsonObject, r: String) {
        val fp = s["fp"].str; val c = P.current ?: return; if (fp.isEmpty() || xSent == fp || members.size < 2 || nk(c.title) != nk(s["title"].str)) return; xSent = fp
        go { val b = linkedMapOf<String, Any?>("fp" to fp, "dev" to dev)
            Art.bitmap(c, 720)?.let { bm -> withContext(IO) { val sq = minOf(bm.width, bm.height, 720); Pics.jpeg(Pics.fill(Art.soft(bm), sq, sq), 290_000) } }?.let { b["cover"] = "data:image/jpeg;base64," + android.util.Base64.encodeToString(it, android.util.Base64.NO_WRAP) }
            if (c.hasLyrics) Lyrics.of(runCatching { Lyrics.raw(c) }.getOrNull())?.let { l -> val x = l.lines.take(600).filter { it.text.isNotBlank() }.map { q -> val m = linkedMapOf<String, Any?>("x" to q.text.trim()); q.start?.let { m["t"] = it }; q.words?.take(80)?.filter { it.start != null }?.takeIf { it.isNotEmpty() }?.let { w -> m["w"] = w.map { listOf(it.start, it.end ?: (it.start!! + 0.3), it.text) } }; m }; if (x.isNotEmpty()) b["lyrics"] = jo("synced" to l.synced, "lines" to x) }
            if (id != r || P.current?.id != c.id || b.size < 3) { if (xSent == fp && P.current?.id != c.id) xSent = ""; return@go }; runCatching { API.call("/api/together/$r/extra", j(b), "PUT") }.onFailure { if (xSent == fp) xSent = "" } }
    }
}
