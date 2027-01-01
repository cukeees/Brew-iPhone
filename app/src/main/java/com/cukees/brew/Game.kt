package com.cukees.brew

import android.os.SystemClock
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.*
import kotlin.math.*

/** The rhythm game: four lanes, arrows falling to a line. The notes come from the computer's own code, so a song has the same arrows everywhere. */
class TapGame(val song: Song) {
    class Note(val t: Double, val lane: Int, val word: String, val part: String, val line: Int, val last: Boolean, val all: Int) { var hit = ' ' }
    class Pop(val lane: Int, val at: Long, val great: Boolean, val good: Boolean)
    var stage by mutableStateOf("loading"); var why by mutableStateOf(""); var score by mutableIntStateOf(0); var combo by mutableIntStateOf(0); var say by mutableStateOf(""); var sayLane by mutableIntStateOf(0); var newBest by mutableStateOf(false); var strip by mutableStateOf<List<Int>>(emptyList()); var ahead: List<Int> = emptyList(); var hits by mutableIntStateOf(0)
    var top = 0; var good = 0; var fine = 0; var missed = 0; var before = 0; var all: List<Note> = emptyList(); var notes: List<Note> = emptyList(); private var lines = ArrayList<ArrayList<Int>>(); private var at = -1; val offs = ArrayList<Double>(); var first = 0; val pops = ArrayList<Pop>()
    private var going = false; private var settled = false; private var lead = 0L; private var last = 0.0; private var reported = 0L; private var leftOver = 0L
    val times get() = min(4, 1 + combo / 10); val travel get() = when (Prefs.str("brewGameSpeed", "normal")) { "slow" -> 2.0; "fast" -> 1.1; else -> 1.5 }; private val shift get() = Prefs.dbl("brewGameOff") / 1000
    val best get() = Prefs.obj("brewGameBest")[song.id].int; val accuracy get() = if (notes.isEmpty()) 0.0 else (good + fine / 2.0) / notes.size; val points get() = (accuracy * 10000).roundToInt(); val lean get() = if (offs.size < 12) 0 else (offs.sorted()[offs.size / 2] * 100).roundToInt() * 10
    val spread: IntArray? get() = if (offs.size < 12) null else IntArray(21).also { h -> offs.forEach { h[((it * 1000 / 15).roundToInt() + 10).coerceIn(0, 20)]++ } }
    val part get() = if (notes.size < 2) 0f else ((last - shift - notes.first().t) / (notes.last().t - notes.first().t)).toFloat().coerceIn(0f, 1f)
    private fun clock() = SystemClock.uptimeMillis()
    suspend fun load() {
        val raw = runCatching { Lyrics.raw(song) }.getOrNull()?.parseObj(); val m = raw?.get("model") as? JsonObject; if (m == null || m["kind"].str != "word") { why = "The game needs word-timed lyrics for this song."; stage = "failed"; return }
        val a = linkedMapOf<String, Any?>("id" to song.id, "title" to song.title, "artist" to song.artist, "lyrics" to m, "lyricsOffset" to P.offset(song)); raw["sylTap"]?.takeIf { it !is JsonNull }?.let { a["sylTap"] = it }
        val made = Js.call("game-notes", "brewNotes", j(a).toString())?.let { runCatching { Json.parseToJsonElement(it).jsonArray }.getOrNull() }?.mapNotNull { n -> val x = n.list; if (x.size != 6 || x[1].int !in 0..3) null else x } ?: emptyList()
        if (made.size < 4) { why = "There are too few words in this song's lyrics to make a game."; stage = "failed"; return }
        all = made.sortedBy { it[0].num }.mapIndexed { i, x -> Note(x[0].num, x[1].int, x[2].str, x[3].str, x[4].int, x[5].int == 1, i) }; lines = ArrayList(); val place = HashMap<Int, Int>(); var loose = -1
        all.forEachIndexed { i, n -> if (n.line >= 0) { val k = place[n.line]; if (k != null) lines[k].add(i) else { place[n.line] = lines.size; lines.add(arrayListOf(i)) } } else if (loose >= 0 && n.t - all[lines[loose].last()].t < 1 && lines[loose].size < 12) lines[loose].add(i) else { loose = lines.size; lines.add(arrayListOf(i)) } }; thin(); stage = "start"
    }
    private fun thin() { notes = if (Prefs.str("brewGameLevel", "easy") == "all") all else { var t = -9.0; all.filter { n -> (n.t - t >= 0.27).also { if (it) t = n.t } } } }
    fun start(wait: Long = 2600) { thin(); score = 0; combo = 0; top = 0; good = 0; fine = 0; missed = 0; first = 0; newBest = false; say = ""; all.forEach { it.hit = ' ' }; offs.clear(); pops.clear(); at = -1; strip = emptyList(); ahead = emptyList(); before = best; going = false; settled = false; last = 0.0; reported = 0
        if (P.current?.id != song.id || !P.loaded) { P.start(listOf(song), 0, 0.0, false); P.source = "Rhythm game" } else { P.pause(); P.seek(0.0) }; if (P.speed != 1f) P.speed(1f); lead = clock() + wait; stage = "play" }
    fun now(c: Long = clock()): Double { if (!going) return (c - lead) / 1000.0; val v = P.precise; if (!settled) { if (v < 3) settled = true else return 0.0 }; return v - (clock() - c) / 1000.0 * (if (P.playing) 1 else 0) }
    val countdown get() = if (going) 0 else max(0, ceil((lead - clock()) / 870.0).toInt())
    fun step(): Double {
        if (stage != "play") return 0.0; val c = clock(); if (!going && c >= lead) { going = true; P.resume() }; val s = now(); val t = s - shift; if (going && (P.current?.id != song.id || (settled && s < last - 4))) { finish(); return t }; if (settled) last = s
        while (first < notes.size && (notes[first].hit != ' ' || notes[first].t < t - OKAY)) { val n = notes[first]; if (n.hit == ' ') { n.hit = 'm'; missed++; combo = 0; say = "miss"; sayLane = n.lane; hits++ }; first++ }
        var k = max(0, at); while (k + 1 < lines.size && all[lines[k + 1].first()].t - 1.6 <= t && all[lines[k].last()].t + 0.2 <= t) k++; if (k != at && k in lines.indices) { at = k; ahead = lines.getOrNull(k + 1) ?: emptyList<Int>(); strip = lines[k] }
        if (c - reported > 1200) { reported = c; Duels.points(points, combo, if (notes.isEmpty()) 0 else first * 100 / notes.size) }; if (first >= notes.size && notes.isNotEmpty() && t > notes.last().t + 1.6) finish(); return t
    }
    fun tap(lane: Int, c: Long) { if (stage != "play") return; val t = now(c) - shift; var pick: Note? = null; var near = 9.0; var i = first; while (i < notes.size && notes[i].t <= t + OKAY) { val n = notes[i]; val d = abs(n.t - t); if (n.hit == ' ' && n.lane == lane && d < near) { near = d; pick = n }; i++ }
        val n = pick; if (n == null || near > OKAY) { pops.add(Pop(lane, c, false, false)); return }; val great = near <= PERFECT; n.hit = if (great) 'p' else 'o'; offs.add(t - n.t); val was = times; if (great) good++ else fine++; combo++; top = max(top, combo); score += (if (great) 300 else 100) * times; say = if (great) "perfect" else if (t > n.t) "late" else "early"; sayLane = lane; hits++; pops.add(Pop(lane, clock(), great, true)); if (times > was) Haptics.heavy() else if (great) Haptics.tick() }
    fun pause() { if (stage != "play") return; stage = "pause"; leftOver = max(600, lead - clock()); P.pause() }
    fun resume() { stage = "play"; if (going) { val b = max(0.0, P.precise - 1.2); P.seek(b); last = b; notes.forEach { if (it.hit == 'm' && it.t > b) { it.hit = ' '; missed-- } }; first = 0; P.resume() } else lead = clock() + leftOver }
    private fun finish() { notes.forEach { if (it.hit == ' ') { it.hit = 'm'; missed++ } }; if (score > best) { newBest = true; Prefs.put("brewGameBest", JsonObject(Prefs.obj("brewGameBest") + (song.id to j(score))).toString()) }; stage = "end"; Haptics.success(); Duels.finished(points) }
    companion object { const val PERFECT = 0.085; const val OKAY = 0.17 }
}
private val lanesC = listOf(Color(1f, 0.5f, 0.71f), Color(1f, 0.7f, 0.42f), Color(0.95f, 0.89f, 0.83f), Color(0.79f, 0.63f, 1f))
private val arrowPath = Path().apply { listOf(0f to -0.47f, 0.47f to 0.01f, 0.215f to 0.01f, 0.215f to 0.45f, -0.215f to 0.45f, -0.215f to 0.01f, -0.47f to 0.01f).forEachIndexed { i, (x, y) -> if (i == 0) moveTo(x, y) else lineTo(x, y) }; close() }
@Composable fun GamePage(open: GameOpen) {
    val g = remember(open) { TapGame(open.song) }; val duel = Duels.duel?.takeIf { it.song.id == open.song.id }; val close = { g.pause(); Duels.left(); P.game = null }; var level by remember { mutableStateOf(Prefs.str("brewGameLevel", "easy")) }; var speed by remember { mutableStateOf(Prefs.str("brewGameSpeed", "normal")) }; var off by remember { mutableIntStateOf(Prefs.dbl("brewGameOff").toInt()) }; var fixed by remember { mutableStateOf(false) }; val view = LocalView.current
    val tint = P.aura?.takeIf { P.current?.id == open.song.id }?.color; val colors = remember(tint) { if (tint == null) lanesC else listOf(tint) + lanesC.drop(1) }
    DisposableEffect(Unit) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }; BackHandler { if (g.stage == "play") g.pause() else close() }
    LaunchedEffect(g) { if (Together.id != null) { g.why = "Leave the listening session first."; g.stage = "failed" } else g.load(); if (g.stage == "failed") Duels.left() }
    LaunchedEffect(duel?.state, g.stage) { if (duel?.state == 1 && g.stage == "start") { fixed = false; g.start(max(1500, duel.startAt - SystemClock.elapsedRealtime())) } }; LaunchedEffect(Notes.front) { }
    var frame by remember { mutableLongStateOf(0L) }; var t by remember { mutableDoubleStateOf(0.0) }; LaunchedEffect(g) { while (true) withFrameNanos { frame = it; if (g.stage == "play") t = g.step() } }; val fingers = remember { mutableStateMapOf<Long, Int>() }; val m = rememberTextMeasurer(64); val word = font(17, X, Color.White)
    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(colors[0].copy(0.34f).compositeOver(hex(0x1a110d)), hex(0x1a110d), hex(0x110b08)))).testTag("game")) {
        Canvas(Modifier.fillMaxSize().testTag("board").pointerInput(g) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(); val road = min(size.width.toFloat(), 520.dp.toPx()); val left = (size.width - road) / 2; for (c in e.changes) { if (c.changedToDownIgnoreConsumed()) { val l = ((c.position.x - left) / (road / 4)).toInt().coerceIn(0, 3); fingers[c.id.value] = l; g.tap(l, c.uptimeMillis) }; if (c.changedToUpIgnoreConsumed()) fingers.remove(c.id.value); c.consume() } } } }) {
            frame; val road = min(size.width, 520.dp.toPx()); val left = (size.width - road) / 2; val hit = size.height - max(130.dp.toPx(), size.height * 0.17f); val w = road / 4; val side = 76.dp.toPx(); fun x(l: Int) = left + (l + 0.5f) * w
        val clock = SystemClock.uptimeMillis()
            for (l in 0 until 4) { drawRect(Brush.verticalGradient(listOf(Color.Transparent, colors[l].copy(0.14f))), Offset(left + l * w + 3, 0f), Size(w - 6, size.height)); if (fingers.containsValue(l)) drawRect(Brush.verticalGradient(0.45f to Color.Transparent, 1f to colors[l].copy(0.42f)), Offset(left + l * w + 3, 0f), Size(w - 6, size.height)) }; drawLine(Color.White.copy(0.16f), Offset(left, hit), Offset(left + road, hit), 2.dp.toPx())
            fun arrow(l: Int, at: Offset, k: Float, fill: Boolean, a: Float) { val z = side * 0.72f * k; val turn = floatArrayOf(-90f, 180f, 0f, 90f)[l]; withTransform({ translate(at.x, at.y); rotate(turn, Offset.Zero); scale(z, z, Offset.Zero) }) { drawPath(arrowPath, if (fill) Color.White.copy(0.85f * a) else colors[l].copy(0.6f * a), style = Stroke((if (fill) 6.dp.toPx() else 4.dp.toPx()) / z, join = StrokeJoin.Round)); if (fill) drawPath(arrowPath, colors[l].copy(a)) } }
            for (l in 0 until 4) { val p = g.pops.lastOrNull { it.lane == l }; val k = p?.let { 1f + (if (it.good) 0.2f else 0.08f) * (1 - (clock - it.at) / 180f).coerceIn(0f, 1f) } ?: 1f; arrow(l, Offset(x(l), hit), k, false, 1f) }
            if (g.stage == "play") { var i = max(0, g.first - 8); while (i < g.notes.size && g.notes[i].t <= t + g.travel) { val n = g.notes[i++]; if (n.hit == 'p' || n.hit == 'o') continue; val y = hit - ((n.t - t) / g.travel).toFloat() * (hit + side); if (y > size.height + side) continue; val a = if (n.hit == 'm') 0.35f else 1f; arrow(n.lane, Offset(x(n.lane), y), 1f, true, a); val tl = m.measure(n.word, word, maxLines = 1); val o = Offset(x(n.lane) - tl.size.width / 2, y - tl.size.height / 2); drawText(tl, hex(0x150c0a).copy(a), o, drawStyle = Stroke(5.dp.toPx(), join = StrokeJoin.Round)); drawText(tl, Color.White.copy(a), o, drawStyle = Fill) }
                if (!S.calm) g.pops.forEach { p -> val q = (clock - p.at) / 300f; if (p.good && q in 0f..1f) { drawCircle(colors[p.lane].copy((1 - q) * 0.9f), (21 + 42 * q) * density, Offset(x(p.lane), hit), style = Stroke(4.dp.toPx() * (1 - q * 0.5f))); arrow(p.lane, Offset(x(p.lane), hit), 1 + (if (p.great) 0.55f else 0.25f) * q, true, 1 - q) } }; while (g.pops.size > 40) g.pops.removeAt(0)
                val n = g.countdown; if (n in 1..3) { val tl = m.measure("$n", font(110, FontWeightN, Color.White, Bagel)); drawText(tl, topLeft = Offset(center.x - tl.size.width / 2, size.height * 0.3f)) }; drawRect(colors[0].copy(0.8f), Offset(0f, size.height - 4.dp.toPx()), Size(size.width * g.part, 4.dp.toPx())) } }
        if (g.stage == "play" && g.say.isNotEmpty()) BoxWithConstraints(Modifier.fillMaxSize()) { val road = minOf(maxWidth, 520.dp); T(g.say, 15, X, if (g.say == "perfect") rose else if (g.say == "miss") Color.Gray else Color.White, Modifier.offset((maxWidth - road) / 2 + road / 4 * g.sayLane, maxHeight - maxOf(130.dp, maxHeight * 0.17f) - 76.dp).width(road / 4), align = TextAlign.Center) }
        Column(Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = 18.dp, vertical = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) { val light = hex(0xfff2e6)
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { if (g.stage == "play") Box(Modifier.size(44.dp).clip(CircleShape).background(Color.White.copy(0.1f)).testTag("game-pause").tap("Pause") { g.pause() }, Alignment.Center) { Ic(Icons.Rounded.Pause, 24, light) }; Column(Modifier.weight(1f)) { T(open.song.title, 15, X, light, lines = 1); T(open.song.artist, 12.5, W, light.copy(0.7f), lines = 1) }; Column(horizontalAlignment = Alignment.End) { T("%,d".format(g.score), 20, X, light); if (g.combo > 4) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { if (g.times > 1) T("×${g.times}", 12.5, X, ink, Modifier.background(colors[0], CircleShape).padding(horizontal = 7.dp)); T("${g.combo}", 13, X, colors[0]) } } }
            duel?.takeIf { it.state > 0 }?.let { d -> Row(Modifier.fillMaxWidth().clip(CircleShape).background(Color.Black.copy(0.45f)).border(1.5.dp, if (d.me >= d.them) rose else Color.White.copy(0.25f), CircleShape).padding(horizontal = 14.dp, vertical = 8.dp), Arrangement.SpaceBetween) { T("You  %,d".format(d.me), 15, X, light); T((if (d.themLeft) "—" else "%,d".format(d.them)) + "  @${d.who}", 15, X, light) } }
            if (g.stage == "play" && g.strip.isNotEmpty()) { g.hits; Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Color.Black.copy(0.32f)).padding(horizontal = 14.dp, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) { androidx.compose.material3.Text(buildAnnotatedString { g.strip.forEach { i -> val n = g.all[i]; withStyle(SpanStyle(when (n.hit) { 'p' -> colors[0]; 'o' -> colors[1]; 'm' -> Color.White.copy(0.28f); else -> Color.White })) { append(n.part + if (n.last) " " else "") } } }, style = font(21, X), textAlign = TextAlign.Center, maxLines = 2); T(g.ahead.joinToString("") { g.all[it].part + if (g.all[it].last) " " else "" }, 14, B, Color.White.copy(0.4f), lines = 1) } } }
        if (g.stage != "play") Box(Modifier.fillMaxSize().background(Color.Black.copy(if (g.stage == "loading") 0f else 0.4f)).safeDrawingPadding().padding(22.dp), Alignment.Center) { if (g.stage == "loading") CircularProgressIndicator(color = rose) else Column(Modifier.widthIn(max = 420.dp).fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(hex(0x241813)).verticalScroll(rememberScrollState()).padding(22.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) { val light = hex(0xfff2e6); @Composable fun x(s: String, n: Number = 14) = T(s, n, W, light.copy(0.78f), align = TextAlign.Center)
        val full = Modifier.fillMaxWidth()
            when (g.stage) {
                "failed" -> { x(g.why, 16); Pill("Back", close, full) }
                "start" -> if (duel != null) { T(if (duel.state == 0) "Waiting for @${duel.who}…" else "Get ready…", 21, X, light, align = TextAlign.Center); if (duel.state == 0) { x("They see your invitation now, for 10 minutes. The game starts by itself when they say yes."); Pill("Take it back", { Duels.left() }, full, false) } }
                    else { T("Rhythm game", 23, X, light); x("Tap a lane when its arrow reaches the line."); if (g.best > 0) x("Your best: %,d".format(g.best)); Chips(listOf("Relaxed", "Every syllable"), if (level == "all") "Every syllable" else "Relaxed") { level = if (it == "Relaxed") "easy" else "all"; Prefs.put("brewGameLevel", level) }; Chips(listOf("slow", "normal", "fast"), speed) { speed = it; Prefs.put("brewGameSpeed", it) }
                        Row(verticalAlignment = Alignment.CenterVertically) { T("Timing", 14, B, light, Modifier.padding(end = 8.dp)); IconBtn("Earlier", { off -= 10; Prefs.put("brewGameOff", off.toDouble()) }) { Ic(Icons.Rounded.RemoveCircleOutline, 22, light) }; T("$off ms", 14, B, light); IconBtn("Later", { off += 10; Prefs.put("brewGameOff", off.toDouble()) }) { Ic(Icons.Rounded.AddCircleOutline, 22, light) } }
                        Pill("Play", { fixed = false; g.start() }, full, h = 50, tag = "game-play"); if (!P.visitor && !P.sample) Pill("Duel a friend", { P.sheet = Sheet.Profile("duel") }, full, false); Pill("Back", close, full, false) }
                "pause" -> { T("Paused", 23, X, light); Pill("Go on", { g.resume() }, full); if (duel == null) Pill("Start again", { g.start() }, full, false); Pill("Stop", close, full, false) }
                else -> { T(if (duel != null) (if (duel.themLeft) "@${duel.who} left" else if (!duel.themDone) "Waiting for @${duel.who}…" else if (duel.me > duel.them) "You win!" else if (duel.me == duel.them) "A draw!" else "@${duel.who} wins") else if (g.newBest) "New best!" else "Well played", 24, X, if (g.newBest || duel != null && duel.me >= duel.them) rose else light, align = TextAlign.Center); Title("%,d".format(g.score), 46, light); x("${(g.accuracy * 100).roundToInt()} % · ${g.good} perfect · ${g.fine} okay · ${g.missed} missed · longest row ${g.top}"); if (!g.newBest && g.before > 0) x("Your best: %,d".format(g.before))
                    g.spread?.let { h -> val mx = max(1, h.max()); Canvas(Modifier.fillMaxWidth().height(60.dp)) { val bw = size.width / 21; h.forEachIndexed { i, v -> drawRoundRect(if (abs(i - 10) <= 5) rose else hex(0xffb36b), Offset(i * bw + 2, size.height * (1 - v / mx.toFloat())), Size(bw - 4, size.height * v / mx + 2), CornerRadius(6f)) } }; Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { x("early", 12); x("late", 12) } }
                    val lean = g.lean; if (abs(lean) >= 20 && !fixed) { x("You tap about ${abs(lean)} ms ${if (lean > 0) "late" else "early"}."); Pill("Fix it for me", { off += lean; Prefs.put("brewGameOff", off.toDouble()); fixed = true; P.say("Timing set to $off ms") }, full, false) }
                    if (duel == null) Pill("Again", { fixed = false; g.start() }, full); Pill("Done", close, full, duel != null) }
            } } }
    }
    val own = rememberUpdatedState(g); DisposableEffect(Unit) { val o = androidx.lifecycle.LifecycleEventObserver { _, e -> if (e == androidx.lifecycle.Lifecycle.Event.ON_STOP) own.value.pause() }; val l = androidx.lifecycle.ProcessLifecycleOwner.get().lifecycle; l.addObserver(o); onDispose { l.removeObserver(o) } }
}
@Composable fun DuelPick(s: Song, close: () -> Unit) { var said by remember { mutableStateOf("") }; LaunchedEffect(Unit) { Friends.load() }; val sc = rememberCoroutineScope(); Column(Modifier.padding(20.dp), Arrangement.spacedBy(10.dp)) { T("Duel a friend", 20, X); Note("You both play the same song at the same moment. Whoever hits more of it wins."); val l = Friends.list; if (Friends.data == null) CircularProgressIndicator(color = rose) else if (l.isEmpty()) T("Add a friend first: the duel needs two.", 15); l.forEach { f -> Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(mocha).tap(f["username"].str) { sc.launch { val e = Duels.ask(f["id"].int, f["username"].str, s); if (e != null) said = e else close() } }.padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Face(f, 42); T("@" + f["username"].str, 16, B, m = Modifier.weight(1f)); if (f["live"] is JsonObject) T("Playing now", 12.5, W, rose) } }; if (said.isNotEmpty()) T(said, 14, W, rose) } }
