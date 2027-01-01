package com.cukees.brew

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.serialization.json.JsonObject
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

fun hex(v: Int) = Color(0xFF000000.toInt() or v)
/** the nine looks, the same as on the computer, the web and the iPhone */
enum class Look(val title: String, val blurb: String, val roast: Color, val rose: Color, val pale: Color, val cream: Color, val faded: Color, val latte: Color, val mocha: Color, val ink: Color, val glow: Color, val falls: List<String>, val fallColors: List<Color>) {
    brew("Brew", "Coffee & pink · cookies", hex(0x110b08), hex(0xff7fb5), hex(0xffa6cb), hex(0xf6ebdf), hex(0x8f7767), hex(0xc8b2a0), hex(0x2a1e18), hex(0x2a0f1c), hex(0x713646), listOf("cookie"), listOf(hex(0xd8a065))),
    midnight("Midnight", "Moons & stars", hex(0x0a0c17), hex(0xa9b8ff), hex(0xc9d3ff), hex(0xeceeff), hex(0x8189b8), hex(0xb6bde6), hex(0x1c2140), hex(0x0c1230), hex(0x2f3a7a), listOf("moon", "star", "sparkle"), listOf(hex(0xf6e7b4), hex(0xffd88a), hex(0xc9d3ff))),
    matcha("Matcha", "Leaves & blossoms", hex(0x0a110c), hex(0xa8e07a), hex(0xc8efa6), hex(0xeef4e6), hex(0x85977d), hex(0xbdcdb4), hex(0x1c2a20), hex(0x142208), hex(0x2f5a2a), listOf("leaf", "blossom", "leaf"), listOf(hex(0x86c25e), hex(0xf7f3e6), hex(0x5f9e40))),
    ocean("Ocean", "Fish & bubbles", hex(0x061216), hex(0xff9f87), hex(0xffc2b3), hex(0xe6f7f9), hex(0x6f9fa6), hex(0xa9d3d9), hex(0x133038), hex(0x2b0f08), hex(0x1f5a64), listOf("fish", "shell", "star"), listOf(hex(0xff9f87), hex(0xc8f4f2), hex(0xffb36b))),
    mono("Mono", "Rain & records", hex(0x0b0b0b), hex(0xf2f2f2), hex(0xffffff), hex(0xf4f4f4), hex(0x8c8c8c), hex(0xc4c4c4), hex(0x202020), hex(0x111111), hex(0x3a3a3a), listOf("drop", "record", "drop"), listOf(hex(0xe9e9e9), hex(0xbdbdbd), hex(0xffffff))),
    honey("Honey", "Bees & honey", hex(0x140d05), hex(0xffc23d), hex(0xffd97a), hex(0xfff6e2), hex(0xa89270), hex(0xe3cfa6), hex(0x2e200e), hex(0x2b1a02), hex(0x7a5214), listOf("bee", "drop", "flower"), listOf(hex(0xffc23d), hex(0xffb52e), hex(0xfff2cf))),
    sunset("Sunset", "Planes & clouds", hex(0x160a16), hex(0xff9d5c), hex(0xffc09a), hex(0xfff0e8), hex(0xa88a98), hex(0xe6c3c6), hex(0x321737), hex(0x2e0f05), hex(0x7a3550), listOf("plane", "sun", "cloud"), listOf(hex(0xfff4ec), hex(0xff9d5c), hex(0xf3d6ea))),
    arcade("Arcade", "Pixel hearts & coins", hex(0x08061a), hex(0x3df0ff), hex(0x9ef8ff), hex(0xecfcff), hex(0x7c8ab3), hex(0xb3c9e8), hex(0x1a163f), hex(0x021c22), hex(0x2c2a7a), listOf("pixelHeart", "coin", "pixelStar"), listOf(hex(0xff4fd8), hex(0xffd23d), hex(0x3df0ff))),
    milk("Milk", "Light · milk & cookies", hex(0xfbf4ea), hex(0xc2336f), hex(0xa82a5e), hex(0x2f1d15), hex(0x86705f), hex(0x6a5445), hex(0xf0e2d2), hex(0xfff7ef), hex(0xffd9e6), listOf("cookie"), listOf(hex(0xd8a065)));
    val light get() = this == milk
    companion object {
        val now: Look get() = entries.firstOrNull { it.name == S.look } ?: brew
        fun pick(l: Look) { S.look = l.name; S.lookAt = now(); Haptics.tap(); if (P.own) MyMusic.soon() }
        fun toSync(): JsonObject? = if (S.lookAt > 0 && S.lookAt > S.lookSent) jo("th" to S.look, "at" to S.lookAt, "sa" to S.sky) else null
        fun take(d: JsonObject) { val t = d["th"].str; val at = d["at"].num; if (entries.none { it.name == t } || at <= S.lookAt) return; S.look = t; S.lookAt = at; S.lookSent = at; d["sa"].strOrNull?.let { S.sky = it } }
        private fun now() = System.currentTimeMillis().toDouble()
    }
}
val roast get() = Look.now.roast; val rose get() = Look.now.rose; val pale get() = Look.now.pale; val cream get() = Look.now.cream; val faded get() = Look.now.faded; val latte get() = Look.now.latte; val mocha get() = Look.now.mocha; val ink get() = Look.now.ink
/** thin layers over the background: white on dark looks, dark on the light one */
val veil get() = if (Look.now.light) hex(0x3a2418) else Color.White

val Figtree = FontFamily(Font(R.font.figtree_regular, FontWeight.Normal), Font(R.font.figtree_medium, FontWeight.Medium), Font(R.font.figtree_semibold, FontWeight.SemiBold), Font(R.font.figtree_bold, FontWeight.Bold), Font(R.font.figtree_extrabold, FontWeight.ExtraBold))
val Bagel = FontFamily(Font(R.font.bagel))
val W = FontWeight.SemiBold; val B = FontWeight.Bold; val X = FontWeight.ExtraBold
fun font(size: Number, w: FontWeight = W, color: Color = Color.Unspecified, family: FontFamily = Figtree) = TextStyle(fontFamily = family, fontSize = size.toFloat().sp, fontWeight = w, color = color, lineHeight = (size.toFloat() * 1.28f).sp)
@Composable fun T(t: String, size: Number = 15, w: FontWeight = W, c: Color = cream, m: Modifier = Modifier, lines: Int = Int.MAX_VALUE, align: TextAlign? = null, family: FontFamily = Figtree) =
    Text(t, m, style = font(size, w, c, family), maxLines = lines, overflow = TextOverflow.Ellipsis, textAlign = align)
@Composable fun Title(t: String, size: Number = 28, c: Color = cream, m: Modifier = Modifier) = T(t, size, FontWeight.Normal, c, m, family = Bagel)

@Composable fun Theme(content: @Composable () -> Unit) {
    val l = Look.now; val s = (if (l.light) lightColorScheme() else darkColorScheme()).copy(primary = l.rose, onPrimary = l.ink, background = l.roast, onBackground = l.cream, surface = l.roast, onSurface = l.cream, surfaceVariant = l.mocha, onSurfaceVariant = l.latte, surfaceContainer = l.mocha, surfaceContainerLow = l.roast, surfaceContainerHigh = l.mocha, surfaceContainerHighest = l.mocha, outline = l.faded, secondaryContainer = l.rose.copy(0.25f), onSecondaryContainer = l.cream, surfaceTint = Color.Transparent)
    MaterialTheme(colorScheme = s) { CompositionLocalProvider(LocalContentColor provides l.cream, LocalTextStyle provides font(15)) { content() } }
}

// ---------------------------------------------------------------- pictures and signs
@Composable fun Glyph(n: String, size: Int = 22, c: Color = LocalContentColor.current, m: Modifier = Modifier) {
    val r = when (n) { "home" -> R.drawable.g_home; "search" -> R.drawable.g_search; "library" -> R.drawable.g_library; "upload" -> R.drawable.g_upload; "settings" -> R.drawable.g_settings; "heart" -> R.drawable.g_heart; "heartFill" -> R.drawable.g_heart_fill; "more" -> R.drawable.g_more; "lyrics" -> R.drawable.g_lyrics; "prev" -> R.drawable.g_prev; "next" -> R.drawable.g_next; "play" -> R.drawable.g_play; "pause" -> R.drawable.g_pause; "queue" -> R.drawable.g_queue; "repeat" -> R.drawable.g_repeat; "repeat1" -> R.drawable.g_repeat1; "chevDown" -> R.drawable.g_chev_down; "chevLeft" -> R.drawable.g_chev_left; "shuffle" -> R.drawable.g_shuffle; "plus" -> R.drawable.g_plus; else -> R.drawable.g_music }
    Icon(painterResource(r), null, m.size(size.dp), tint = c)
}
@Composable fun Ic(i: ImageVector, size: Int = 20, c: Color = LocalContentColor.current, m: Modifier = Modifier) = Icon(i, null, m.size(size.dp), tint = c)
@Composable fun Cup(size: Int, m: Modifier = Modifier) = Image(painterResource(R.drawable.g_cup), null, m.size(size.dp))

/** a press that gives a little, like on the iPhone */
fun Modifier.tap(label: String? = null, enabled: Boolean = true, hold: (() -> Unit)? = null, go: () -> Unit): Modifier = composed {
    val src = remember { MutableInteractionSource() }; val down by src.collectIsPressedAsState(); val k by animateFloatAsState(if (down) 0.965f else 1f, spring(0.6f, 900f), label = "press")
    graphicsLayer { scaleX = k; scaleY = k; alpha = if (down) 0.82f else 1f }.combinedClickable(src, null, enabled, label, onLongClick = hold?.let { { Haptics.heavy(); it() } }, onClick = go).then(if (label != null) Modifier.semantics { contentDescription = label } else Modifier)
}
@Composable fun IconBtn(label: String, go: () -> Unit, m: Modifier = Modifier, size: Int = 44, enabled: Boolean = true, content: @Composable () -> Unit) = Box(m.size(size.dp).tap(label, enabled, go = go), Alignment.Center) { content() }

@Composable fun Cover(s: Song?, m: Modifier = Modifier, large: Boolean = false, radius: Int = 6, liked: Boolean = false) {
    Box(m.aspectRatio(1f).clip(RoundedCornerShape(radius.dp)).background(mocha), Alignment.Center) {
        if (liked) Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(rose, mocha))), Alignment.Center) { Icon(painterResource(R.drawable.g_heart_fill), null, Modifier.fillMaxSize(0.42f), tint = Color.White) }
        else if (s == null) Glyph("music", 20, faded)
        else { var ok by remember(s.cover) { mutableStateOf(false) }; if (!ok) Blank(s)
            val k = remember(s.cover, large, MyMusic.rev) { Art.model(s.cover, large) }; if (k != null) AsyncImage(k, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, onSuccess = { ok = true }, onError = { ok = false }) }
    }
}
@Composable private fun Blank(s: Song) { val t = hex(listOf(0x934764, 0xb76b4a, 0x585276, 0x4d7067, 0x804b41, 0x704154)[s.id.encodeToByteArray().fold(0) { a, b -> (a * 31 + (b.toInt() and 255)) % 6 }]); val r = roast; val c = cream
    Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(t, r))).drawBehind { val w = size.minDimension; drawCircle(Color.Black.copy(0.24f), w * 0.42f); for (i in 0 until 5) drawCircle(Color.White.copy(0.11f), w * (0.24f + i * 0.035f), style = Stroke(maxOf(1f, w / 400))); drawCircle(t, w * 0.195f) }, Alignment.Center) { Icon(painterResource(R.drawable.g_music), null, Modifier.fillMaxSize(0.21f), tint = c) } }
@Composable fun Pic(url: String?, m: Modifier = Modifier) = Box(m.background(mocha)) { if (url != null) AsyncImage(url, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }

/** the same pink and latte words on a title, everywhere in Brew */
class Sprinkles(key: String) {
    private var h: UInt = 2166136261u; private var left: Int
    init { var i = 0; while (i < key.length) { h = (h xor key[i].code.toUInt()) * 16777619u; i += if (key[i].isHighSurrogate()) 2 else 1 }; if (h == 0u) h = 1u; left = 1 + (random() * 3).toInt() }
    private fun random(): Double { h = h xor (h shl 13); h = h xor (h shr 17); h = h xor (h shl 5); return h.toDouble() / 4294967296.0 }
    fun next(w: String): Color? { if (w.none { it.isLetterOrDigit() }) return null; if (--left > 0) return null; left = 2 + (random() * 2).toInt(); return if (random() < 0.5) pale else if (Look.now.light) hex(0x96602f) else hex(0xd7a98a) }
}
fun sprinkled(s: Song, active: Boolean): AnnotatedString = buildAnnotatedString {
    val seed = Sprinkles(s.id); var depth = 0
    s.title.split(" ").forEachIndexed { i, w -> val o = w.count { it == '(' || it == '[' }; val c = w.count { it == ')' || it == ']' }; val tag = depth > 0 || w.startsWith("(") || w.startsWith("["); depth = maxOf(0, depth + o - c)
        withStyle(SpanStyle(if (tag) latte else if (active) rose else if (S.sprinkles) seed.next(w) ?: cream else cream)) { append((if (i == 0) "" else " ") + w) } }
}
@Composable fun SongTitle(s: Song, size: Number = 15, w: FontWeight = W, active: Boolean = false, m: Modifier = Modifier, lines: Int = 1) { val look = S.look; val on = S.sprinkles; Text(remember(s.id, s.title, active, look, on) { sprinkled(s, active) }, m, style = font(size, w), maxLines = lines, overflow = TextOverflow.Ellipsis) }

@Composable fun Tags(s: Song, detail: String? = null) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
    if (s.hasLyrics || s.video != null) T(if (s.video != null) "VIDEO" else "LYRICS", 9, X, pale, Modifier.background(rose.copy(0.14f), RoundedCornerShape(3.dp)).padding(horizontal = 4.dp, vertical = 1.dp))
    if (Downloads.has(s.id)) Ic(Icons.Rounded.DownloadForOffline, 13, rose) else if (Downloads.busy(s.id)) CircularProgressIndicator(Modifier.size(11.dp), rose, 1.5.dp) else if (BrewFiles.isCloud(s.id)) Ic(Icons.Rounded.CloudQueue, 13, faded)
    if (s.shared) Box(Modifier.size(8.dp).border(1.5.dp, latte, CircleShape))
    T(detail ?: s.artist, 13, FontWeight.Normal, if (Look.now.light) latte else hex(0xa48c7c).takeIf { Look.now == Look.brew } ?: latte, lines = 1)
}
@Composable fun Meter(on: Boolean) { val t = rememberInfiniteTransition(label = "m"); val a by t.animateFloat(0f, (2 * PI).toFloat(), infiniteRepeatable(tween(1100, easing = LinearEasing)), label = "a"); val c = rose
    Canvas(Modifier.size(18.dp, 17.dp)) { for (n in 0 until 4) { val h = (if (on) 9 + 6 * sin(a * (n + 2) + n * 2f) else 9f) * density; drawRoundRect(c, Offset(n * 4.5f * density, size.height - h), Size(2.5f * density, h), androidx.compose.ui.geometry.CornerRadius(3f)) } } }

@Composable fun Pill(t: String, go: () -> Unit, m: Modifier = Modifier, on: Boolean = true, icon: ImageVector? = null, enabled: Boolean = true, size: Number = 14, h: Int = 42, tag: String? = null) =
    Row(m.height(h.dp).then(if (tag != null) Modifier.testTag(tag) else Modifier).graphicsLayer { alpha = if (enabled) 1f else 0.5f }.clip(CircleShape).background(if (on) rose else veil.copy(0.1f)).tap(t, enabled, go = go).padding(horizontal = 16.dp), Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) { if (icon != null) Ic(icon, 18, if (on) ink else cream); T(t, size, X, if (on) ink else cream, lines = 1) }
@Composable fun SoftPill(t: String, go: () -> Unit, m: Modifier = Modifier, icon: ImageVector? = null, h: Int = 42, enabled: Boolean = true) = Row(m.height(h.dp).graphicsLayer { alpha = if (enabled) 1f else 0.5f }.clip(CircleShape).background(rose.copy(0.15f)).tap(t, enabled, go = go).padding(horizontal = 16.dp), Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) { if (icon != null) Ic(icon, 18, rose); T(t, 14, X, rose, lines = 1) }
@Composable fun Chip(t: String, on: Boolean, go: () -> Unit) = Box(Modifier.height(36.dp).clip(CircleShape).background(if (on) rose else mocha).tap(t) { if (!on) Haptics.tick(); go() }.padding(horizontal = 14.dp), Alignment.Center) { T(t, 14, W, if (on) ink else latte, lines = 1) }
@Composable fun Chips(l: List<String>, on: String, m: Modifier = Modifier, pad: Int = 0, go: (String) -> Unit) { val st = rememberScrollState(); Row(m.horizontalScroll(st).padding(horizontal = pad.dp), Arrangement.spacedBy(8.dp)) { l.forEach { x -> Chip(x, x == on) { go(x) } } } }
@Composable fun Section(t: String, all: (() -> Unit)? = null, m: Modifier = Modifier) = Row(m.fillMaxWidth().padding(top = 26.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) { T(t, 20, X, m = Modifier.weight(1f)); if (all != null) T("Show all", 13, W, latte, Modifier.tap("Show all $t", go = all).padding(6.dp)) }
@Composable fun Panel(m: Modifier = Modifier, space: Int = 12, content: @Composable ColumnScope.() -> Unit) = Column(m.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(mocha).padding(16.dp), Arrangement.spacedBy(space.dp), content = content)
@Composable fun Head(t: String) = T(t, 20, X, m = Modifier.padding(top = 10.dp))
@Composable fun Note(t: String, c: Color = latte) = T(t, 13, W, c)
@Composable fun Switchy(t: String, on: Boolean, sub: String? = null, go: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).clickable(remember { MutableInteractionSource() }, null) { Haptics.tick(); go(!on) }, verticalAlignment = Alignment.CenterVertically) {
    Column(Modifier.weight(1f).padding(end = 12.dp)) { T(t, 15.5, W); if (sub != null) Note(sub) }
    Switch(on, { Haptics.tick(); go(it) }, colors = SwitchDefaults.colors(checkedTrackColor = rose, checkedThumbColor = Color.White, uncheckedTrackColor = veil.copy(0.12f), uncheckedThumbColor = latte, uncheckedBorderColor = Color.Transparent, checkedBorderColor = Color.Transparent)) }
@Composable fun RowBtn(t: String, icon: ImageVector, c: Color = cream, sub: String? = null, m: Modifier = Modifier, go: () -> Unit) = Row(m.fillMaxWidth().heightIn(min = 48.dp).tap(t, go = go).padding(vertical = 6.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Ic(icon, 22, if (c == cream) rose else c); Column(Modifier.weight(1f)) { T(t, 15.5, B, c); if (sub != null) Note(sub) } }
@Composable fun Field(v: String, set: (String) -> Unit, hint: String, m: Modifier = Modifier, secret: Boolean = false, lines: Int = 1, done: (() -> Unit)? = null, type: KeyboardType = KeyboardType.Text, ime: ImeAction = ImeAction.Done, tag: String? = null, size: Number = 16) {
    BasicTextField(v, set, m.fillMaxWidth().then(if (tag != null) Modifier.testTag(tag) else Modifier), textStyle = font(size, W, cream), singleLine = lines == 1, maxLines = lines, cursorBrush = SolidColor(rose), visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(keyboardType = if (secret) KeyboardType.Password else type, imeAction = if (lines == 1) ime else ImeAction.Default, autoCorrectEnabled = false), keyboardActions = KeyboardActions(onDone = { done?.invoke() }, onSearch = { done?.invoke() }, onSend = { done?.invoke() }, onGo = { done?.invoke() }),
        decorationBox = { inner -> Box(Modifier.clip(RoundedCornerShape(14.dp)).background(veil.copy(0.08f)).padding(horizontal = 14.dp, vertical = 13.dp)) { if (v.isEmpty()) T(hint, size, W, latte.copy(0.75f), lines = 1); inner() } })
}
@Composable fun BearEmpty(t: String, x: String) = Column(Modifier.fillMaxWidth().padding(vertical = 30.dp, horizontal = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) { Image(painterResource(R.drawable.bear), null, Modifier.size(104.dp).clip(RoundedCornerShape(27.dp))); T(t, 19, X, align = TextAlign.Center); T(x, 14, W, latte, align = TextAlign.Center) }
@Composable fun Offline(x: String) { if (!Net.online) Row(Modifier.fillMaxWidth().padding(bottom = 10.dp).clip(RoundedCornerShape(14.dp)).background(rose.copy(0.1f)).border(1.dp, rose.copy(0.28f), RoundedCornerShape(14.dp)).padding(12.dp), Arrangement.spacedBy(10.dp)) { Ic(Icons.Rounded.WifiOff, 18, rose); Column { T("You're offline", 14, X); Note("$x Your own music keeps playing.") } } }

// ---------------------------------------------------------------- what falls through the sky
private fun star(n: Int, a: Float, b: Float) = Path().apply { for (i in 0 until n * 2) { val r = if (i % 2 == 0) a else b; val t = i * PI.toFloat() / n - PI.toFloat() / 2; if (i == 0) moveTo(cos(t) * r, sin(t) * r) else lineTo(cos(t) * r, sin(t) * r) }; close() }
private val star5 = star(5, 9f, 3.8f); private val star4 = star(4, 9.5f, 2.6f)
private fun DrawScope.px(rows: List<String>, c: Color, d: Color) { val p = 2.8f; rows.forEachIndexed { j, r -> r.forEachIndexed { i, ch -> if (ch != '.') drawRect(if (ch == 'y') d else c, Offset((i - r.length / 2f) * p, (j - rows.size / 2f) * p), Size(p, p)) } } }
/** one falling thing, drawn in a box of 20 around the middle */
fun DrawScope.falling(k: String, c: Color) { fun oval(x: Float, y: Float, w: Float, h: Float, q: Color) = drawOval(q, Offset(x, y), Size(w, h))
    when (k) {
        "cookie" -> { drawCircle(c, 9.5f, Offset.Zero); drawCircle(Color.White.copy(0.12f), 7.5f, Offset(-1f, -1.4f)); for ((x, y, r) in listOf(Triple(-3.6f, -3f, 1.7f), Triple(3.2f, -4f, 1.4f), Triple(4f, 2.6f, 1.8f), Triple(-2.4f, 4f, 1.5f), Triple(0.4f, 0.2f, 1.2f))) drawCircle(hex(0x4a2a18), r, Offset(x, y)) }
        "moon" -> drawPath(Path().apply { op(Path().apply { addOval(androidx.compose.ui.geometry.Rect(-8f, -8f, 8f, 8f)) }, Path().apply { addOval(androidx.compose.ui.geometry.Rect(-3f, -11f, 11f, 3f)) }, PathOperation.Difference) }, c)
        "star" -> drawPath(star5, c); "sparkle" -> drawPath(star4, c)
        "leaf" -> { drawPath(Path().apply { moveTo(0f, -10f); cubicTo(7f, -5f, 6f, 5f, 0f, 10f); cubicTo(-6f, 5f, -7f, -5f, 0f, -10f) }, c); drawLine(Color.Black.copy(0.3f), Offset(0f, -8f), Offset(0f, 9f), 0.8f) }
        "blossom" -> { for (i in 0 until 5) rotate(i * 72f, Offset.Zero) { oval(-3.2f, -9.5f, 6.4f, 9f, c) }; drawCircle(hex(0xe9c45a), 2.3f, Offset.Zero) }
        "fish" -> { oval(-8f, -4.2f, 14f, 8.4f, c); drawPath(Path().apply { moveTo(5f, 0f); lineTo(10f, -4.5f); lineTo(10f, 4.5f); close() }, c); drawCircle(hex(0x2b0f08), 1f, Offset(-5f, -1f)) }
        "shell" -> drawPath(Path().apply { moveTo(0f, 8f); lineTo(-9f, -1.5f); quadraticTo(0f, -11f, 9f, -1.5f); close() }, c)
        "drop" -> drawPath(Path().apply { moveTo(0f, -10f); cubicTo(4f, -3f, 6f, 1f, 6f, 4f); cubicTo(6f, 12f, -6f, 12f, -6f, 4f); cubicTo(-6f, 1f, -4f, -3f, 0f, -10f) }, c)
        "record" -> { drawCircle(hex(0x1b1b1b), 9.5f, Offset.Zero); drawCircle(Color.White.copy(0.45f), 9.5f, Offset.Zero, style = Stroke(0.8f)); for (r in listOf(7.5f, 6f, 4.6f)) drawCircle(Color.White.copy(0.14f), r, Offset.Zero, style = Stroke(0.5f)); drawCircle(c, 2.7f, Offset.Zero) }
        "bee" -> { oval(-6f, -9.5f, 6f, 8f, Color.White.copy(0.75f)); oval(0f, -9.5f, 6f, 8f, Color.White.copy(0.75f)); val body = Path().apply { addOval(androidx.compose.ui.geometry.Rect(-8f, -4f, 8f, 7f)) }; drawPath(body, c); clipPath(body) { for (x in listOf(-4f, 0f, 4f)) drawRect(hex(0x3a2410), Offset(x, -5f), Size(2f, 14f)) }; drawCircle(hex(0x3a2410), 2.5f, Offset(-8f, 0f)) }
        "flower" -> { for (i in 0 until 6) rotate(i * 60f, Offset.Zero) { oval(-2.8f, -9.5f, 5.6f, 8f, c) }; drawCircle(hex(0xffb52e), 3f, Offset.Zero) }
        "plane" -> rotate(-20f, Offset.Zero) { drawPath(Path().apply { moveTo(10f, 0f); lineTo(-9f, -6f); lineTo(-4.5f, 0f); close() }, c); drawPath(Path().apply { moveTo(10f, 0f); lineTo(-4.5f, 0f); lineTo(-7.5f, 5.5f); close() }, hex(0xe8cfe0)) }
        "sun" -> { for (i in 0 until 10) { val a = i * PI.toFloat() / 5; drawLine(hex(0xffb36b), Offset(cos(a) * 6.8f, sin(a) * 6.8f), Offset(cos(a) * 10, sin(a) * 10), 1.5f, StrokeCap.Round) }; drawCircle(c, 5.3f, Offset.Zero) }
        "cloud" -> { oval(-9f, -2.5f, 8.5f, 8.5f, c); oval(-5.3f, -7f, 10.6f, 10.6f, c); oval(0.8f, -3f, 8.5f, 8.5f, c); drawRect(c, Offset(-4.5f, 1f), Size(9.5f, 5f)) }
        "pixelHeart" -> px(listOf(".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."), c, c); "coin" -> px(listOf("..###..", ".#yyy#.", "#yy#yy#", "#yy#yy#", "#yy#yy#", ".#yyy#.", "..###.."), hex(0xb8860b), c); "pixelStar" -> px(listOf("...#...", "...#...", ".#####.", "#######", ".#####.", ".##.##.", "#.....#"), c, c)
        "snow" -> for (i in 0 until 3) rotate(i * 60f, Offset.Zero) { drawLine(c, Offset(0f, -9f), Offset(0f, 9f), 1.6f, StrokeCap.Round); for (s in listOf(-1f, 1f)) { drawLine(c, Offset(0f, 5f * s), Offset(2.6f, 7.6f * s), 1.3f, StrokeCap.Round); drawLine(c, Offset(0f, 5f * s), Offset(-2.6f, 7.6f * s), 1.3f, StrokeCap.Round) } }
        "heart" -> drawPath(Path().apply { moveTo(0f, 8f); cubicTo(-12f, -1f, -7f, -10f, 0f, -4f); cubicTo(7f, -10f, 12f, -1f, 0f, 8f) }, c)
        else -> drawCircle(c, 5f, Offset.Zero, style = Stroke(1.2f)) } }
/** December to February it snows a little, and hearts fall until Valentine's Day */
val season: String? get() = java.util.Calendar.getInstance().let { val m = it.get(java.util.Calendar.MONTH) + 1; val d = it.get(java.util.Calendar.DAY_OF_MONTH); if (m == 2 && d <= 14) "heart" else if (m == 12 || m <= 2) "snow" else if (m in 3..5) "blossom" else null }
