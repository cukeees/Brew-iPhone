package com.cukees.brew

import android.content.Intent
import android.media.AudioFormat
import android.media.AudioTrack
import android.view.TextureView
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.VideoSize
import androidx.media3.exoplayer.ExoPlayer
import coil.compose.AsyncImage
import kotlinx.coroutines.*
import kotlin.math.*

/** loops of one line or a few bars */
object Practice {
    var from by mutableDoubleStateOf(-1.0); var to by mutableDoubleStateOf(-1.0); var lines by mutableStateOf<IntRange?>(null); private var song = ""; private var job: Job? = null; val on get() = from >= 0
    fun start(a: Double, b: Double, l: IntRange? = null) { val s = P.current ?: return; if (b <= a + 0.2) return; song = s.id; from = maxOf(0.0, a); to = b; lines = l; Haptics.tap(); P.seek(from); if (!P.playing) P.toggle(); job?.cancel(); job = main.launch { while (on) { if (P.current?.id != song) { stop(); break }; val t = P.precise; if (P.playing && (t > to || t < from - 2)) P.seek(from); delay(30) } } }
    fun stop() { if (!on) return; from = -1.0; to = -1.0; lines = null; job?.cancel(); if (P.speed != 1f) P.speed(1f) }
}

@Composable fun PlayerPage() {
    val t = P.current ?: return; var mode by remember { mutableIntStateOf(0) }; LaunchedEffect(Nav.lyrics) { if (Nav.lyrics > 0) { mode = 1; Nav.lyrics = 0 } }
    val look = Look.now; var pull by remember { mutableFloatStateOf(0f) }; val y by animateFloatAsState(pull, if (pull == 0f) spring(0.8f, 500f) else snap(), label = "pull"); val cfg = androidx.compose.ui.platform.LocalConfiguration.current; val side = cfg.screenWidthDp >= 840 && cfg.screenWidthDp > cfg.screenHeightDp
    // the beat in your hand: a small knock on every kick, when Brew has the song's bass
    LaunchedEffect(t.id, P.playing, P.beat != null) { if (!P.playing || P.beat == null || !S.haptics) return@LaunchedEffect; var avg = 0.3f; var last = 0L; while (true) { val l = P.bass(P.precise); avg += (l - avg) * 0.08f; val n = System.currentTimeMillis(); if (l > 0.55f && l > avg * 1.35f + 0.08f && n - last > 240) { last = n; Haptics.tick() }; delay(30) } }
    Box(Modifier.fillMaxSize().offset { IntOffset(0, y.roundToInt()) }.background(roast).testTag("player").pointerInput(Unit) { detectVerticalDragGestures(onDragEnd = { if (pull > 260) P.playerOpen = false; pull = 0f }, onDragCancel = { pull = 0f }) { c, d -> if (d > 0 || pull > 0) { pull = maxOf(0f, pull + d); c.consume() } } }) {
        Crossfade(t, animationSpec = tween(450), label = "back") { s -> Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(look.glow, look.roast, look.mocha)))) { if (S.backdrop && s.cover != null) { val k = remember(s.cover) { Art.clouds(s.cover) }; AsyncImage(k, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }; Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(if (look.light) look.roast.copy(0.55f) else Color.Black.copy(0.38f), look.roast.copy(0.78f))))) } }
        P.aura?.let { a -> val c by animateColorAsState(a.color.copy(0.28f), tween(800), label = "a"); Box(Modifier.fillMaxSize().drawBehind { drawRect(Brush.radialGradient(listOf(c, Color.Transparent), Offset(size.width / 2, size.height), size.height * 0.75f)) }) }
        if (side) Row(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 26.dp), Arrangement.spacedBy(30.dp)) { Column(Modifier.fillMaxHeight().weight(0.42f)) { Top(t); Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) { Media(t) }; Under(t, if (mode == 2) 2 else 1, true) { mode = it } }; Box(Modifier.weight(0.58f).fillMaxHeight().padding(vertical = 14.dp)) { if (mode == 2) QueueView() else LyricView(t) } }
        else Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 22.dp).padding(bottom = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) { Column(Modifier.widthIn(max = 640.dp).fillMaxSize()) { Top(t); if (Together.id != null) SessionChip()
            AnimatedContent(mode, Modifier.weight(1f).fillMaxWidth(), transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(140)) }, label = "mode") { m -> when (m) { 1 -> Column { Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Cover(t, Modifier.size(46.dp)); Column(Modifier.weight(1f)) { SongTitle(t, 16, B); T(t.artist, 13, W, latte, lines = 1) }; HeartBtn(t) }; LyricView(t) }; 2 -> QueueView(); else -> Box(Modifier.fillMaxSize(), Alignment.Center) { Media(t) } } }
            Under(t, mode) { mode = if (mode == it) 0 else it } } }
    }
}
@Composable private fun Top(t: Song) = Row(Modifier.fillMaxWidth().offset(x = (-2).dp), verticalAlignment = Alignment.CenterVertically) { IconBtn("Close", { P.playerOpen = false }) { Glyph("chevDown") }; Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) { T("Playing from", 11, W, veil.copy(0.7f)); T(P.source, 13, B, lines = 1) }; IconBtn("More for " + t.title, { P.sheet = Sheet.SongMenu(t) }) { Glyph("more") } }
@Composable private fun SessionChip() = Box(Modifier.fillMaxWidth().padding(vertical = 4.dp), Alignment.Center) { Row(Modifier.height(36.dp).clip(CircleShape).background(rose).tap("Listening together") { P.sheet = Sheet.Profile("session") }.padding(horizontal = 14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Ic(Icons.Rounded.People, 17, ink); T(if (Together.host) "You're hosting" else if (Together.hostName.isEmpty()) "Listening together" else "Listening with @${Together.hostName}", 13, X, ink, lines = 1) } }

@Composable private fun Media(t: Song) {
    val file = remember(t.id, Videos.rev) { Videos.file(t.id) }; if (S.video && (file != null || !t.video.isNullOrEmpty())) { Movie(t, file?.let { android.net.Uri.fromFile(it).toString() } ?: (API.root + "/m/v/" + t.video)); return }
    val k by animateFloatAsState(if (P.playing) 1f else 0.93f, spring(0.7f, 320f), label = "cover"); val glow = P.aura?.color ?: rose; var dx by remember { mutableFloatStateOf(0f) }
    AnimatedContent(t, transitionSpec = { val d = if (P.forward) 1 else -1; (fadeIn(tween(260)) + slideInHorizontally(tween(300)) { it / 4 * d } + scaleIn(tween(300), 0.9f)) togetherWith (fadeOut(tween(200)) + slideOutHorizontally(tween(260)) { -it / 4 * d } + scaleOut(tween(260), 0.9f)) }, contentKey = { it.id }, label = "song") { s ->
        BoxWithConstraints(Modifier.fillMaxSize().pointerInput(Unit) { detectHorizontalDragGestures({ dx = 0f }, { if (dx < -90) P.next() else if (dx > 90) P.previous() }) { c, d -> c.consume(); dx += d } }, Alignment.Center) { if (maxHeight < 96.dp) return@BoxWithConstraints   // a small phone held sideways: the words need the room
            val w = minOf(maxWidth, maxHeight - 12.dp)
            Canvas(Modifier.size(w * 1.3f)) { drawCircle(Brush.radialGradient(listOf(glow.copy(0.42f), Color.Transparent), center, size.width * 0.56f), size.width * 0.56f) }
            if (S.vinyl) Vinyl(s, Modifier.size(w * 0.97f)) else Cover(s, Modifier.size(w).graphicsLayer { scaleX = k; scaleY = k }.shadow(26.dp, RoundedCornerShape(16.dp), ambientColor = glow, spotColor = Color.Black), true, 16) } }
}
@Composable private fun Vinyl(s: Song, m: Modifier) { val a = remember { Animatable(0f) }; LaunchedEffect(P.playing) { if (P.playing) while (true) { a.animateTo(a.value + 360, tween(5500, easing = LinearEasing)); a.snapTo(a.value % 360) } }; val c = rose
    Box(m.graphicsLayer { rotationZ = a.value }, Alignment.Center) { Canvas(Modifier.fillMaxSize()) { val r = size.minDimension / 2; drawCircle(Brush.radialGradient(listOf(hex(0x241915), hex(0x0b0706)), center, r), r); for (i in 0 until 8) drawCircle(Color.White.copy(if (i % 3 == 0) 0.08f else 0.04f), r * (0.76f + i * 0.031f), style = Stroke(1.5f)) }; Cover(s, Modifier.fillMaxSize(0.72f).border(2.dp, c.copy(0.4f), CircleShape), true, 999); Box(Modifier.fillMaxSize(0.035f).clip(CircleShape).background(hex(0x0b0706))) } }
/** a music video: always silent, it follows the song */
@Composable private fun Movie(t: Song, url: String) { val x = remember(url) { ExoPlayer.Builder(app).setMediaSourceFactory(androidx.media3.exoplayer.source.DefaultMediaSourceFactory(androidx.media3.datasource.DefaultDataSource.Factory(app, androidx.media3.datasource.okhttp.OkHttpDataSource.Factory(API.client)))).build().apply { volume = 0f; trackSelectionParameters = trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build(); setMediaItem(MediaItem.fromUri(url)); prepare() } }; var ratio by remember { mutableFloatStateOf(16 / 9f) }
    DisposableEffect(x) { val l = object : androidx.media3.common.Player.Listener { override fun onVideoSizeChanged(v: VideoSize) { if (v.height > 0) ratio = v.width * v.pixelWidthHeightRatio / v.height } }; x.addListener(l); onDispose { x.release() } }
    LaunchedEffect(x) { val off = t.m.videoOffset ?: 0.0; while (true) { val want = ((P.precise + off) * 1000).toLong().coerceAtLeast(0); if (x.duration > 0 && want < x.duration) { if (abs(x.currentPosition - want) > 260) x.seekTo(want); x.playWhenReady = P.playing; x.setPlaybackSpeed(P.speed) } else x.playWhenReady = false; delay(700) } }
    AndroidView({ c -> TextureView(c).also { x.setVideoTextureView(it) } }, Modifier.fillMaxWidth().aspectRatio(ratio.coerceIn(0.6f, 2.4f)).clip(RoundedCornerShape(16.dp))) }

@Composable private fun Under(t: Song, mode: Int, side: Boolean = false, go: (Int) -> Unit) = Column(Modifier.fillMaxWidth()) {
    if (mode == 0 || side) Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) {
        Box(Modifier.tap { P.catalog.albums.firstOrNull { a -> a.tracks.any { it.id == t.id } }?.let { Nav.open(it.id) } ?: artist(t) }) { SongTitle(t, 23, X, m = Modifier.basicMarquee(), lines = 1) }; T(t.artist, 16, FontWeightN, veil.copy(0.75f), Modifier.tap { artist(t) }, lines = 1); P.quality?.let { Quality(it) } }; HeartBtn(t, 27) }
    Seek(); Controls(); Foot(t, mode, go) }
private fun artist(t: Song) { val id = "artist:" + Song.key(t.mainArtist); if (P.catalog.artists.any { it.id == id }) Nav.open(id) }
@Composable private fun Quality(q: FileQuality) { var long by remember { mutableStateOf(false) }; Row(Modifier.padding(top = 3.dp).tap { long = !long }, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) { q.tag?.let { T(it, 9.5, X, ink, Modifier.background(pale, RoundedCornerShape(4.dp)).padding(horizontal = 5.dp, vertical = 1.dp)) }; T(q.text(long), 12, W, veil.copy(0.65f), lines = 1) } }
@Composable private fun Seek() {
    var f by remember { mutableStateOf<Float?>(null) }; val total = maxOf(0.001, P.duration); val played = (P.seconds / total).toFloat().coerceIn(0f, 1f); val v = f ?: played; val h by animateFloatAsState(if (f != null) 9f else 5f, label = "h"); val c = if (f != null) rose else cream; val back = veil.copy(0.23f)
    Column(Modifier.fillMaxWidth().semantics { contentDescription = "Playback position"; progressBarRangeInfo = ProgressBarRangeInfo(v, 0f..1f); setProgress { P.seek(it * total); true } }) {
        Canvas(Modifier.fillMaxWidth().height(34.dp).testTag("seek").pointerInput(Unit) { awaitEachGesture { val d = awaitFirstDown(); d.consume(); val w = size.width.toFloat(); val now = (P.seconds / maxOf(0.001, P.duration)).toFloat(); val base = if (abs(d.position.x - now * w) < 30.dp.toPx()) now else d.position.x / w; f = base.coerceIn(0f, 1f); Haptics.tick()
            while (true) { val e = awaitPointerEvent(); val p = e.changes.firstOrNull { it.id == d.id } ?: break; if (!p.pressed) break; f = (base + (p.position.x - d.position.x) / w).coerceIn(0f, 1f); p.consume() }; f?.let { P.seek(it * maxOf(0.001, P.duration)) }; f = null } }) {
            val y = size.height / 2; val t = h * density; drawRoundRect(back, Offset(0f, y - t / 2), Size(size.width, t), CornerRadius(t)); drawRoundRect(c, Offset(0f, y - t / 2), Size(maxOf(t, size.width * v), t), CornerRadius(t)); drawCircle(if (Look.now.light) c else Color.White, (if (f != null) 9 else 6) * density, Offset((size.width * v).coerceIn(6f, size.width - 6f), y)) }
        Row(Modifier.fillMaxWidth().offset(y = (-4).dp)) { T(clock(v * total), 12, W, veil.copy(0.76f)); Spacer(Modifier.weight(1f)); T("-" + clock(maxOf(0.0, P.duration - v * total)), 12, W, veil.copy(0.76f)) } } }
@Composable private fun Controls() { val can = Together.id == null || Together.host; Row(Modifier.fillMaxWidth().padding(top = 2.dp).graphicsLayer { alpha = if (can) 1f else 0.35f }, Arrangement.SpaceBetween, Alignment.CenterVertically) { IconBtn("Shuffle", { P.shuffle() }) { Glyph("shuffle", 22, if (P.shuffled) rose else cream) }; IconBtn("Previous", { Haptics.tap(); P.previous() }, size = 52) { Glyph("prev", 30) }
    Box(Modifier.size(74.dp).clip(CircleShape).background(if (Look.now.light) cream else Color.White).testTag("play").tap(if (P.playing) "Pause" else "Play") { P.toggle() }, Alignment.Center) { if (P.loading && P.playing) CircularProgressIndicator(Modifier.size(70.dp), rose, 3.dp); Glyph(if (P.playing) "pause" else "play", 30, roast) }
    IconBtn("Next", { Haptics.tap(); P.next() }, size = 52) { Glyph("next", 30) }; IconBtn(listOf("Repeat off", "Repeat one", "Repeat all")[P.repeat], { P.cycleRepeat() }) { Glyph(if (P.repeat == 1) "repeat1" else "repeat", 22, if (P.repeat == 0) cream else rose) } } }
@Composable private fun Foot(t: Song, mode: Int, go: (Int) -> Unit) { var sp by remember { mutableStateOf(false) }; var sl by remember { mutableStateOf(false) }; val c = LocalContext.current
    Row(Modifier.fillMaxWidth().padding(top = 4.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        Box { Box(Modifier.size(46.dp, 44.dp).tap("Speed") { sp = true }, Alignment.Center) { T("%.2f".format(P.speed).trimEnd('0').trimEnd('.', ',') + "×", 14, X, if (P.speed == 1f) cream else rose) }; Menu(sp, { sp = false }) { listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f).forEach { v -> MenuItem("$v×".replace(".0×", "×"), if (v == P.speed) Icons.Rounded.Check else null) { sp = false; P.speed(v) } }; MenuItem("Beat corner", Icons.Rounded.Timer) { sp = false; P.sheet = Sheet.Profile("beat") } } }
        IconBtn("Speakers and headphones", { speakers(c) }) { Ic(Icons.Rounded.SpeakerGroup, 22) }
        Box { val on = P.sleepAt != null || P.sleepSong; IconBtn("Sleep timer", { sl = true }) { Ic(if (on) Icons.Rounded.Bedtime else Icons.Rounded.BedtimeOff, 22, if (on) rose else cream) }; Menu(sl, { sl = false }) { P.sleepAt?.let { MenuItem("Pausing at " + java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT).format(java.util.Date(it))) {} }; if (P.sleepSong) MenuItem("Pausing after this song") {}; if (on) MenuItem("Cancel timer", Icons.Rounded.Close, rose) { sl = false; P.sleep(null) }; MenuItem("End of this song", Icons.Rounded.MusicNote) { sl = false; P.sleepAtEnd() }; listOf(10, 15, 30, 45, 60, 90).forEach { n -> MenuItem("$n minutes") { sl = false; P.sleep(n) } } } }
        IconBtn("Nightstand clock", { Nav.full("Clock") }) { Ic(Icons.Rounded.Schedule, 22) }
        if (t.video != null || Videos.file(t.id) != null) IconBtn(if (S.video) "Show album cover" else "Show music video", { S.video = !S.video }) { Ic(Icons.Rounded.Movie, 22, if (S.video) rose else cream) }
        Box(Modifier.size(44.dp).clip(CircleShape).background(veil.copy(if (mode == 1) 0.1f else 0f)).testTag("lyrics").tap("Lyrics") { go(1) }, Alignment.Center) { Glyph("lyrics", 22, if (mode == 1) rose else cream) }; Box(Modifier.size(44.dp).clip(CircleShape).background(veil.copy(if (mode == 2) 0.1f else 0f)).testTag("queue").tap("Queue") { go(2) }, Alignment.Center) { Glyph("queue", 22, if (mode == 2) rose else cream) } } }
/** Android's own list of speakers, headphones and TVs */
private fun speakers(c: android.content.Context) { runCatching { c.startActivity(Intent("com.android.settings.panel.action.MEDIA_OUTPUT").putExtra("com.android.settings.panel.extra.PACKAGE_NAME", c.packageName)) }.onFailure { runCatching { c.sendBroadcast(Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG").setPackage("com.android.systemui").putExtra("package_name", c.packageName)) }; runCatching { c.startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS)) } } }

// ---------------------------------------------------------------- the queue
@Composable private fun QueueView() { val st = rememberLazyListState(); val up = P.queue.drop(P.index + 1); val done = P.queue.take(P.index)
    val drag = rememberDrag(st) { a, b -> P.moveUpcoming(a, b) }
    LaunchedEffect(Unit) { st.scrollToItem(if (done.isEmpty()) 0 else minOf(done.size, 30) + 1) }
    LazyColumn(Modifier.fillMaxSize().testTag("queue-list"), st, contentPadding = PaddingValues(bottom = 8.dp)) {
        if (done.isNotEmpty()) { item("h1") { T("Previously played", 17, X, m = Modifier.padding(vertical = 8.dp)) }; val from = maxOf(0, done.size - 30); itemsIndexed(done.drop(from), key = { i, _ -> "d${from + i}" }) { i, s -> SongRow(s, false, Modifier.graphicsLayer { alpha = 0.6f }) { P.jumpTo(from + i) } } }
        item("h2") { T("Now playing", 17, X, m = Modifier.padding(vertical = 8.dp)) }; P.current?.let { s -> item("now") { SongRow(s, true) { P.toggle() } } }
        item("h3") { Row(Modifier.fillMaxWidth().padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) { T("Up next", 17, X, m = Modifier.weight(1f)); if (up.isNotEmpty()) { if (!P.guest && !P.sample) T("Save as playlist", 13, B, pale, Modifier.tap { val d = java.text.DateFormat.getDateInstance(java.text.DateFormat.MEDIUM).format(java.util.Date()); go { P.createPlaylist("Queue of $d", P.queue.drop(P.index).map { it.id }.distinct())?.let { P.say("Saved as “${it.name}”") } } }.padding(8.dp)); T("Clear", 13, B, pale, Modifier.tap { P.clearUpcoming() }.padding(8.dp)) } } }
        if (up.isEmpty()) item("none") { T("Nothing after this. Swipe a song to the right to queue it.", 14, W, latte, Modifier.padding(vertical = 12.dp)) }
        itemsIndexed(up, key = { i, s -> "u$i-${s.id}" }) { i, s -> val at = P.index + 1 + i; DragItem(drag, at, "u$i-${s.id}") { h -> Swipe(s, "Remove", -1, { P.removeUpcoming(at) }) { SongRow(s, false, trail = { Box(h.size(44.dp), Alignment.Center) { Ic(Icons.Rounded.DragHandle, 22, faded) } }, hold = { P.sheet = Sheet.SongMenu(s) }) { P.jumpTo(at) } } } }
    }
    DisposableEffect(Unit) { onDispose { P.reloadUpcoming() } }
}
/** dragging rows by their handle: used for the queue and for every "reorder" page */
class Drag(val st: LazyListState, val scope: CoroutineScope, val move: (Int, Int) -> Unit) { var key by mutableStateOf<Any?>(null); var at by mutableIntStateOf(-1); var off by mutableFloatStateOf(0f); var scroll by mutableFloatStateOf(0f) }
@Composable fun rememberDrag(st: LazyListState, move: (Int, Int) -> Unit): Drag { val sc = rememberCoroutineScope(); val m by rememberUpdatedState(move); val d = remember(st) { Drag(st, sc) { a, b -> m(a, b) } }; LaunchedEffect(d) { snapshotFlow { d.scroll }.collect { while (d.scroll != 0f) { st.scrollBy(d.scroll); delay(12) } } }; return d }
@Composable fun LazyItemScope.DragItem(d: Drag, index: Int, key: Any, content: @Composable (Modifier) -> Unit) {
    val mine = d.at == index && d.key != null; val i by rememberUpdatedState(index); val k by rememberUpdatedState(key)
    Box((if (mine) Modifier.zIndex(1f).graphicsLayer { translationY = d.off; shadowElevation = 20f }.background(mocha, RoundedCornerShape(12.dp)) else Modifier.animateItem())) {
        content(Modifier.testTag("drag-$index").pointerInput(Unit) { detectDragGestures({ d.key = k; d.at = i; d.off = 0f; Haptics.heavy() }, { d.key = null; d.at = -1; d.scroll = 0f; Haptics.tap() }, { d.key = null; d.at = -1; d.scroll = 0f }) { c, a -> c.consume(); d.off += a.y
            val info = d.st.layoutInfo; val h = size.height.toFloat() * 62f / 44f; val step = (d.off / h).let { if (it > 0.55f) 1 else if (it < -0.55f) -1 else 0 }; if (step != 0) { val to = d.at + step; d.move(d.at, to); d.at = to; d.off -= step * h; Haptics.tick() }
            val me = info.visibleItemsInfo.firstOrNull { it.key == d.key }; val yy = (me?.offset ?: info.viewportEndOffset / 2) + d.off; d.scroll = if (yy < info.viewportStartOffset + 90) -14f else if (yy > info.viewportEndOffset - 190) 14f else 0f } }) } }

// ---------------------------------------------------------------- lyrics
private class Piece(val t: String, val tint: Color?, val a: Double?, val b: Double?, val aside: Boolean)
private class Inked(l: Line, i: Int) {
    val lead = ArrayList<Piece>(); val aside = ArrayList<Piece>(); val timed: Boolean
    init { val seed = Sprinkles(l.text + "|" + i); var depth = 0; val w = l.words
        if (w.isNullOrEmpty()) { val b = StringBuilder(); fun cut() { if (b.isNotEmpty()) { val x = b.toString(); (if (depth > 0) aside else lead).add(Piece(x, seed.next(x), null, null, depth > 0)); b.clear() } }; for (c in l.text) { if (c == '(') { cut(); depth++ }; b.append(c); if (c.isWhitespace()) cut(); if (c == ')') { cut(); depth = max(0, depth - 1) } }; cut() }
        else { val said = w.any { it.space != null }; var fresh = true; var tint: Color? = null; w.forEachIndexed { k, x -> if (fresh) tint = seed.next(x.text); val last = k == w.size - 1; val sp = !last && (x.space ?: !said) && !x.text.last().isWhitespace() && !w[k + 1].text.first().isWhitespace(); fresh = sp || x.text.lastOrNull()?.isWhitespace() == true; if (x.text.contains('(')) depth++; (if (depth > 0) aside else lead).add(Piece(x.text + if (sp) " " else "", tint, x.start, x.end ?: w.getOrNull(k + 1)?.start, depth > 0)); if (x.text.contains(')')) depth = max(0, depth - 1) } }
        timed = (lead + aside).any { it.a != null } }
    fun text(l: List<Piece>, active: Boolean, past: Boolean, plain: Boolean, t: Double): AnnotatedString = buildAnnotatedString { for (p in l) { val base = p.tint ?: cream; val bright = p.tint ?: if (S.lyricPink) pale else cream; val dim = if (p.tint == null) 0.37f else 0.59f
        if (!active) { withStyle(SpanStyle(base.copy(if (plain) 0.93f else if (past) 0.67f else dim))) { append(p.t) }; continue }; val a = p.a; if (a == null) { withStyle(SpanStyle(bright)) { append(p.t) }; continue }
        val f = (t - a) / max(0.08, (p.b ?: (a + 0.32)) - a); if (f < 0 || f >= 1 || S.calm) withStyle(SpanStyle(if (f < 0) base.copy(dim) else bright)) { append(p.t) } else { val n = f * max(1, p.t.length); p.t.forEachIndexed { k, c -> withStyle(SpanStyle(bright.copy((dim + (1 - dim) * (n - k).coerceIn(0.0, 1.0).toFloat()).coerceIn(0f, 1f)))) { append(c) } } } } }
}
@Composable fun LyricView(s: Song) {
    var ly by remember(s.id) { mutableStateOf<Lyrics?>(null) }; var status by remember(s.id) { mutableStateOf("Loading lyrics…") }; var stored by remember(s.id) { mutableStateOf(false) }; var found by remember(s.id) { mutableStateOf<String?>(null) }; var adj by remember(s.id) { mutableDoubleStateOf(Prefs.dbl("lyric-offset-" + s.id)) }; var tuning by remember { mutableStateOf(false) }
    LaunchedEffect(s.id, MyMusic.lyricsRev, s.hasLyrics) { val l = Lyrics.of(runCatching { Lyrics.raw(s) }.getOrNull()); if (l != null) { ly = l; stored = true; found = null; return@LaunchedEffect }; ly = null; stored = false; if (!Net.online) { status = "No lyrics on this song"; return@LaunchedEffect }; status = "Looking for lyrics…"
        val q = "/api/lookup-lyrics?title=" + API.enc(s.title) + "&artist=" + API.enc(s.artist); val a = runCatching { API.obj("$q&hint=1") }.getOrNull()?.get("lrc").strOrNull?.let { Lyrics.of(BrewFiles.lyricModel(it)?.toString()) }; if (a?.synced == true) { ly = a; return@LaunchedEffect }
        val t = runCatching { API.obj(q) }.getOrNull()?.get("text").strOrNull?.trim(); if (t.isNullOrEmpty()) status = "No lyrics found" else { ly = Lyrics(false, t.split("\n").map { Line(null, it, null, false, null, null) }); found = "Unsynced lyrics" } }
    val l = ly; if (l == null) { Column(Modifier.fillMaxSize(), Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { T(status, 16, W, latte); if (status.startsWith("No") && LyricFix.mine(s.id)) SoftPill("Add a lyric file", { P.sheet = Sheet.FixLyrics(s) }, icon = Icons.Rounded.NoteAdd) }; return }
    val off = (s.m.lyricsOffset ?: 0.0) + adj; val lines = l.lines; val ink = remember(l, S.look) { lines.mapIndexed { i, x -> Inked(x, i) } }; val st = rememberLazyListState(); var follow by remember(s.id) { mutableStateOf(true) }; var now by remember(l) { mutableIntStateOf(-1) }; val drag by st.interactionSource.collectIsDraggedAsState(); LaunchedEffect(drag) { if (drag && l.synced) follow = false }
    LaunchedEffect(l, off) { if (!l.synced) return@LaunchedEffect; while (true) { val t = P.precise - off; var k = -1; for (i in lines.indices) { val a = lines[i].start; if (a != null && a <= t) k = i else if (a != null && a > t) break }; if (k != now) now = k; val next = lines.getOrNull(k + 1)?.start; delay(if (next != null && next - t < 0.25) 12 else 70) } }
    var box by remember { mutableIntStateOf(0) }; LaunchedEffect(now, follow, box) { if (follow && now >= 0 && box > 0) { val to = -(box * 0.0).toInt(); if (S.calm) st.scrollToItem(now, to) else { val info = st.layoutInfo.visibleItemsInfo.firstOrNull { it.index == now }; if (info != null) st.animateScrollBy(info.offset.toFloat(), tween(420, easing = FastOutSlowInEasing)) else st.scrollToItem(now, 0) } } }
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth()) { BoxWithConstraints { val h = maxHeight; val px = with(LocalDensity.current) { h.roundToPx() }; LaunchedEffect(px) { box = px }; val size = S.lyricSize * (if (wide) 1.15f else 1f)
            LazyColumn(Modifier.fillMaxSize().testTag("lyric-list").graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent { drawContent(); drawRect(Brush.verticalGradient(0f to Color.Transparent, 0.1f to Color.Black, 0.8f to Color.Black, 0.97f to Color.Transparent, 1f to Color.Transparent), blendMode = BlendMode.DstIn) }, st, PaddingValues(top = h * (if (l.synced) 0.34f else 0.1f), bottom = h * (if (l.synced) 0.6f else 0.2f))) {
                itemsIndexed(lines) { i, x -> val active = i == now && l.synced; val sz = size * if (x.bg) 0.72f else 1f; val k by animateFloatAsState(if (active || !l.synced || S.calm) 1f else 0.97f, tween(300), label = "k"); var menu by remember { mutableStateOf(false) }
                    Column(Modifier.fillMaxWidth().graphicsLayer { scaleX = k; scaleY = k; transformOrigin = TransformOrigin(0f, 0.5f); alpha = if (x.bg && !active) 0.78f else 1f }.tap(hold = { menu = true }) { x.start?.takeIf { l.synced }?.let { follow = true; P.seek(maxOf(0.0, it + off)) } }.padding(vertical = (sz * 0.3f).dp)) {
                        x.section?.let { T(it, 12, X, latte, Modifier.padding(top = 10.dp, bottom = 4.dp)) }
                        Row { if (Practice.lines?.contains(i) == true) Box(Modifier.padding(end = 8.dp).width(3.dp).height((sz * 1.1f).dp).background(rose, CircleShape)); Column { if (active && ink[i].timed && P.playing) Sung(ink[i], sz, off) else { val t = if (active) P.seconds - off else 0.0; Lit(ink[i], sz, active, i < now, !l.synced, t) } } }
                        Menu(menu, { menu = false }) { if (l.synced && x.start != null) { MenuItem("Practice this line", Icons.Rounded.Repeat) { menu = false; val b = lines.getOrNull(i + 1)?.start ?: (x.words?.lastOrNull()?.end ?: (x.start + 5)); follow = true; Practice.start(x.start + off - 0.25, b + off - 0.05, i..i) }; if (i + 1 < lines.size) MenuItem("Practice this line and the next", Icons.Rounded.RepeatOne) { menu = false; val b = lines.getOrNull(i + 2)?.start ?: ((lines[i + 1].start ?: x.start) + 5); follow = true; Practice.start(x.start + off - 0.25, b + off - 0.05, i..i + 1) } }; if (stored && LyricFix.mine(s.id)) MenuItem("Fix this line", Icons.Rounded.Edit) { menu = false; P.sheet = Sheet.FixLyrics(s, i) }; MenuItem("Share this line", Icons.Rounded.Share) { menu = false; share(x.text + "\n— " + s.title + " · " + s.artist) } } } } } }
            Practice.lines?.let { r -> Row(Modifier.align(Alignment.TopCenter).clip(CircleShape).background(mocha.copy(0.95f)).padding(start = 14.dp, end = 4.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) { Ic(Icons.Rounded.Repeat, 17, rose); T(if (r.first == r.last) "Line ${r.first + 1}" else "Lines ${r.first + 1}–${r.last + 1}", 13.5, B); listOf(0.5f, 0.75f, 1f).forEach { v -> Box(Modifier.height(32.dp).clip(CircleShape).background(if (P.speed == v) rose else Color.Transparent).tap("$v×") { P.speed(v) }.padding(horizontal = 9.dp), Alignment.Center) { T("$v×".replace(".0×", "×"), 12.5, X, if (P.speed == v) com.cukees.brew.ink else latte) } }; IconBtn("Stop practising", { Practice.stop() }, size = 40) { Ic(Icons.Rounded.Close, 18) } } }
            if (l.synced && follow) { val nx = lines.getOrNull(now + 1)?.start; val before = if (now < 0) 0.0 else lines[now].words?.lastOrNull()?.end ?: nx ?: 0.0; if (nx != null && nx - before > 4) { val left = nx + off - P.seconds; if (left > 0 && left <= nx - before) Row(Modifier.align(Alignment.BottomStart).padding(bottom = 8.dp).clip(CircleShape).background(roast.copy(0.86f)).padding(10.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { for (i in 0 until 3) Box(Modifier.size(8.dp).clip(CircleShape).background(pale.copy(if (left > i) 1f else 0.25f))); T("${ceil(left).toInt()}s", 12) } } }
            if (l.synced && !follow && now >= 0) Pill("Back to the song", { follow = true }, Modifier.align(Alignment.BottomCenter).padding(bottom = 6.dp)) }
        Row(Modifier.fillMaxWidth().height(42.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { if (l.synced) Row(Modifier.height(40.dp).tap("Timing") { tuning = !tuning }.padding(end = 6.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) { Ic(Icons.Rounded.Tune, 18, pale); T(if (tuning) "Done" else "Timing", 13, B, pale) }
            if (tuning) { Spacer(Modifier.weight(1f)); fun set(v: Double) { adj = (v * 10).roundToInt() / 10.0; Prefs.put("lyric-offset-" + s.id, adj); Haptics.tick() }; IconBtn("Lyrics earlier", { set(max(-10.0, adj - 0.1)) }) { Ic(Icons.Rounded.RemoveCircleOutline, 24) }; T("%+.1f s".format(adj), 15, B, m = Modifier.tap("Reset lyric timing") { set(0.0) }); IconBtn("Lyrics later", { set(min(10.0, adj + 0.1)) }) { Ic(Icons.Rounded.AddCircleOutline, 24) } }
            else { if (stored && LyricFix.mine(s.id) && !P.guest && !P.sample) IconBtn("Fix lyrics", { P.sheet = Sheet.FixLyrics(s) }) { Ic(Icons.Rounded.Edit, 20, pale) }; if (l.synced && l.wordly && !P.visitor && !s.host) IconBtn("Rhythm game", { P.game = GameOpen(s) }) { Ic(Icons.Rounded.SportsEsports, 22, pale) }; IconBtn("Share lyrics as a picture", { P.sheet = Sheet.LyricCard(s) }) { Ic(Icons.Rounded.FormatQuote, 22, pale) }; Spacer(Modifier.weight(1f)); T(found ?: if (l.synced && now >= 0) "${now + 1} / ${lines.size}" else "", 12, W, latte) } }
    }
}
@Composable private fun Lit(i: Inked, sz: Float, active: Boolean, past: Boolean, plain: Boolean, t: Double) { if (i.lead.any { it.t.isNotBlank() }) Text(i.text(i.lead, active, past, plain, t), style = font(sz, X)); if (i.aside.isNotEmpty()) Text(i.text(i.aside, active, past, plain, t), style = font(sz * 0.62f, B), modifier = Modifier.padding(top = 3.dp).graphicsLayer { alpha = 0.9f }) }
/** the line being sung, filled letter by letter with the song */
@Composable private fun Sung(i: Inked, sz: Float, off: Double) { var t by remember { mutableDoubleStateOf(P.precise - off) }; LaunchedEffect(off) { while (true) withFrameNanos { t = P.precise - off } }; Lit(i, sz, true, false, false, t) }
fun share(t: String) { app.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, t), null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
fun shareFile(f: java.io.File, type: String) { val u = androidx.core.content.FileProvider.getUriForFile(app, "com.cukees.brew.files", f); app.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = android.content.ClipData.newRawUri(null, u) }, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)) }

/** music videos you linked on this phone */
object Videos { var rev by mutableIntStateOf(0); private val dir by lazy { java.io.File(app.filesDir, "videos").also { it.mkdirs() } }; fun file(id: String): java.io.File? { rev; return java.io.File(dir, BrewFiles.safe(id) + ".mp4").takeIf { it.exists() } }
    fun link(id: String, u: android.net.Uri) = go { P.say("Linking the video…"); val ok = withContext(IO) { runCatching { val f = java.io.File(dir, BrewFiles.safe(id) + ".new"); app.contentResolver.openInputStream(u)!!.use { i -> f.outputStream().use { i.copyTo(it) } }; f.renameTo(java.io.File(dir, BrewFiles.safe(id) + ".mp4")) }.getOrDefault(false) }; rev++; if (ok) { S.video = true; P.say("Music video linked on this phone") } else P.say("Couldn't link the video. Check the free space.") }
    fun unlink(id: String) { file(id)?.delete(); rev++; P.say("Video unlinked") } }

// ---------------------------------------------------------------- beat corner
object BeatLab {
    class Answer(val bpm: Double, val key: String, val camelot: String); val kept = HashMap<String, Answer>()
    private fun fft(re: FloatArray, im: FloatArray) { val n = re.size; var j = 0; for (i in 1 until n) { var b = n shr 1; while (j and b != 0) { j = j xor b; b = b shr 1 }; j = j xor b; if (i < j) { val a = re[i]; re[i] = re[j]; re[j] = a; val c = im[i]; im[i] = im[j]; im[j] = c } }; var len = 2; while (len <= n) { val an = -2 * PI / len; val wr = cos(an).toFloat(); val wi = sin(an).toFloat(); var i = 0; while (i < n) { var cr = 1f; var ci = 0f; for (k in 0 until len / 2) { val a = i + k; val b = a + len / 2; val xr = re[b] * cr - im[b] * ci; val xi = re[b] * ci + im[b] * cr; re[b] = re[a] - xr; im[b] = im[a] - xi; re[a] += xr; im[a] += xi; val t = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = t }; i += len }; len = len shl 1 } }
    private inline fun spectra(x: FloatArray, size: Int, hop: Int, each: (FloatArray) -> Unit) { val w = FloatArray(size) { (0.5 - 0.5 * cos(2 * PI * it / size)).toFloat() }; val re = FloatArray(size); val im = FloatArray(size); val m = FloatArray(size / 2); var at = 0; while (at + size <= x.size) { for (i in 0 until size) { re[i] = x[at + i] * w[i]; im[i] = 0f }; fft(re, im); for (i in m.indices) m[i] = sqrt(re[i] * re[i] + im[i] * im[i]); each(m); at += hop } }
    suspend fun look(s: Song): Answer? { kept[s.id]?.let { return it }; val f = MyMusic.file(s.id) ?: Downloads.file(s.id) ?: return null; return withContext(Dispatchers.Default) { val d = Decode.length(f); if (d < 5) return@withContext null; val from = if (d > 60) d * 0.2 else 0.0; val out = ArrayList<FloatArray>(); var acc = 0.0; var n = 0; var pos = 0.0; val buf = FloatArray(4096); var q = 0
        Decode.run(f, from, min(d, from + 75)) { a, c, ch, r, _ -> var i = 0; while (i < c) { var v = 0f; for (k in 0 until ch) if (i + k < c) v += a[i + k]; acc += v / ch / 32768.0; n++; pos += 11025.0 / r; if (pos >= 1) { pos -= 1; buf[q++] = (acc / n).toFloat(); acc = 0.0; n = 0; if (q == buf.size) { out.add(buf.copyOf()); q = 0 } }; i += ch }; true }
        val x = FloatArray(out.size * 4096); out.forEachIndexed { i, b -> b.copyInto(x, i * 4096) }; val t = tempo(x) ?: return@withContext null; val k = key(x); Answer(t, k?.first ?: "", k?.second ?: "") }?.also { kept[s.id] = it } }
    private fun tempo(x: FloatArray): Double? { val r = 11025.0 / 64; val rise = ArrayList<Float>(); var before: FloatArray? = null; spectra(x, 512, 64) { m -> val l = FloatArray(m.size) { ln(1 + m[it]) }; before?.let { b -> var s = 0f; for (i in 1 until l.size) s += max(0f, l[i] - b[i]); rise.add(s) }; before = l }; if (rise.size < r * 4) return null
        val w = (r * 0.4).toInt(); val sum = FloatArray(rise.size + 1); for (i in rise.indices) sum[i + 1] = sum[i] + rise[i]; val e = FloatArray(rise.size) { val a = max(0, it - w); val b = min(rise.size, it + w); max(0f, rise[it] - (sum[b] - sum[a]) / (b - a)) }; val far = min(e.size - 1, (r * 8.2).toInt()); val ac = DoubleArray(far + 2); for (lag in 1..far) { var v = 0.0; for (i in 0 until e.size - lag) v += e[i] * e[i + lag]; ac[lag] = v / (e.size - lag) }; if ((ac.maxOrNull() ?: 0.0) <= 0) return null
        fun at(l: Double): Double { val i = l.toInt(); return if (i + 1 < ac.size) ac[i] + (ac[i + 1] - ac[i]) * (l - i) else 0.0 }; var best = 0.0; var bs = 0.0; for (st in 0..2400) { val bpm = 60 + st * 0.05; val lag = r * 60 / bpm; var s = 0.0; for (k in 1..8) s += at(lag * k) * if (k == 4 || k == 8) 1.3 else 1.0; val t = log2(bpm / 118); s *= exp(-0.5 * t * t / 0.45); if (s > bs) { bs = s; best = bpm } }; return if (abs(best - Math.round(best)) < 0.26) Math.round(best).toDouble() else Math.round(best * 10) / 10.0 }
    private fun key(x: FloatArray): Pair<String, String>? { val ch = DoubleArray(12); val w = 11025.0 / 8192; spectra(x, 8192, 4096) { m -> val c = DoubleArray(12); for (i in 2 until m.size - 1) if (m[i] > m[i - 1] && m[i] >= m[i + 1]) { val f = i * w; if (f < 60 || f > 2100) continue; val n = 69 + 12 * log2(f / 440); val near = Math.round(n); if (abs(n - near) > 0.35) continue; c[(((near % 12) + 12) % 12).toInt()] += sqrt(m[i].toDouble()) }; val t = c.max(); if (t > 0) for (i in 0 until 12) ch[i] += c[i] / t }; if (ch.none { it > 0 }) return null
        val ma = doubleArrayOf(6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88); val mi = doubleArrayOf(6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17); fun like(p: DoubleArray, k: Int): Double { val a = DoubleArray(12) { ch[(it + k) % 12] }; val x1 = a.average(); val x2 = p.average(); var t = 0.0; var u = 0.0; var v = 0.0; for (i in 0 until 12) { t += (a[i] - x1) * (p[i] - x2); u += (a[i] - x1).pow(2); v += (p[i] - x2).pow(2) }; return if (u > 0) t / sqrt(u * v) else 0.0 }
        var bk = 0; var small = false; var bv = -2.0; for (k in 0 until 12) { val a = like(ma, k); val b = like(mi, k); if (a > bv) { bv = a; bk = k; small = false }; if (b > bv) { bv = b; bk = k; small = true } }; val n = if (small) listOf("C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "G♯", "A", "B♭", "B") else listOf("C", "D♭", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"); val wh = if (small) listOf(5, 12, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10) else listOf(8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1); return n[bk] + (if (small) " minor" else " major") to "${wh[bk]}" + if (small) "A" else "B" }
}
object Click { var on by mutableStateOf(false); private var t: AudioTrack? = null
    fun start(bpm: Double) { stop(); if (bpm < 20) return; P.pause(); val beat = (44100 * 60 / bpm).toInt(); val b = ShortArray(beat * 4); for (k in 0 until 4) { val f = if (k == 0) 1760.0 else 1175.0; for (i in 0 until min(beat, 1800)) b[k * beat + i] = (sin(i / 44100.0 * f * 2 * PI) * exp(-i / 320.0) * 18000).toInt().toShort() }
        t = AudioTrack.Builder().setAudioAttributes(android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_MEDIA).build()).setAudioFormat(AudioFormat.Builder().setSampleRate(44100).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build()).setBufferSizeInBytes(b.size * 2).setTransferMode(AudioTrack.MODE_STATIC).build().apply { write(b, 0, b.size); setLoopPoints(0, b.size, -1); play() }; on = true; BrewSounds.other = { stop() } }
    fun stop() { t?.let { runCatching { it.stop() }; it.release() }; t = null; on = false } }
@Composable fun BeatCorner() { val s = P.current; var a by remember { mutableStateOf<BeatLab.Answer?>(null) }; var bpm by remember { mutableDoubleStateOf(120.0) }; var looking by remember { mutableStateOf(true) }; var taps by remember { mutableStateOf<List<Long>>(emptyList()) }; var bars by remember { mutableIntStateOf(4) }
    LaunchedEffect(s?.id) { looking = true; a = s?.let { BeatLab.look(it) }; a?.let { bpm = it.bpm }; looking = false }; DisposableEffect(Unit) { onDispose { Click.stop() } }; fun set(v: Double) { if (v in 30.0..320.0) { bpm = Math.round(v * 10) / 10.0; Haptics.tick(); if (Click.on) Click.start(bpm) } }
    Column(Modifier.fillMaxWidth().padding(20.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) { T("Beat corner", 19, X); Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Panel(Modifier.weight(1f), 2) { Note("Tempo"); if (looking) CircularProgressIndicator(Modifier.size(44.dp), rose) else Title(if (bpm % 1 == 0.0) "${bpm.toInt()}" else "$bpm", 42, rose) }; Panel(Modifier.weight(1f), 2) { Note("Key"); if (looking) CircularProgressIndicator(Modifier.size(44.dp), rose) else { T(a?.key?.ifEmpty { null } ?: "–", 22, X); T(a?.camelot ?: " ", 14, B, latte) } } }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Pill("Half", { set(bpm / 2) }, Modifier.weight(1f), false); Pill("Double", { set(bpm * 2) }, Modifier.weight(1f), false); Pill("Tap", { val n = System.currentTimeMillis(); taps = ((if (taps.isNotEmpty() && n - taps.last() > 2000) emptyList() else taps) + n).takeLast(9); if (taps.size > 2) set(Math.round(60000.0 * (taps.size - 1) / (n - taps.first())).toDouble()) }, Modifier.weight(1f), false) }
        Pill(if (Click.on) "Stop the metronome" else "Metronome", { if (Click.on) Click.stop() else Click.start(bpm) }, Modifier.fillMaxWidth(), Click.on, Icons.Rounded.Timer, h = 50)
        Panel { T("Loop a part", 16, X); Chips(listOf("1", "2", "4", "8", "16"), "$bars") { bars = it.toInt() }; if (Practice.on) Pill("Stop the loop", { Practice.stop() }, Modifier.fillMaxWidth()) else Pill("Loop $bars bars from here", { val x = P.precise; Practice.start(x, min(P.duration - 0.15, x + bars * 240 / bpm)) }, Modifier.fillMaxWidth(), false, enabled = s != null) }
        if (!looking && a == null) T("Tempo and key need the song's file on this phone. Tap the tempo yourself instead.", 13, W, latte, align = TextAlign.Center) } }
