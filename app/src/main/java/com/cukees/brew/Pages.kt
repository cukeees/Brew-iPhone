package com.cukees.brew

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.serialization.json.JsonObject
import kotlin.math.roundToInt

fun playlists(): List<Card> = listOf(P.liked.let { Card("liked", "Liked Songs", count(it.size, "song"), it) }) + P.mixCards + Smart.cards()
fun recents(n: Int = 20): List<Song> = P.recent.entries.sortedByDescending { it.value }.asSequence().mapNotNull { P.catalog.lookup[it.key] }.take(n).toList()

// ---------------------------------------------------------------- rows
@Composable fun SongRow(s: Song, active: Boolean, m: Modifier = Modifier, detail: String? = null, number: Int? = null, trail: @Composable RowScope.() -> Unit = {}, hold: (() -> Unit)? = null, go: () -> Unit) {
    Row(m.fillMaxWidth().height(62.dp).clip(RoundedCornerShape(10.dp)).background(rose.copy(if (active) 0.12f else 0f)).tap(s.title, hold = hold, go = go).padding(start = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (number != null) T("$number", 14, W, if (active) rose else latte, Modifier.width(28.dp), align = TextAlign.Center)
        Cover(s, Modifier.size(48.dp)); Column(Modifier.weight(1f).padding(start = 12.dp, end = 4.dp), Arrangement.spacedBy(3.dp)) { SongTitle(s, active = active); Tags(s, detail) }
        if (active) Box(Modifier.padding(end = 12.dp)) { Meter(P.playing) }; trail()
    }
}
/** swipe a song to the right to queue it */
@Composable fun Swipe(s: Song, label: String = "Queue", dir: Int = 1, act: () -> Unit, content: @Composable () -> Unit) {
    var x by remember { mutableFloatStateOf(0f) }; val a by animateFloatAsState(x, if (x == 0f) spring(0.75f, 500f) else snap(), label = "swipe"); val line = 190f; val armed = kotlin.math.abs(x) >= line
    LaunchedEffect(armed) { if (armed) Haptics.tap() }
    Box(Modifier.pointerInput(s.id, dir) { detectHorizontalDragGestures(onDragEnd = { if (kotlin.math.abs(x) >= line) act(); x = 0f }, onDragCancel = { x = 0f }) { c, d -> val n = x + d * 0.85f; x = if (dir > 0) n.coerceIn(0f, 300f) else n.coerceIn(-300f, 0f); if (x != 0f) c.consume() } }) {
        if (kotlin.math.abs(a) > 6) Box(Modifier.align(if (dir > 0) Alignment.CenterStart else Alignment.CenterEnd).padding(horizontal = 8.dp).graphicsLayer { alpha = (kotlin.math.abs(a) / 90f).coerceIn(0f, 1f) }.clip(CircleShape).background(if (armed) rose else rose.copy(0.16f)).padding(horizontal = 12.dp, vertical = 7.dp)) { T(label, 13, X, if (armed) ink else pale) }
        Box(Modifier.offset { IntOffset(a.roundToInt(), 0) }) { content() } }
}
fun LazyListScope.songRows(l: List<Song>, label: String, key: String, mix: String? = null, numbered: Boolean = false, limit: Int? = null, open: MutableState<Set<String>>? = null, all: MutableState<Boolean>? = null) {
    val groups = if (S.versions) P.catalog.grouped(l, P.plays, P.mainVersions) else l.map { Group(it.id, it, listOf(it)) }; val mains = groups.map { it.main }; val cut = limit != null && all?.value != true && groups.size > limit + 2; val shown = if (cut) groups.take(limit!!) else groups
    if (Pick.list == label) item("$key-pick") { T(if (Pick.ids.size == groups.size) "Select none" else "Select all", 14, X, rose, Modifier.tap { Pick.ids = if (Pick.ids.size == groups.size) emptySet() else groups.map { it.main.id }.toSet() }.padding(vertical = 10.dp)) }
    itemsIndexed(shown, key = { i, g -> "$key-${g.key}-${g.main.id}-$i" }, contentType = { _, _ -> "song" }) { i, g ->
        val s = g.main; val opened = open?.value?.contains(g.key) == true; val here = P.source == label && (P.current?.id == s.id || (!opened && g.members.any { it.id == P.current?.id })); val picking = Pick.list == label; val on = s.id in Pick.ids
        Column { Swipe(s, act = { P.append(s) }) { SongRow(s, here, Modifier.testTag("song-$i"), number = if (numbered) s.m.track ?: (i + 1) else null, hold = { if (picking) Pick.flip(s.id) else P.sheet = Sheet.SongMenu(s, mix, label) }, trail = {
            if (g.members.size > 1 && open != null) Row(Modifier.height(44.dp).tap(if (opened) "Hide versions" else "Show versions") { Haptics.tick(); open.value = if (opened) open.value - g.key else open.value + g.key }.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) { Row(Modifier.clip(CircleShape).background(if (opened) rose else rose.copy(0.16f)).padding(horizontal = 7.dp, vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) { T("${g.members.size}", 11, X, if (opened) ink else pale); Ic(Icons.Rounded.ExpandMore, 14, if (opened) ink else pale, Modifier.rotate(if (opened) 180f else 0f)) } }
            if (s.id in P.likes) Glyph("heartFill", 15, rose)
            if (picking) Box(Modifier.size(44.dp), Alignment.Center) { Ic(if (on) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked, 24, if (on) rose else faded) } else IconBtn("More for " + s.title, { P.sheet = Sheet.SongMenu(s, mix, label) }) { Glyph("more", 20, faded) }
        }) { if (picking) Pick.flip(s.id) else P.begin(mains, i, label) } }
            AnimatedVisibility(opened) { Column { g.members.forEach { v -> val h = P.source == label && P.current?.id == v.id; Row(Modifier.fillMaxWidth().height(52.dp).background(rose.copy(if (h) 0.12f else 0.04f)).tap(v.title, hold = { P.sheet = Sheet.SongMenu(v, mix, label) }) { P.begin(mains.toMutableList().also { it[i] = v }, i, label) }.padding(start = 54.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(v.versionLabel, 15, B, if (h) rose else cream, lines = 1); Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) { if (v.id == s.id) T("MAIN", 9, X, ink, Modifier.background(rose, RoundedCornerShape(3.dp)).padding(horizontal = 5.dp, vertical = 1.dp)); T(v.title, 12.5, W, latte, lines = 1) } }; if (h) Meter(P.playing); IconBtn("More for " + v.title, { P.sheet = Sheet.SongMenu(v, mix, label) }) { Glyph("more", 20, faded) } } } } } }
    }
    if (cut) item("$key-all") { Box(Modifier.fillMaxWidth().padding(top = 10.dp), Alignment.Center) { SoftPill("Show all ${groups.size} songs", { all?.value = true }) } }
}
@Composable fun Tile(c: Song?, name: String, sub: String, m: Modifier = Modifier, round: Boolean = false, liked: Boolean = false, hold: (() -> Unit)? = null, go: () -> Unit) = Column(m.tap(name, hold = hold, go = go)) { Cover(c, Modifier.fillMaxWidth().shadow(8.dp, if (round) CircleShape else RoundedCornerShape(10.dp)), radius = if (round) 400 else 10, liked = liked); T(name, 14, B, m = Modifier.padding(top = 8.dp), lines = 1); T(sub, 12.5, FontWeightN, latte, lines = 1) }
@Composable fun CardShelf(l: List<Card>) = LazyRow(Modifier.layoutWide(), contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) { items(l, key = { it.id }) { c -> Tile(c.faceSong, c.name, c.subtitle, Modifier.width(138.dp), c.round) { Nav.open(c.id) } } }
/** shelves go to the edge of the screen */
fun Modifier.layoutWide() = this.layout { m, c -> val w = c.maxWidth + 32.dp.roundToPx(); val p = m.measure(c.copy(minWidth = w, maxWidth = w)); layout(c.maxWidth, p.height) { p.place(-16.dp.roundToPx(), 0) } }

// ---------------------------------------------------------------- home
@Composable fun HomePage() {
    val h = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY); val hello = (if (h < 5) "up late" else if (h < 12) "morning" else if (h < 18) "afternoon" else "evening") + ", " + P.name
    val open = remember { mutableStateOf(emptySet<String>()) }; val rec = remember(P.recent, P.catalog) { recents() }; val auto = remember(P.songs, P.plays.size, P.likes.size) { Mixes.cards() }
    val albums = remember(P.recent, P.catalog) { P.catalog.albums.mapNotNull { a -> a.tracks.mapNotNull { P.recent[it.id] }.maxOrNull()?.let { a to it } }.sortedByDescending { it.second }.map { it.first }.ifEmpty { P.catalog.albums } }
    val artists = remember(P.plays, P.catalog) { P.catalog.artists.map { it to it.tracks.sumOf { t -> P.plays[t.id] ?: 0 } }.sortedWith(compareByDescending<Pair<Card, Int>> { it.second }.thenByDescending { it.first.tracks.size }).take(14).map { it.first } }
    Page(hello) {
        item { Offline("Friends, sync and streaming wait.") ; Relayed(); Handed() }
        recapYear()?.let { y -> item("wrapped") { Wrapped(y) } }
        if (!P.sample && !P.guest && !P.visitor && P.songs.isNotEmpty()) item("short") { Row(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(8.dp)) { Shortcut(Icons.Rounded.BarChart, "Charts", "Your top songs", Modifier.weight(1f)) { Nav.category = "Charts"; Nav.go("Library") }; Shortcut(Icons.Rounded.AutoAwesome, "Brew Recap", "Your month and year", Modifier.weight(1f)) { Nav.full("Recap") } } }
        if (P.songs.isEmpty()) item("empty") { if (P.own) MusicPanel(true) else BearEmpty("Nothing brewing yet", "Add songs in Brew on the web or your computer, then pull down here.") }
        else {
            if (P.own && !S.startHidden) item("start") { GetStarted() }
            item("quick") { val q = (playlists().take(4) + albums).take(8); Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { q.chunked(if (wide) 4 else 2).forEach { r -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { r.forEach { c -> Row(Modifier.weight(1f).height(58.dp).clip(RoundedCornerShape(10.dp)).background(mocha).tap(c.name) { Nav.open(c.id) }, verticalAlignment = Alignment.CenterVertically) { Cover(c.faceSong, Modifier.size(58.dp), radius = 0, liked = c.id == "liked"); T(c.name, 13.5, B, m = Modifier.padding(horizontal = 10.dp), lines = 2) } }; repeat((if (wide) 4 else 2) - r.size) { Spacer(Modifier.weight(1f)) } } } } }
            if (auto.isNotEmpty()) item("auto") { Section("Made for you"); CardShelf(auto) }
            if (rec.isNotEmpty()) item("rec") { Section("Jump back in"); LazyRow(Modifier.layoutWide(), contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) { itemsIndexed(rec.take(12), key = { _, s -> s.id }) { i, s -> Tile(s, s.title, s.artist, Modifier.width(138.dp), hold = { P.sheet = Sheet.SongMenu(s) }) { P.begin(rec, i, "Recently played") } } } }
            if (P.songs.size >= 4 && !P.guest && !P.visitor) item("guess") { Spacer(Modifier.height(22.dp)); Shortcut(Icons.Rounded.QuestionMark, "Guess the song", "One second of your own music", Modifier.fillMaxWidth(), true) { Nav.full("Guess") } }
            item("new") { NewReleases(artists.map { it.name }) }
            item("red") { Rediscover() }
            item("nh") { Section("New in Brew") }; songRows(P.songs.sortedByDescending { it.addedAt ?: 0.0 }.take(8), "New in Brew", "new", open = open)
            if (P.catalog.albums.isNotEmpty()) item("alb") { Section("Albums", { Nav.category = "Albums"; Nav.go("Library") }); CardShelf(P.catalog.albums.take(14)) }
            if (artists.isNotEmpty()) item("art") { Section("Artists", { Nav.category = "Artists"; Nav.go("Library") }); CardShelf(artists) }
        }
    }
}
@Composable fun Shortcut(i: androidx.compose.ui.graphics.vector.ImageVector, t: String, x: String, m: Modifier, play: Boolean = false, go: () -> Unit) = Row(m.clip(RoundedCornerShape(if (play) 18.dp else 10.dp)).background(mocha).tap(t) { Haptics.tap(); go() }.padding(if (play) 14.dp else 10.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) { Box(Modifier.size(if (play) 48.dp else 38.dp).clip(RoundedCornerShape(if (play) 15.dp else 11.dp)).background(if (play) rose else rose.copy(0.16f)), Alignment.Center) { Ic(i, if (play) 24 else 20, if (play) ink else rose) }; Column(Modifier.weight(1f)) { T(t, if (play) 17 else 14, X, lines = 1); T(x, if (play) 13 else 12, W, latte, lines = 1) }; if (play) Glyph("play", 20, rose) }
@Composable private fun Relayed() { val x = Relay.other ?: return; val l = remember(x, P.songs) { Relay.match(x) }; val s = l.firstOrNull()
    Column(Modifier.fillMaxWidth().padding(bottom = 14.dp).clip(RoundedCornerShape(18.dp)).background(Brush.linearGradient(listOf(rose.copy(0.25f), mocha))).padding(12.dp), Arrangement.spacedBy(10.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { Cover(s, Modifier.size(54.dp), radius = 10); Column(Modifier.weight(1f)) { T((if (x.playing) "PLAYING ON " else "PAUSED ON ") + (x.source ?: "another device").uppercase(), 11, B, rose, lines = 1); T(s?.title ?: "Add this song to continue", 16, X, lines = 1); T(listOfNotNull(s?.artist, clock(x.position), if (l.size > 1) "${l.size - 1} up next" else null).joinToString(" · "), 12.5, W, latte, lines = 1) } }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Pill("Continue here", { Relay.take(x.rev) }, enabled = s != null, h = 38) }; Relay.problem?.let { Note(it) } } }
@Composable private fun Handed() { val own = androidx.lifecycle.compose.LocalLifecycleOwner.current; LaunchedEffect(P.playing, P.signedIn) { own.lifecycle.repeatOnLifecycle(androidx.lifecycle.Lifecycle.State.STARTED) { while (true) { Handoff.check(); delay(if (P.playing) 60_000 else 15_000) } } }
    if (Relay.other != null) return; val x = Handoff.now ?: return; val s = P.catalog.lookup[x.id] ?: return
    Row(Modifier.fillMaxWidth().padding(bottom = 14.dp).clip(RoundedCornerShape(18.dp)).background(Brush.linearGradient(listOf(rose.copy(0.25f), mocha))).padding(12.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Cover(s, Modifier.size(54.dp), radius = 10); Column(Modifier.weight(1f)) { T((if (x.paused) "PAUSED ON " else "PLAYING ON ") + if (x.phone) "ANOTHER PHONE" else "YOUR PC", 11, B, rose, lines = 1); T(s.title, 16, X, lines = 1); T(s.artist, 12.5, W, latte, lines = 1) }
        Pill("Continue", { Handoff.take() }, h = 38); IconBtn("Not now", { Handoff.dismiss() }, size = 34) { Ic(Icons.Rounded.Close, 17, latte) } } }
@Composable private fun GetStarted() { val seen = S.startSeen.split(","); fun saw(k: String) { S.startSeen = (seen + k).distinct().joinToString(",") }
    val steps = listOf(Triple("like", "Like a song", P.likes.isNotEmpty()), Triple("playlist", "Make a playlist", P.mixes.isNotEmpty()), Triple("lyrics", "See lyrics word by word", "lyrics" in seen), Triple("friends", "Add a friend", "friends" in seen), Triple("look", "Pick your look", "look" in seen)); if (steps.all { it.third }) return
    Panel(Modifier.padding(bottom = 14.dp), 4) { Row(verticalAlignment = Alignment.CenterVertically) { T("First steps", 17, X, m = Modifier.weight(1f)); T("Hide", 13, B, latte, Modifier.tap { S.startHidden = true }.padding(8.dp)) }
        steps.forEach { (k, t, d) -> Row(Modifier.fillMaxWidth().height(40.dp).tap(t, !d) { when (k) { "like" -> P.say("Tap the heart next to a song"); "playlist" -> P.sheet = Sheet.NewList(); "lyrics" -> { saw(k); if (P.current != null) { P.playerOpen = true; Nav.lyrics++ } else P.say("Play a song, then tap the lyrics button") }; "friends" -> { saw(k); Nav.go("Friends") }; else -> { saw(k); Nav.go("Settings") } } }, Arrangement.spacedBy(11.dp), Alignment.CenterVertically) { Ic(if (d) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked, 22, if (d) rose else faded); T(t, 15, B, if (d) latte else cream) } } } }

// ---------------------------------------------------------------- library
@Composable fun LibraryPage() {
    val cats = listOfNotNull("Playlists", "Albums", "Artists", "Songs", if (!P.guest && (!P.own || P.hasCloud)) "Downloads" else null, if (!P.sample) "Charts" else null); val cat = Nav.category.takeIf { it in cats } ?: "Playlists"
    var songSort by remember { mutableStateOf(Prefs.str("brewSongSort", "Recently added")) }; var albumSort by remember { mutableStateOf(Prefs.str("brewAlbumSort", "Recently added")) }; val open = remember { mutableStateOf(emptySet<String>()) }; val n = if (wide) 5 else 2
    val sorted = remember(songSort, P.songs, if (songSort == "Most played") P.plays else 0) { when (songSort) { "A–Z" -> P.songs.sortedWith { a, b -> natural(a.title, b.title) }; "Most played" -> P.songs.sortedByDescending { P.plays[it.id] ?: 0 }; else -> P.songs.sortedByDescending { it.addedAt ?: 0.0 } } }
    val albums = remember(albumSort, P.catalog) { P.catalog.albums.let { l -> when (albumSort) { "A–Z" -> l.sortedWith { a, b -> natural(a.name, b.name) }; "Artist" -> l.sortedWith { a, b -> natural(a.subtitle, b.subtitle) }; "Release year" -> l.sortedByDescending { it.tracks.firstOrNull()?.m?.year ?: "" }; "Oldest first" -> l.sortedWith(compareBy({ it.tracks.firstOrNull()?.m?.year.isNullOrEmpty() }, { it.tracks.firstOrNull()?.m?.year })); else -> l } } }
    Page("Library") {
        item("cats") { Chips(cats, cat, Modifier.layoutWide().padding(bottom = 14.dp), 16) { Nav.category = it; Pick.end() } }
        when (cat) {
            "Playlists" -> { items(playlists(), key = { it.id }) { c -> Row(Modifier.fillMaxWidth().height(64.dp).tap(c.name) { Nav.open(c.id) }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Cover(c.faceSong, Modifier.size(50.dp), liked = c.id == "liked"); Column { T(c.name, 15.5, B, lines = 1); T((if (c.id.startsWith("smart:")) "Smart playlist · " else if (c.id == "liked") "" else "Playlist · ") + c.subtitle, 13, FontWeightN, latte) } } }
                item("new") { Plus(Icons.Rounded.Add, "New playlist", null) { P.sheet = Sheet.NewList() } }
                if (P.mixes.size > 1) item("ord") { Plus(Icons.Rounded.SwapVert, "Reorder playlists", "Drag them into your own order") { Nav.full("Order", OrderJob("Reorder playlists", P.mixes.map { m -> P.card(m).let { Triple(m.id, m.name, it.faceSong) } }) { ids -> P.orderMixes(ids.mapNotNull { i -> P.mixes.firstOrNull { it.id == i } }) }) } }
                if (!P.guest && !P.sample && !P.visitor) item("smart") { Plus(Icons.Rounded.AutoFixHigh, "Smart playlist", "Fills itself by your rules") { Nav.full("Smart") }; Plus(Icons.Rounded.Description, "Playlist from a file", "M3U, CSV or pasted lines") { Nav.full("ImportList") } } }
            "Songs" -> { item("sort") { Row(Modifier.fillMaxWidth().padding(bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) { Row(Modifier.weight(1f).horizontalScroll(rememberScrollState())) { listOf("Recently added", "A–Z", "Most played").forEach { x -> T(x, 13, B, if (x == songSort) cream else latte, Modifier.clip(RoundedCornerShape(8.dp)).background(if (x == songSort) rose.copy(0.16f) else Color.Transparent).tap(x) { songSort = x; Prefs.put("brewSongSort", x) }.padding(horizontal = 12.dp, vertical = 9.dp)) } }; IconBtn("Shuffle songs", { P.begin(P.mains(sorted), 0, "Songs", true) }) { Glyph("shuffle") } } }; songRows(sorted, "Songs", "songs", open = open); if (sorted.isEmpty()) item { BearEmpty("No songs yet", "Add some in the Add tab.") } }
            "Downloads" -> downloadsPage(open)
            "Charts" -> item("charts") { ChartsPage() }
            else -> { if (cat == "Albums") item("as") { Chips(listOf("Recently added", "A–Z", "Artist", "Release year", "Oldest first"), albumSort, Modifier.layoutWide().padding(bottom = 14.dp), 16) { albumSort = it; Prefs.put("brewAlbumSort", it) } }
                val l = if (cat == "Albums") albums else P.catalog.artists; if (l.isEmpty()) item { BearEmpty(if (cat == "Artists") "No artists yet" else "No albums yet", "They show up here as soon as you add songs.") }
                items(l.chunked(n), key = { it[0].id }) { r -> Row(Modifier.padding(bottom = 18.dp), Arrangement.spacedBy(14.dp)) { r.forEach { c -> Tile(c.faceSong, c.name, c.subtitle, Modifier.weight(1f), c.round) { Nav.open(c.id) } }; repeat(n - r.size) { Spacer(Modifier.weight(1f)) } } } }
        }
    }
}
private fun LazyListScope.downloadsPage(open: MutableState<Set<String>>) { val l = P.songs.filter { Downloads.has(it.id) }.sortedBy { it.title.lowercase() }
    item("dh") { Panel { T(count(Downloads.entries.size, "song") + " on this phone", 16, X); Note(size(Downloads.bytes)); if (Downloads.active) { LinearProgressIndicator(Modifier.fillMaxWidth(), rose, veil.copy(0.1f)); SoftPill("Stop downloading (${Downloads.waiting.size} left)", { Downloads.cancel() }) } }; Spacer(Modifier.height(12.dp)) }
    if (l.isEmpty()) item { BearEmpty("No downloads yet", "Tap the download button on an album or playlist, or in a song's menu.") } else songRows(l, "Downloads", "dl", open = open) }
@Composable private fun Plus(i: androidx.compose.ui.graphics.vector.ImageVector, t: String, x: String?, go: () -> Unit) = Row(Modifier.fillMaxWidth().height(64.dp).tap(t, go = go), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.size(50.dp).clip(RoundedCornerShape(8.dp)).background(mocha), Alignment.Center) { Ic(i, 22) }; Column { T(t, 15.5, B); if (x != null) T(x, 13, FontWeightN, latte) } }

// ---------------------------------------------------------------- an album, artist or playlist
@Composable fun CardPage(id: String) {
    val c = (if (id == "liked" || id.startsWith("mix:") || id.startsWith("smart:")) playlists() else if (id.startsWith("auto:")) remember(id, P.songs) { Mixes.cards() } else if (id.startsWith("artist:")) P.catalog.artists else P.catalog.albums).firstOrNull { it.id == id }
    if (c == null) { LaunchedEffect(id) { delay(600); if (Nav.pages.lastOrNull() == id) Nav.back() }; return }
    val artist = c.round; val k = id.removePrefix("artist:"); val own = if (artist) P.catalog.albums.filter { Song.key(it.subtitle) == k }.sortedByDescending { it.tracks.mapNotNull { t -> t.m.year }.maxOrNull() ?: "" } else emptyList(); val mine = c.tracks.map { it.id }.toSet(); val guest = if (artist) P.catalog.albums.filter { Song.key(it.subtitle) != k && it.tracks.any { t -> t.id in mine } } else emptyList()
    val songs = if (artist) c.tracks.sortedWith(compareByDescending<Song> { P.plays[it.id] ?: 0 }.thenByDescending { it.addedAt ?: 0.0 }) else c.tracks; val open = remember { mutableStateOf(emptySet<String>()) }; val all = remember { mutableStateOf(false) }; val mix = P.mixes.firstOrNull { "mix:" + it.id == id }; var menu by remember { mutableStateOf(false) }
    val st = rememberLazyListState(); LazyColumn(Modifier.fillMaxSize().testTag("card"), st, PaddingValues(16.dp, WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 4.dp, 16.dp, 24.dp)) {
        item("top") { Column { IconBtn("Back", { Nav.back() }, Modifier.offset(x = (-10).dp)) { Glyph("chevLeft", 24) }
            Row(Modifier.padding(vertical = 8.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { Box(contentAlignment = Alignment.CenterStart) { if (id.startsWith("album:")) Disc(P.playing && P.source == c.name, Modifier.size(132.dp).offset(x = 30.dp)); Cover(c.faceSong, Modifier.size(136.dp).shadow(14.dp, if (artist) CircleShape else RoundedCornerShape(12.dp)), true, if (artist) 400 else 12, id == "liked") }
                Column(Modifier.weight(1f).padding(start = if (id.startsWith("album:")) 22.dp else 0.dp), Arrangement.spacedBy(4.dp)) { T(c.name, 22, X, lines = 3); T(if (artist && own.isNotEmpty()) c.subtitle + " · " + count(own.size, "album") else c.subtitle, 14, W, latte, if (id.startsWith("album:")) Modifier.tap { Nav.open("artist:" + Song.key(c.subtitle)) } else Modifier, lines = 1); if (id.startsWith("album:")) T(c.info, 12.5, W, latte) } }
            Row(Modifier.padding(top = 4.dp, bottom = 10.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { Box(Modifier.size(50.dp).clip(CircleShape).background(rose).testTag("play-all").tap("Play", songs.isNotEmpty()) { P.begin(P.mains(songs), 0, c.name) }, Alignment.Center) { Glyph("play", 24, ink) }; Spacer(Modifier.width(4.dp)); IconBtn("Shuffle", { P.begin(P.mains(songs), 0, c.name, true) }) { Glyph("shuffle") }
                DownloadBtn(c.tracks); if (!P.guest && !P.sample && (mix != null || artist)) PictureBtn(id)
                if (mix != null || id.startsWith("smart:") || (P.own && id.startsWith("album:") && c.tracks.size > 1 && c.tracks.all { BrewFiles.isLocal(it.id) })) Box { IconBtn("More", { menu = true }) { Glyph("more") }; CardMenu(c, mix, menu) { menu = false } } } } }
        if (artist) { if (own.isNotEmpty()) item("own") { Section(if (own.size == 1) "Album" else "Albums"); CardShelf(own) }; item("mp") { Section("Most played by you") }; songRows(songs.take(5), c.name, "top", open = open); if (songs.size > 5) { item("ms") { Section("More songs") }; songRows(songs.drop(5), c.name, "more", open = open, limit = 30, all = all) }; item("world") { WorldTop(c.name) }; if (guest.isNotEmpty()) item("guest") { Section("Appears on"); CardShelf(guest) } }
        else { if (c.tracks.isEmpty()) item("none") { if (id.startsWith("smart:")) BearEmpty("No song fits yet", "Songs show up here by themselves as soon as they fit your rules.") else if (id == "liked") BearEmpty("No liked songs yet", "Tap the heart next to a song.") else BearEmpty("No songs yet", "Tap ••• next to any song and choose Add to playlist.") }; songRows(c.tracks, c.name, "s", mix?.id, id.startsWith("album:"), open = open) }
    }
}
@Composable private fun Disc(on: Boolean, m: Modifier) { val a = remember { Animatable(0f) }; LaunchedEffect(on) { if (on) while (true) { a.animateTo(a.value + 360f, tween(5500, easing = LinearEasing)); a.snapTo(a.value % 360f) } }; val c = rose; Canvas(m.rotate(a.value)) { val r = size.minDimension / 2; drawCircle(hex(0x140c0a), r); for (i in 0 until 7) drawCircle(Color.White.copy(0.06f), r * (0.5f + i * 0.07f), style = androidx.compose.ui.graphics.drawscope.Stroke(1f)); drawCircle(c, r * 0.3f); drawCircle(Color.White.copy(0.5f), r * 0.05f, Offset(center.x + r * 0.18f, center.y)); drawCircle(hex(0x140c0a), r * 0.05f) } }
@Composable fun DownloadBtn(l: List<Song>) { val t = l.filter { !BrewFiles.isLocal(it.id) && !it.shared }; if (t.isEmpty() || P.guest) return; val have = t.count { Downloads.has(it.id) }; val busy = t.any { Downloads.busy(it.id) }; val all = have == t.size
    IconBtn(if (all) "Remove downloads" else if (busy) "Stop downloading" else "Download", { if (all) P.ask = Ask("Remove these downloads from your phone?", button = "Remove downloads") { Downloads.remove(t.map { it.id }) } else if (busy) Downloads.cancel() else Downloads.download(t) }) { if (busy) CircularProgressIndicator({ have / t.size.toFloat() }, Modifier.size(26.dp), rose, 3.dp, rose.copy(0.2f)) else Ic(if (all) Icons.Rounded.DownloadDone else Icons.Rounded.Download, 26, if (all) rose else cream) } }
@Composable private fun PictureBtn(id: String) { val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { u -> if (u != null) go { Pictures.set(id, u) } }; var menu by remember { mutableStateOf(false) }
    Box { IconBtn("Change picture", { if (Pictures.key(id) != null) menu = true else pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) { Ic(Icons.Rounded.AddPhotoAlternate, 24) }; Menu(menu, { menu = false }) { MenuItem("Choose another picture", Icons.Rounded.AddPhotoAlternate) { menu = false; pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }; MenuItem("Remove my picture", Icons.Rounded.Delete) { menu = false; Pictures.remove(id) } } } }
@Composable fun Menu(on: Boolean, close: () -> Unit, c: @Composable ColumnScope.() -> Unit) = androidx.compose.material3.DropdownMenu(on, close, containerColor = mocha, shape = RoundedCornerShape(18.dp), content = c)
@Composable fun MenuItem(t: String, i: androidx.compose.ui.graphics.vector.ImageVector? = null, c: Color = cream, go: () -> Unit) = androidx.compose.material3.DropdownMenuItem({ T(t, 15, B, c) }, go, leadingIcon = i?.let { { Ic(it, 21, if (c == cream) rose else c) } })
@Composable private fun CardMenu(c: Card, mix: Mix?, on: Boolean, close: () -> Unit) = Menu(on, close) {
    if (mix != null) { MenuItem("Rename", Icons.Rounded.Edit) { close(); P.sheet = Sheet.NewList(listOf("rename:" + mix.id)) }; if (c.tracks.isNotEmpty()) MenuItem("Share as a song list", Icons.Rounded.Link) { close(); SongLinks.share(mix, c.tracks) }
        if (c.tracks.size > 1) MenuItem("Reorder songs", Icons.Rounded.SwapVert) { close(); val shown = c.tracks.map { it.id }.toSet(); Nav.full("Order", OrderJob(mix.name, c.tracks.map { Triple(it.id, it.title, it) }) { ids -> P.editPlaylist(mix.id, ids = ids + mix.ids.filter { it !in shown }) }) }
        MenuItem("Delete playlist", Icons.Rounded.Delete, rose) { close(); P.ask = Ask("Delete “${mix.name}”?", "The songs stay in your library.", "Delete playlist") { Nav.back(); P.deletePlaylist(mix.id) } } }
    else if (c.id.startsWith("smart:")) { val l = Smart.lists.firstOrNull { "smart:" + it.id == c.id }; MenuItem("Change the rules", Icons.Rounded.Tune) { close(); Nav.full("Smart", l) }; MenuItem("Keep as a normal playlist", Icons.Rounded.LibraryMusic) { close(); go { P.createPlaylist(c.name, c.tracks.map { it.id })?.let { P.say("Playlist “${it.name}” made") } } }; MenuItem("Delete playlist", Icons.Rounded.Delete, rose) { close(); P.ask = Ask("Delete “${c.name}”?", "The songs stay in your library.", "Delete playlist") { Nav.back(); l?.let { Smart.drop(it.id) } } } }
    else MenuItem("Reorder songs", Icons.Rounded.SwapVert) { close(); Nav.full("Order", OrderJob(c.name, c.tracks.map { Triple(it.id, it.title, it) }) { ids -> MyMusic.setOrder(ids); P.applyOwn() }) } }

// ---------------------------------------------------------------- search
@Composable fun SearchPage() {
    val q = Nav.query.trim(); var hits by remember { mutableStateOf<List<JsonObject>>(emptyList()) }; val open = remember { mutableStateOf(emptySet<String>()) }; val rec = remember(P.recent, P.catalog) { recents(6) }
    LaunchedEffect(q) { hits = emptyList(); if (q.length >= 3 && Net.online) { delay(350); hits = runCatching { API.arr("/api/search-lyrics?q=" + API.enc(q)).map { it.obj } }.getOrDefault(emptyList()) } }
    val albums = remember(q, P.catalog) { Find.rank(P.catalog.albums, q) { it.name + " " + it.subtitle }.take(30) }; val artists = remember(q, P.catalog) { Find.rank(P.catalog.artists, q) { it.name }.take(30) }; val songs = remember(q, P.songs) { Find.rank(P.songs, q) { it.title + " " + it.artist + " " + (it.m.album ?: "") + " " + (it.m.genre ?: "") }.take(200) }
    Page("Search") {
        item("field") { Row(Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(14.dp)).background(if (Look.now.light) Color.White else cream).padding(horizontal = 14.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { val dark = hex(0x2a170d); Glyph("search", 21, dark); Box(Modifier.weight(1f)) { if (Nav.query.isEmpty()) T("What do you want to hear?", 16, W, hex(0x8a7060)); androidx.compose.foundation.text.BasicTextField(Nav.query, { BrewSounds.play(if (it.length < Nav.query.length) "untick" else "tick", 0.25f); Nav.query = it }, Modifier.fillMaxWidth().testTag("search"), textStyle = font(16, W, dark), singleLine = true, cursorBrush = SolidColor(hex(0xff7fb5)), keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Search, autoCorrectEnabled = false)) }; if (Nav.query.isNotEmpty()) IconBtn("Clear search", { Nav.query = "" }, size = 36) { Ic(Icons.Rounded.Cancel, 21, dark) } } }
        if (q.isEmpty()) { item("picks") { FlowRow(Modifier.padding(top = 18.dp), Arrangement.spacedBy(8.dp), Arrangement.spacedBy(8.dp)) { P.catalog.picks.forEach { x -> T(x, 13.5, B, pale, Modifier.clip(CircleShape).background(rose.copy(0.08f)).border(1.dp, rose.copy(0.26f), CircleShape).tap(x) { Nav.query = x }.padding(horizontal = 14.dp, vertical = 10.dp), lines = 1) } } }
            val l = rec.ifEmpty { P.songs.take(6) }; val t = if (rec.isEmpty()) "Recently added" else "Recently played"; if (l.isNotEmpty()) { item("rt") { Section(t) }; songRows(l, t, "r", open = open) }; item("world") { WorldTop("") } }
        else { if (albums.isNotEmpty()) item("al") { Section("Albums"); CardShelf(albums) }; if (artists.isNotEmpty()) item("ar") { Section("Artists"); CardShelf(artists) }; if (songs.isNotEmpty()) { item("so") { Section("Songs") }; songRows(songs, "Search", "q", open = open) }
            val h = hits.mapNotNull { x -> P.catalog.lookup[x["id"].str]?.let { it to x } }; if (h.isNotEmpty()) { item("ly") { Section("Lyrics") }; items(h) { (s, x) -> SongRow(s, P.current?.id == s.id && P.source == "Lyrics", detail = x["line"].str) { P.begin(listOf(s), 0, "Lyrics", position = maxOf(0.0, x["start"].num + (s.m.lyricsOffset ?: 0.0) - 1)) } } }
            if (albums.isEmpty() && artists.isEmpty() && songs.isEmpty() && h.isEmpty()) item("no") { BearEmpty("Nothing found", "Try fewer letters, or another spelling.") } }
    }
}

// ---------------------------------------------------------------- adding music
@Composable fun AddPage() = Page(if (P.own) "Your music" else "Upload") { item { if (P.own) MusicPanel(true) else { val web = LocalUriHandler.current; Column(Modifier.fillMaxWidth().padding(vertical = 30.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) { Cup(106); T("Upload music", 22, X); T("Add songs, lyrics and videos in Brew on the web, then pull down to refresh your library here.", 15, W, latte, align = TextAlign.Center); Pill("Open Brew uploads", { web.openUri(API.root + "/app#/upload") }) } } } }
@Composable fun MusicPanel(big: Boolean) {
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { l -> if (l.isNotEmpty()) go { val r = MyMusic.add(l); P.applyOwn(); P.say(r.said()) } }
    val dir = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { u -> if (u != null) go { val r = MyMusic.add(listOf(u)); P.applyOwn(); P.say(r.said()) } }
    fun scan() = go { S.phoneMusic = true; val r = MyMusic.scanPhone(); P.applyOwn(); P.say(r?.said() ?: "Brew may not read your music yet.") }
    val may = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> if (ok) scan() else P.say("Allow Brew to read music in your phone's settings, or pick files yourself.") }; MyMusic.rev
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (big) Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) { if (MyMusic.count == 0) Image(painterResource(R.drawable.bear), null, Modifier.size(120.dp).clip(RoundedCornerShape(31.dp))); T(if (MyMusic.count == 0) "Add your music" else count(MyMusic.count, "song") + " in Brew", 23, X); T("MP3, M4A, FLAC, WAV, OGG and more. Lyrics as LRC or JSON come along.", 14, W, latte, align = TextAlign.Center) }
        if (MyMusic.working && MyMusic.importing.isNotEmpty()) Panel { T(MyMusic.importing, 15, B); LinearProgressIndicator(Modifier.fillMaxWidth(), rose, veil.copy(0.1f)) }
        Panel(space = 6) { Switchy("Music on this phone", S.phoneMusic && MyMusic.mayRead(), "Shows every song that is on your phone. The files stay where they are and are never changed.") { on -> if (on) { if (MyMusic.mayRead()) scan() else may.launch(MyMusic.audioPermission) } else S.phoneMusic = false }; if (S.phoneMusic && MyMusic.mayRead()) RowBtn("Look for new songs", Icons.Rounded.Refresh) { scan() } }
        Panel(space = 4) { RowBtn("Choose files", Icons.Rounded.AudioFile, sub = "Songs and lyric files. Brew keeps its own copy.") { files.launch(arrayOf("audio/*", "application/ogg", "application/json", "text/*", "application/octet-stream")) }; RowBtn("Choose a folder", Icons.Rounded.CreateNewFolder, sub = "With all folders inside it") { dir.launch(null) }; RowBtn("Copy from your computer", Icons.Rounded.Computer, sub = "Over your Wi-Fi, no cable") { Nav.full("Computer") } }
        MyMusic.problem?.let { Note("Sync: $it") } ?: MyMusic.syncedAt?.let { Note("Synced with your account. Only likes, plays, playlists and lyrics go to cukees.com, never the music.") }
        if (big && P.hasCloud) CloudPanel()
    }
}
@Composable fun CloudPanel() { MyMusic.rev; val room = MyMusic.saved.room; val all = P.songs.filter { BrewFiles.isCloud(it.id) }; if (MyMusic.saved.cloud.isEmpty() && room?.running != true) return; val here = all.count { Downloads.has(it.id) }
    Head("Your cloud"); Panel { Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) { Ic(Icons.Rounded.Cloud, 22, rose); T(count(MyMusic.saved.cloud.size, "song") + " in your cloud", 16, X) }
        if (room != null && room.limit > 0) { LinearProgressIndicator({ (room.used.toDouble() / room.limit).toFloat().coerceIn(0f, 1f) }, Modifier.fillMaxWidth().height(8.dp).clip(CircleShape), rose, veil.copy(0.1f)); Note("${size(room.used)} of ${size(room.limit)} used · ${size(maxOf(0, room.limit - room.used))} free"); if (room.ending && room.until > 0) T("Your cloud songs stay until ${java.text.DateFormat.getDateInstance().format(java.util.Date((room.until + 30 * 86_400_000.0).toLong()))}. Download the ones you want to keep.", 13, B, rose) }
        if (all.isNotEmpty()) { T("$here of ${all.size} on this phone", 14, W); Pill(if (Downloads.active) "Stop downloading" else if (here == all.size) "Everything is downloaded" else "Download all cloud songs", { if (Downloads.active) Downloads.cancel() else Downloads.download(all) }, Modifier.fillMaxWidth(), enabled = Downloads.active || here < all.size, icon = Icons.Rounded.Download); Switchy("Download on Wi-Fi only", S.wifiOnly) { S.wifiOnly = it }; if (here > 0) T("Remove downloads from this phone", 14, B, rose, Modifier.tap { P.ask = Ask("Remove $here downloaded songs?", "They stay in your cloud and keep streaming.", "Remove downloads") { Downloads.removeCloud() } }.padding(vertical = 8.dp)) } } }
