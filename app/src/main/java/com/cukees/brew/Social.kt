package com.cukees.brew

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import androidx.compose.runtime.*
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/** how the friends code compares titles and artists */
fun nk(s: String) = Song.fold(s).filter { it.isLetterOrDigit() }

/** what cukees.com hears while you listen (now playing), like the iPhone */
object Social {
    val client by lazy { Prefs.str("brewNowClient").ifEmpty { ("and" + java.util.UUID.randomUUID().toString().replace("-", "").take(12)).also { Prefs.put("brewNowClient", it) } } }
    private var key = ""; private var at = 0L; private var pos = 0.0; private var lastSent = 0
    fun signedOut() { key = ""; at = 0 }
    fun tick(heard: Double?) {
        val t = P.current ?: return; if (!P.signedIn || P.visitor || P.sample || P.own || t.host) return
        val k = t.id + if (P.playing) "|play" else "|pause"; val since = (SystemClock.elapsedRealtime() - at) / 1000.0; val expect = pos + if (P.playing) since * P.speed else 0.0
        if (k == key && !(abs(P.seconds - expect) > 3) && !(P.playing && since > 15)) return
        val fresh = !key.startsWith(t.id + "|"); key = k; at = SystemClock.elapsedRealtime(); pos = P.seconds
        val b = linkedMapOf<String, Any?>("id" to t.id, "pos" to maxOf(0.0, P.seconds), "paused" to !P.playing, "c" to client, "d" to "phone"); if (fresh) b["q"] = P.queue.drop(P.index).take(100).map { it.id }
        go { runCatching { API.call("/api/now", j(b)) } }
    }
}

/** the owner's songs play from cukees.com: what the computer plays (or paused in the last half hour) goes on here */
object Handoff {
    class Now(val id: String, val pos: Double, val paused: Boolean, val at: Double, val phone: Boolean, val queue: List<String>)
    var now by mutableStateOf<Now?>(null); private set
    private var gone = ""
    suspend fun check() {
        if (!P.signedIn || P.visitor || P.sample || P.own || P.playing) { now = null; return }
        val o = runCatching { API.obj("/api/now/mine?c=" + Social.client)["now"].obj }.getOrElse { return }; val id = o["id"].strOrNull
        val r = id?.let { Now(it, o["pos"].num, o["paused"].yes, o["at"].num, o["dev"].str == "ph", o["queue"].list.map { q -> q.str }) }
        now = r?.takeIf { P.catalog.lookup[it.id] != null && gone != it.id + it.at && !(P.current?.id == it.id && abs(P.seconds - it.pos) < 20) }
    }
    fun take() { val r = now ?: return; var l = r.queue.mapNotNull { P.catalog.lookup[it] }; if (l.none { it.id == r.id }) l = listOfNotNull(P.catalog.lookup[r.id]) + l; now = null; Haptics.success(); P.begin(l, maxOf(0, l.indexOfFirst { it.id == r.id }), if (r.phone) "From your other phone" else "From your computer", position = maxOf(0.0, r.pos)) }
    fun dismiss() { now?.let { gone = it.id + it.at }; now = null }
}
/** the queue and the place move between your devices */
object Relay {
    class Shot(val rev: Int, val source: String?, val queue: List<String>, val device: String?, val position: Double, val playing: Boolean, val rate: Float)
    var other by mutableStateOf<Shot?>(null); private set
    var problem by mutableStateOf<String?>(null)
    private val device = java.util.UUID.randomUUID().toString(); private var rev = -1; private var owns = false; private var busy = false; private var again = false; private var epoch = 0
    private var order = emptyList<String>(); private var wasPlaying = false; private var time = 0.0; private var sent = 0L; private var check = 0L; private var rate = 1f
    private var job: Job? = null
    fun reset() { epoch++; other = null; problem = null; rev = -1; owns = false; busy = false; again = false; wasPlaying = false; order = emptyList(); job?.cancel(); job = null }
    private fun tag(s: Song) = BrewFiles.fingerprint(s.title, s.artist)
    fun match(x: Shot): List<Song?> { val m = HashMap<String, Song>(); for (s in P.songs) m.putIfAbsent(tag(s), s); return x.queue.map { m[it] } }
    private fun allowed() = P.signedIn && !P.visitor && P.accountId != null
    private suspend fun read(e: Int): Shot? {
        val o = API.obj("/api/playback"); if (e != epoch || !allowed()) return null
        val x = Shot(o["rev"].int, o["source"].strOrNull, o["queue"].list.map { it.str }, o["device"].strOrNull, o["position"].num, o["playing"].yes, o["rate"].numOrNull?.toFloat() ?: 1f); if (x.rev < rev) return null
        val lost = owns && x.device != device; rev = x.rev; owns = x.device == device; other = if (owns || x.queue.isEmpty()) null else x
        if (lost) { P.pause(); wasPlaying = false; P.say("Playback continued on another device") }; problem = null; return x
    }
    suspend fun refresh() { if (!allowed()) return; if (busy) { again = true; return }; val e = epoch; busy = true; again = false; try { read(e) } catch (x: CancellationException) { throw x } catch (_: Throwable) { } finally { if (e == epoch) busy = false } }
    private suspend fun write(e: Int, l: List<String>, at: Double, play: Boolean, claim: Boolean, r: Float) {
        val o = API.obj("/api/playback", jo("device" to device, "source" to "Android", "queue" to l, "position" to maxOf(0.0, at), "rate" to r, "playing" to play, "rev" to rev, "claim" to claim)); if (e != epoch) return
        rev = o["rev"].int; owns = true; other = null; problem = null; sent = SystemClock.elapsedRealtime()
    }
    fun take(want: Int) = go {
        if (!allowed() || busy) return@go; val e = epoch; busy = true
        try { val x = read(e) ?: return@go; if (x.rev != want || other == null) { problem = "The queue changed. Check it and tap again."; return@go }
            val m = match(x); if (m.firstOrNull() == null) { problem = "Add the current song first."; return@go }; val l = m.filterNotNull(); val at = minOf(x.position, maxOf(0.0, (l[0].m.duration ?: 86400.0) - 0.2))
            write(e, l.map { tag(it) }, at, true, true, x.rate); P.speed(x.rate); P.begin(l, 0, "From " + (x.source ?: "Brew"), position = at)
        } catch (c: CancellationException) { throw c } catch (_: Throwable) { again = true; problem = "That didn't work. Try again." } finally { if (e == epoch) busy = false }
    }
    fun watch() { if (job?.isActive == true) return; job = main.launch {
        refresh(); var retry = SystemClock.elapsedRealtime() + 5000
        while (isActive) {
            delay(if (P.playing) 500 else 900); if (!allowed()) continue; val t = SystemClock.elapsedRealtime()
            if (rev < 0 && t >= retry && Net.online) { retry = t + 20000; refresh() }; if (again && Net.online) refresh()
            if (busy || P.current == null || P.index !in P.queue.indices || rev < 0 || P.current!!.host) continue
            val l = P.queue.drop(P.index).take(500).map { it.id }; val s = P.seconds; val play = P.playing; val gone = (t - check) / 1000.0; val seek = abs(s - time - if (wasPlaying) gone * rate else 0.0) > 1.5
            val began = play && (!wasPlaying || l.firstOrNull() != order.firstOrNull()); val changed = wasPlaying != play || order != l || seek || rate != P.speed; time = s; rate = P.speed; check = t
            if (began || (owns && (changed || (play && t - sent > 45000)))) { val e = epoch; busy = true
                try { write(e, P.queue.drop(P.index).take(500).map { tag(it) }, s, play, began, P.speed) } catch (c: CancellationException) { busy = false; throw c } catch (_: Throwable) { if (e == epoch) again = true }; if (e == epoch) busy = false }
            order = l; wasPlaying = play
        }
    } }
}

/** One open line to cukees.com while Brew is in use: changes on your other devices, friends, sessions and duels arrive at once. */
object Line1 {
    var up by mutableStateOf(false); private set
    private var job: Job? = null; private var ws: WebSocket? = null
    fun start() { if (job?.isActive == true) return; job = main.launch { var wait = 2000L
        while (isActive) { if (!P.signedIn || P.visitor || !Net.online) { delay(1500); continue }
            val mine = P.sync; val began = SystemClock.elapsedRealtime(); try { talk(mine) } catch (c: CancellationException) { throw c } catch (_: Throwable) { } finally { up = false; Together.liveUp = false; ws?.cancel(); ws = null }
            if (SystemClock.elapsedRealtime() - began > 60000) wait = 2000; delay(wait); wait = minOf(wait * 2, 60000) } } }
    fun stop() { job?.cancel(); job = null; ws?.close(1000, null); ws = null; up = false; Together.liveUp = false }
    private suspend fun talk(mine: Int) = coroutineScope {
        val o = API.obj("/api/signal-ticket"); val ticket = o["ticket"].strOrNull ?: return@coroutineScope; val share = o["sharing"].yes
        val q = kotlinx.coroutines.channels.Channel<String?>(kotlinx.coroutines.channels.Channel.UNLIMITED)
        val s = API.client.newBuilder().pingInterval(25, TimeUnit.SECONDS).build().newWebSocket(Request.Builder().url("wss://cukees.com/api/signal?v=2").header("Sec-WebSocket-Protocol", "brew, $ticket").build(), object : WebSocketListener() {
            override fun onOpen(w: WebSocket, r: Response) { q.trySend("") }
            override fun onMessage(w: WebSocket, t: String) { q.trySend(t) }
            override fun onFailure(w: WebSocket, t: Throwable, r: Response?) { q.trySend(null) }
            override fun onClosed(w: WebSocket, c: Int, r: String) { q.trySend(null) }
        }); ws = s
        val status = launch { var last = ""; var n = 0; while (share) { if (up && P.own) { val next = if (P.playing) P.current?.let { MyMusic.fp(it.id) } ?: "paused" else "paused"; if (next != last || n >= 30) { s.send(next); last = next; n = 0 } }; n++; delay(1000) } }
        try { for (m in q) { if (m == null || mine != P.sync) break
            when { m == "" -> { up = true; Together.liveUp = true; Relay.refresh(); if (P.own && MyMusic.sync(true)) P.applyOwn() }
                m == "playback" -> Relay.refresh(); m == "together" -> Together.poke(); m.startsWith("{") -> heard(m)
                else -> go { delay(250); while (MyMusic.working) delay(150); if (P.own) { if (MyMusic.sync(true)) P.applyOwn() } else P.refresh() } } }
        } finally { status.cancel(); s.cancel() }
    }
    private fun heard(t: String) { val m = t.parseObj() ?: return; when (m["k"].str) { "note" -> Notes.said(m); "duel" -> Duels.on(m) } }
}

/** the friends screen's data */
object Friends {
    var data by mutableStateOf<JsonObject?>(null); var error by mutableStateOf("")
    fun reset() { data = null; error = "" }
    suspend fun load() { try { data = API.obj("/api/social"); error = "" } catch (c: CancellationException) { throw c } catch (e: Throwable) { error = e.said() } }
    val list get() = data?.get("friends").list.map { it.obj }
}

/** notifications: a friend request, a reaction, a friend's room, a duel, news */
object Notes {
    val kinds = listOf("request" to "Friend requests", "react" to "Reactions to my songs", "room" to "A friend opens a room", "duel" to "Duels")
    var on by Pref("brewNotes", false); var off by Pref("brewNotesOff", "")
    var front = false
    fun flip(k: String) { val s = off.split(",").filter { it.isNotEmpty() }.toMutableSet(); if (!s.add(k)) s.remove(k); off = s.joinToString(",") }
    fun isOff(k: String) = k in off.split(",")
    fun text(t: String, who: String, song: String, e: String): String? = when (t) { "request" -> "@$who wants to be your friend"; "friends" -> "You and @$who are friends now"; "react" -> "@$who reacted $e to “$song”"; "room" -> "@$who opened a room. Join and listen along."; "duel" -> "@$who wants a duel: “$song”"; else -> null }
    fun said(m: JsonObject) { val t = m["t"].str; val who = m["who"].str; if (isOff(if (t == "friends") "request" else t)) return; val s = text(t, who, m["ti"].str, m["e"].str) ?: return
        if (front) { if (t != "duel") P.say(s) } else if (on) show(t, s, "$t:$who"); go { check(true) } }
    fun show(kind: String, text: String, id: String) {
        val i = PendingIntent.getActivity(app, id.hashCode(), Intent(app, MainActivity::class.java).setAction("brew.note").putExtra("t", kind).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = NotificationCompat.Builder(app, "friends").setSmallIcon(R.drawable.ic_note).setContentTitle("Brew").setContentText(text).setStyle(NotificationCompat.BigTextStyle().bigText(text)).setContentIntent(i).setAutoCancel(true).setColor(0xFFFF7FB5.toInt()).build()
        runCatching { if (NotificationManagerCompat.from(app).areNotificationsEnabled()) app.getSystemService(NotificationManager::class.java).notify(id.hashCode(), n) }
    }
    suspend fun check(quiet: Boolean = false) {
        if (!on && !quiet) return; val s = runCatching { API.obj("/api/social") }.getOrNull() ?: return; val news = ArrayList<Triple<String, String, String>>()
        for (u in s["incoming"].list) text("request", u.obj["username"].str, "", "")?.let { news.add(Triple("request:" + u.obj["id"].str, "request", it)) }
        for (r in s["reacts"].list.take(10)) text("react", r.obj["username"].str, r.obj["ti"].str, r.obj["e"].str)?.let { news.add(Triple("react:" + r.obj["id"].str, "react", it)) }
        for (f in s["friends"].list) f.obj["room"].strOrNull?.let { room -> text("room", f.obj["username"].str, "", "")?.let { news.add(Triple("room:$room", "room", it)) } }
        for (r in Duels.waiting()) text("duel", r["with"].str, r["title"].str, "")?.let { news.add(Triple("duel:" + r["id"].str, "duel", it)) }
        val seen = Prefs.obj("brewNotesSeen").toMutableMap(); val fresh = news.filter { it.first !in seen && !isOff(it.second) }; val t = now(); for (n in news) seen[n.first] = seen[n.first] ?: j(t)
        Prefs.put("brewNotesSeen", JsonObject(seen.filter { it.value.num > t - 40 * 86_400_000.0 }).toString()); if (!quiet) for (n in fresh.take(4)) show(n.second, n.third, n.first)
    }
    fun plan(c: Context) { val w = WorkManager.getInstance(c)
        w.enqueueUniquePeriodicWork("brew-news", ExistingPeriodicWorkPolicy.KEEP, PeriodicWorkRequestBuilder<NewsWork>(1, TimeUnit.HOURS).setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()) }
}
class NewsWork(c: Context, p: WorkerParameters) : CoroutineWorker(c, p) {
    override suspend fun doWork(): Result { if (API.Jar.token() != null && !S.left) withContext(Dispatchers.Main) { if (Notes.on) Notes.check(); Updates.look(true) }; return Result.success() }
}

/** two friends play the rhythm game of the same song at the same time */
object Duels {
    class Invite(val id: String, val who: String, val title: String, val artist: String, val song: Song?)
    data class Duel(val id: String, val who: String, val song: Song, val state: Int = 0, val me: Int = 0, val them: Int = 0, val themDone: Boolean = false, val themLeft: Boolean = false, val startAt: Long = 0)
    var invite by mutableStateOf<Invite?>(null); var duel by mutableStateOf<Duel?>(null); private set
    private var watch: Job? = null; private var sent = -1; private var doneAt = 0L
    private fun find(t: String, a: String) = P.songs.firstOrNull { it.hasLyrics && nk(it.title) == nk(t) && nk(it.artist) == nk(a) }
    fun on(m: JsonObject) {
        val a = m["a"].str; val id = m["id"].str
        if (a == "ask") { if (duel == null && P.game == null) { invite = Invite(id, m["who"].str, m["ti"].str, m["ar"].str, find(m["ti"].str, m["ar"].str)); if (!Notes.front && Notes.on && !Notes.isOff("duel")) Notes.show("duel", Notes.text("duel", m["who"].str, m["ti"].str, "")!!, "duel:$id") }; return }
        if ((a == "no" || a == "go") && invite?.id == id) invite = null
        val d = duel ?: return; if (d.id != id) return
        when (a) { "go" -> begin(id, m["in"].numOrNull?.toLong() ?: 4000); "no" -> over(m["why"].str.ifEmpty { "later" }); "score" -> duel = d.copy(them = m["s"].int); "done" -> duel = d.copy(them = m["s"].int, themDone = true) }
    }
    suspend fun waiting(): List<JsonObject> = runCatching { API.obj("/api/duel")["duels"].list.map { it.obj }.filter { !it["mine"].yes && it["state"].int == 0 } }.getOrDefault(emptyList())
    fun look() = go { var n = 0; while ((!P.signedIn || P.songs.isEmpty()) && n++ < 60) delay(250); if (duel != null) return@go; val r = waiting().firstOrNull() ?: run { P.say("That duel is over"); return@go }; invite = Invite(r["id"].str, r["with"].str, r["title"].str, r["artist"].str, find(r["title"].str, r["artist"].str)) }
    suspend fun ask(friend: Int, who: String, s: Song): String? { if (duel != null) return "One duel at a time"
        return try { val o = API.obj("/api/duel", jo("to" to friend, "title" to s.title, "artist" to s.artist)); val id = o["id"].strOrNull ?: return "Something went wrong"; sent = -1; duel = Duel(id, who, s); watch(); null } catch (c: CancellationException) { throw c } catch (e: Throwable) { e.said() } }
    fun answer(i: Invite, yes: Boolean) {
        invite = null; val s = i.song ?: find(i.title, i.artist); if (!yes || s == null) { tell(i.id, "no", jo("why" to if (s == null) "song" else "later")); return }
        if (Together.id != null) { tell(i.id, "no", jo("why" to "later")); P.say("Leave the listening session first."); return }
        sent = -1; duel = Duel(i.id, i.who, s); go { try { API.call("/api/duel/${i.id}/accept", jo()); begin(i.id, 4000); watch() } catch (c: CancellationException) { throw c } catch (e: Throwable) { duel = null; P.say(e.said()) } }
    }
    private fun tell(id: String, a: String, b: JsonObject) = go { runCatching { API.call("/api/duel/$id/$a", b) } }
    private fun begin(id: String, wait: Long) { val d = duel ?: return; if (d.id != id || d.state != 0) return; duel = d.copy(state = 1, startAt = SystemClock.elapsedRealtime() + wait); if (P.game == null) P.game = GameOpen(d.song, JsonObject(emptyMap())) }
    private fun watch() { watch?.cancel(); watch = main.launch { while (isActive) { delay(4000); val d = duel ?: return@launch; if (d.state == 1 || (d.state == 2 && (d.themDone || d.themLeft))) continue
        val r = runCatching { API.obj("/api/duel/" + d.id) }.getOrNull() ?: continue; val x = duel ?: return@launch; if (x.id != d.id) continue; val st = r["state"].int
        if (d.state == 0 && st == 1) begin(d.id, 1500) else if (d.state == 0 && st == 3) over("later") else if (d.state == 2 && r["them"].numOrNull != null) duel = x.copy(them = r["them"].int, themDone = true) else if (d.state == 2 && SystemClock.elapsedRealtime() - doneAt > 90000) duel = x.copy(themLeft = true) } } }
    private fun over(why: String) { val d = duel ?: return; if (d.state != 0) { if (!d.themDone) duel = d.copy(themLeft = true); return }; duel = null; watch?.cancel(); P.say(when (why) { "song" -> "@${d.who} doesn't have that song"; "left" -> "@${d.who} left the duel"; else -> "@${d.who} can't right now" }) }
    fun points(s: Int, combo: Int, part: Int) { val d = duel ?: return; if (d.state != 1) return; duel = d.copy(me = s); if (s == sent) return; sent = s; tell(d.id, "score", jo("s" to s, "c" to combo, "p" to part)) }
    fun finished(s: Int) { val d = duel ?: return; if (d.state != 1) return; duel = d.copy(me = s, state = 2); doneAt = SystemClock.elapsedRealtime()
        go { val r = runCatching { API.obj("/api/duel/${d.id}/done", jo("s" to s)) }.getOrNull() ?: return@go; val x = duel ?: return@go; if (x.id == d.id && r["them"].numOrNull != null) duel = x.copy(them = r["them"].int, themDone = true) } }
    fun left() { val d = duel ?: return; watch?.cancel(); duel = null; if (d.state != 2) tell(d.id, "no", jo("why" to if (d.state == 1) "left" else "later")) }
}
