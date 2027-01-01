package com.cukees.brew

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.*

/** Playlists that fill themselves, worked out on this phone from your likes and plays. */
object Mixes {
    fun cards(): List<Card> {
        if (P.songs.size < 8) return emptyList(); val l = P.mains(P.songs); val month = now() - 30 * 86_400_000.0
        fun c(id: String, n: String, t: List<Song>) = if (t.size < 4) null else Card("auto:$id", n, count(minOf(50, t.size), "song"), t.take(50))
        fun n(s: Song) = P.plays[s.id] ?: 0
        fun at(s: Song) = P.recent[s.id] ?: 0.0
        return listOfNotNull(c("top", "Most played", l.filter { n(it) > 1 }.sortedWith(compareByDescending<Song> { n(it) }.thenByDescending { at(it) })),
            c("forgotten", "Forgotten favourites", l.filter { (it.id in P.likes || n(it) >= 5) && at(it) < month }.sortedBy { at(it) }),
            c("new", "Recently added", l.sortedByDescending { it.addedAt ?: 0.0 }), c("never", "Not played yet", l.filter { n(it) == 0 }))
    }
}

/** One rule of a smart playlist. The same kinds and names as on the iPhone */
@Serializable data class Rule(val kind: String = "artist", val text: String = "", val n: Int = 0) {
    val words get() = kind in listOf("artist", "title", "album", "genre"); val number get() = kind in listOf("since", "until", "played", "rarely", "lately", "away", "fresh")
    val usual get() = when (kind) { "since" -> 2020; "until" -> 2010; "played" -> 5; "rarely" -> 1; "lately" -> 7; else -> 30 }
    companion object { val names = linkedMapOf("artist" to "Artist is", "title" to "Title has", "album" to "Album has", "genre" to "Genre has", "since" to "From the year", "until" to "Up to the year", "played" to "Played at least", "rarely" to "Played at most",
        "lately" to "Heard in the last days", "away" to "Not heard for days", "fresh" to "Added in the last days", "liked" to "Is liked", "unliked" to "Isn't liked", "lyrics" to "Has lyrics") }
}
@Serializable data class SmartList(val id: String = java.util.UUID.randomUUID().toString(), val name: String = "", val every: Boolean = true, val rules: List<Rule> = listOf(Rule()), val order: String = "newest", val most: Int = 100) {
    class Facts(val plays: Int = 0, val last: Double = 0.0, val liked: Boolean = false)
    val said get() = rules.filter { !it.words || Song.key(it.text).isNotEmpty() }
    fun fits(s: Song, f: Facts, now: Double): Boolean { val l = said; if (l.isEmpty()) return false
        fun ok(r: Rule): Boolean { val days = r.n * 86_400_000.0; val asked = r.text.split(",").map { Song.key(it) }.filter { it.isNotEmpty() }; fun has(v: String?): Boolean { val k = Song.key(v ?: ""); return asked.any { k.contains(it) } }
            val y = (s.m.year ?: "").take(4).toIntOrNull() ?: 0
            return when (r.kind) { "artist" -> { val names = (Song.all(s.artist).map { Song.key(it) } + Song.key(s.artist)).toSet(); asked.any { q -> q in names || q.length > 3 && names.any { it.contains(q) } } }
                "title" -> has(s.title); "album" -> has(s.m.album); "genre" -> has(s.m.genre); "since" -> y > 0 && y >= r.n; "until" -> y > 0 && y <= r.n; "played" -> f.plays >= r.n; "rarely" -> f.plays <= r.n
                "lately" -> f.last > now - days; "away" -> f.last <= now - days; "fresh" -> (s.addedAt ?: 0.0) > now - days; "liked" -> f.liked; "unliked" -> !f.liked; "lyrics" -> s.hasLyrics; else -> false } }
        return if (every) l.all { ok(it) } else l.any { ok(it) } }
    fun fill(songs: List<Song>, now: Double, facts: (Song) -> Facts): List<Song> { val got = songs.map { it to facts(it) }.filter { fits(it.first, it.second, now) }
        val l = when (order) { "most" -> got.sortedWith(compareByDescending<Pair<Song, Facts>> { it.second.plays }.thenByDescending { it.second.last }); "least" -> got.sortedWith(compareBy({ it.second.plays }, { it.second.last })); "recent" -> got.sortedByDescending { it.second.last }; "title" -> got.sortedWith { a, b -> natural(a.first.title, b.first.title) }
            "random" -> { val day = (now / 86_400_000).toLong(); got.sortedBy { x -> x.first.id.encodeToByteArray().fold(-3750763034362895579L xor day) { h, b -> (h xor (b.toLong() and 255)) * 1099511628211L } xor Long.MIN_VALUE } }; else -> got.sortedByDescending { it.first.addedAt ?: 0.0 } }.map { it.first }
        return if (most <= 0) l else l.take(most) }
    companion object { val orders = linkedMapOf("newest" to "Newest first", "most" to "Most played first", "least" to "Least played first", "recent" to "Last heard first", "title" to "A–Z", "random" to "New mix every day") }
}
/** the rules stay on this phone, per account */
object Smart {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    var lists by mutableStateOf<List<SmartList>>(emptyList()); private set
    private var account = Int.MIN_VALUE; private val made = HashMap<String, Triple<Int, SmartList, List<Song>>>(); private var at = 0L
    fun open(id: Int?) { val i = id ?: -1; if (i == account) return; account = i; made.clear(); lists = runCatching { json.decodeFromString(ListSerializer(SmartList.serializer()), Prefs.str("brewSmart.$i", "[]")) }.getOrDefault(emptyList()) }
    private fun keep() = Prefs.put("brewSmart.$account", json.encodeToString(ListSerializer(SmartList.serializer()), lists))
    fun save(l: SmartList) { lists = if (lists.any { it.id == l.id }) lists.map { if (it.id == l.id) l else it } else lists + l; keep() }
    fun drop(id: String) { val i = id.removePrefix("smart:"); lists = lists.filter { it.id != i }; keep() }
    fun filled(l: SmartList) = l.fill(P.songs, now()) { SmartList.Facts(P.plays[it.id] ?: 0, P.recent[it.id] ?: 0.0, it.id in P.likes) }
    fun cards(): List<Card> { if (lists.isEmpty()) return emptyList(); val k = java.util.Objects.hash(P.songs.size, P.likes.size, P.recent.size, P.plays.values.sum(), now().toLong() / 30000)
        return lists.map { l -> val t = made[l.id]?.takeIf { it.first == k && it.second == l }?.third ?: filled(l).also { made[l.id] = Triple(k, l, it) }; Card("smart:" + l.id, l.name, "Fills itself · " + count(t.size, "song"), t) } }
}
@Composable fun Choose(now: String, all: Map<String, String>, m: Modifier = Modifier, go: (String) -> Unit) { var on by remember { mutableStateOf(false) }; Box(m) { Row(Modifier.heightIn(min = 40.dp).tap(all[now]) { on = true }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { T(all[now] ?: now, 15, B, rose); Ic(Icons.Rounded.UnfoldMore, 18, rose) }; Menu(on, { on = false }) { all.forEach { (k, v) -> MenuItem(v, if (k == now) Icons.Rounded.Check else null) { on = false; go(k) } } } } }
@Composable fun SmallSong(s: Song, trail: @Composable () -> Unit = {}) = Row(Modifier.fillMaxWidth().heightIn(min = 54.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Cover(s, Modifier.size(44.dp)); Column(Modifier.weight(1f)) { T(s.title, 15, B, lines = 1); T(s.artist, 13, W, latte, lines = 1) }; trail() }
@Composable fun SmartPage(list: SmartList?, close: () -> Unit) {
    var l by remember { mutableStateOf(list ?: SmartList()) }; val songs = remember(l, P.songs, P.plays) { Smart.filled(l) }; fun set(i: Int, r: Rule) { l = l.copy(rules = l.rules.toMutableList().also { it[i] = r }) }
    Full("Smart playlist", close, "Save", l.name.isNotBlank() && l.said.isNotEmpty(), { val x = l.copy(name = l.name.trim().take(120)); Smart.save(x); Haptics.success(); close(); if (list == null) Nav.open("smart:" + x.id) }) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(18.dp), Arrangement.spacedBy(14.dp)) { Field(l.name, { l = l.copy(name = it) }, "Playlist name", size = 18, tag = "smart-name")
            if (l.rules.size > 1) Panel { Row(verticalAlignment = Alignment.CenterVertically) { T("Songs must fit", 15, B, m = Modifier.weight(1f)); Choose(if (l.every) "every" else "one", mapOf("every" to "every rule", "one" to "one of the rules")) { l = l.copy(every = it == "every") } } }
            l.rules.forEachIndexed { i, r -> Panel(space = 6) { Row(verticalAlignment = Alignment.CenterVertically) { Choose(r.kind, Rule.names, Modifier.weight(1f)) { k -> set(i, r.copy(kind = k).let { it.copy(n = if (it.number) it.usual else 0) }) }; if (l.rules.size > 1) IconBtn("Remove rule", { l = l.copy(rules = l.rules.filterIndexed { n, _ -> n != i }) }) { Ic(Icons.Rounded.RemoveCircle, 22, faded) } }
                if (r.words) Field(r.text, { set(i, r.copy(text = it)) }, "Several with a comma", tag = "smart-words"); if (r.number) Row(verticalAlignment = Alignment.CenterVertically) { IconBtn("Less", { set(i, r.copy(n = maxOf(0, r.n - 1))) }) { Ic(Icons.Rounded.RemoveCircleOutline, 24, rose) }; Field(r.n.toString(), { t -> set(i, r.copy(n = t.filter { it.isDigit() }.take(4).toIntOrNull() ?: 0)) }, "Number", Modifier.width(100.dp), type = KeyboardType.Number); IconBtn("More", { set(i, r.copy(n = minOf(9999, r.n + 1))) }) { Ic(Icons.Rounded.AddCircleOutline, 24, rose) } } } }
            SoftPill("Add a rule", { l = l.copy(rules = l.rules + Rule()) }, icon = Icons.Rounded.Add)
            Panel(space = 2) { Row(verticalAlignment = Alignment.CenterVertically) { T("Order", 15, B, m = Modifier.weight(1f)); Choose(l.order, SmartList.orders) { l = l.copy(order = it) } }; Row(verticalAlignment = Alignment.CenterVertically) { T("At most", 15, B, m = Modifier.weight(1f)); Choose(l.most.toString(), linkedMapOf("25" to "25 songs", "50" to "50 songs", "100" to "100 songs", "250" to "250 songs", "0" to "All that fit")) { l = l.copy(most = it.toInt()) } } }
            T(count(songs.size, "song"), 17, X, pale); if (songs.isEmpty()) Note("No song fits yet."); songs.take(6).forEach { SmallSong(it) } } }
}

/** a playlist somebody wrote down: M3U, a CSV (like the ones made from Spotify), or lines "Artist - Title" */
object ListText {
    data class Row(val title: String, val artist: String)
    private val audio = setOf("mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "aiff", "aif", "wma")
    fun parse(raw: String): List<Row> { val text = raw.replace("\uFEFF", "").replace("\r\n", "\n").replace('\r', '\n'); val lines = text.split("\n").map { it.trim() }.filter { it.isNotEmpty() }; val first = lines.firstOrNull() ?: return emptyList(); table(text, first)?.let { return it }
        val out = ArrayList<Row>(); var said: Row? = null
        for (l in lines) { if (l.uppercase().startsWith("#EXTINF")) { said = if (',' in l) pair(l.substringAfter(',')) else null; continue }; if (l.startsWith("#")) continue; val s = said; if (s != null) { said = null; if (s.title.isNotEmpty()) { out.add(s); continue } }
            if (l.substringAfterLast('.', "").lowercase() in audio) { val n = l.replace('\\', '/').substringAfterLast('/'); out.add(pair((if ('%' in n) Uri.decode(n) else n).substringBeforeLast('.'))) } else if ("://" !in l) out.add(pair(l)) }
        return out.filter { it.title.isNotEmpty() }.take(5000) }
    fun pair(l: String): Row { val s = l.replace(Regex("^\\s*\\d{1,3}\\s*[.)\\-–]\\s+"), "").trim(); for (d in listOf(" - ", " – ", " — ", "\t")) { val i = s.indexOf(d); if (i >= 0) return Row(s.substring(i + d.length).trim(), s.substring(0, i).trim()) }; return Row(s, "") }
    private fun table(text: String, first: String): List<Row>? { val sep = listOf(',', ';', '\t').maxByOrNull { c -> first.count { it == c } }!!; if (sep !in first) return null; val rows = cells(text, sep); val head = rows.firstOrNull()?.map { Song.key(it) } ?: return null
        val t = head.indexOfFirst { it in listOf("trackname", "title", "song", "name", "track", "songname", "titel") }; if (t < 0) return null; val a = head.indexOfFirst { it in listOf("artistnames", "artistname", "artist", "artists", "trackartist", "kunstler", "interpret") }
        return rows.drop(1).mapNotNull { r -> r.getOrNull(t)?.trim()?.takeIf { it.isNotEmpty() }?.let { Row(it, r.getOrNull(a)?.trim() ?: "") } }.take(5000) }
    private fun cells(x: String, sep: Char): List<List<String>> { val rows = ArrayList<List<String>>(); var row = ArrayList<String>(); val c = StringBuilder(); var q = false; var i = 0; fun cell() { row.add(c.toString()); c.clear() }
        while (i < x.length) { val h = x[i]; if (q) { if (h == '"') { if (x.getOrNull(i + 1) == '"') { c.append('"'); i++ } else q = false } else c.append(h) } else if (h == '"') q = true else if (h == sep) cell() else if (h == '\n') { cell(); rows.add(row); row = ArrayList() } else c.append(h); i++ }
        if (c.isNotEmpty() || row.isNotEmpty()) { cell(); rows.add(row) }; return rows.filter { r -> r.any { it.isNotEmpty() } } }
    fun match(rows: List<Row>, songs: List<Song>): Pair<List<String>, List<Row>> { val full = HashMap<String, String>(); val base = HashMap<String, String>(); val byTitle = HashMap<String, ArrayList<String>>()
        fun who(a: String) = (Song.all(a).map { Song.key(it) } + Song.key(a)).distinct()
        for (s in songs) { val t = Song.key(s.title); val b = Song.key(Song.baseTitle(s.title)); for (a in who(s.artist)) { full.putIfAbsent("$a|$t", s.id); base.putIfAbsent("$a|$b", s.id) }; byTitle.getOrPut(t) { ArrayList() }.add(s.id) }
        fun look(t: String, a: String): String? { val k = Song.key(t); val b = Song.key(Song.baseTitle(t.replace(Regex("\\s+-\\s+.*$"), ""))); return who(a).firstNotNullOfOrNull { full["$it|$k"] } ?: who(a).firstNotNullOfOrNull { base["$it|$b"] } }
        val ids = LinkedHashSet<String>(); val miss = ArrayList<Row>(); for (r in rows) { val id = if (r.artist.isEmpty()) byTitle[Song.key(r.title)]?.singleOrNull() else look(r.title, r.artist) ?: look(r.artist, r.title); if (id != null) ids.add(id) else miss.add(r) }; return ids.toList() to miss }
}
@Composable fun ImportPage(close: () -> Unit) {
    var name by remember { mutableStateOf("") }; var text by remember { mutableStateOf("") }; var note by remember { mutableStateOf("") }; var rows by remember { mutableStateOf<List<ListText.Row>>(emptyList()) }; var ids by remember { mutableStateOf<List<String>>(emptyList()) }; var miss by remember { mutableStateOf<List<ListText.Row>>(emptyList()) }; var all by remember { mutableStateOf(false) }; var busy by remember { mutableStateOf(false) }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { u -> if (u != null) go { val b = withContext(IO) { runCatching { app.contentResolver.openInputStream(u)!!.use { it.readBytes() } }.getOrNull() }; if (b == null || b.size > 5_000_000) note = "Brew can't read this file." else { if (name.isEmpty()) name = MyMusic.nameOf(u).substringBeforeLast('.'); val t = b.decodeToString(); text = if ('\uFFFD' in t) String(b, Charsets.ISO_8859_1) else t } } }
    LaunchedEffect(text) { delay(350); if (text.isBlank()) { rows = emptyList(); ids = emptyList(); miss = emptyList(); return@LaunchedEffect }; val songs = P.songs; val f = withContext(Dispatchers.Default) { val r = ListText.parse(text); r to ListText.match(r, songs) }; rows = f.first; ids = f.second.first; miss = f.second.second; note = if (rows.isEmpty()) "No songs in there. Try lines like Artist - Title." else "" }
    Full("Playlist from a file", close, "Create", ids.isNotEmpty() && !busy, { busy = true; go { val m = P.createPlaylist(name.trim().ifEmpty { "Imported playlist" }, ids); busy = false; if (m != null) { P.say("Playlist “${m.name}” made"); close(); Nav.open("mix:" + m.id) } } }) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(18.dp), Arrangement.spacedBy(14.dp)) { Note("Brew finds the songs you already have and makes a playlist of them. It takes M3U, CSV and text files, or paste the lines here."); Pill("Choose a file", { pick.launch(arrayOf("text/*", "audio/x-mpegurl", "audio/mpegurl", "application/vnd.apple.mpegurl", "application/octet-stream", "application/vnd.ms-excel")) }, Modifier.fillMaxWidth(), icon = Icons.Rounded.NoteAdd, h = 50)
            androidx.compose.foundation.text.BasicTextField(text, { text = it }, Modifier.fillMaxWidth().heightIn(min = 130.dp, max = 260.dp).clip(RoundedCornerShape(14.dp)).background(mocha).padding(14.dp).testTag("import-text"), textStyle = font(15, W, cream), cursorBrush = SolidColor(rose), decorationBox = { f -> if (text.isEmpty()) T("Artist - Title\nArtist - Title", 15, W, faded); f() })
            if (note.isNotEmpty()) T(note, 14, B, pale); if (rows.isNotEmpty()) { T("${ids.size} of ${rows.size} songs found", 20, X); Field(name, { name = it }, "Playlist name"); ids.take(5).forEach { id -> P.catalog.lookup[id]?.let { SmallSong(it) } }
                if (miss.isNotEmpty()) { Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).tap { all = !all }, verticalAlignment = Alignment.CenterVertically) { T("${miss.size} you don't have", 15, B, latte, Modifier.weight(1f)); Ic(if (all) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, 22, latte) }; if (all) miss.take(200).forEach { r -> T(if (r.artist.isEmpty()) r.title else r.artist + " – " + r.title, 14, W, latte, lines = 1) } } } } }
}

/** drag a list into your own order */
class OrderJob(val title: String, val rows: List<Triple<String, String, Song?>>, val done: (List<String>) -> Unit)
@Composable fun OrderPage(job: OrderJob?, close: () -> Unit) { if (job == null) { LaunchedEffect(Unit) { close() }; return }; var l by remember { mutableStateOf(job.rows) }; val st = rememberLazyListState(); val drag = rememberDrag(st) { a, b -> if (a in l.indices && b in l.indices) l = l.toMutableList().also { it.add(b, it.removeAt(a)) } }
    Full(job.title, close, "Save", go = { job.done(l.map { it.first }); Haptics.success(); close() }) { Note2("Hold the lines at the right and drag."); LazyColumn(Modifier.weight(1f).fillMaxWidth(), st, PaddingValues(horizontal = 16.dp, vertical = 8.dp)) { itemsIndexed(l, key = { _, r -> r.first }) { i, r -> DragItem(drag, i, r.first) { h -> Row(Modifier.fillMaxWidth().height(60.dp).background(roast), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Cover(r.third, Modifier.size(46.dp)); T(r.second, 15.5, B, m = Modifier.weight(1f), lines = 1); Box(h.size(48.dp).testTag("grip"), Alignment.Center) { Ic(Icons.Rounded.DragHandle, 24, latte) } } } } } } }
@Composable fun Note2(t: String) = Box(Modifier.padding(horizontal = 18.dp, vertical = 4.dp)) { Note(t) }
