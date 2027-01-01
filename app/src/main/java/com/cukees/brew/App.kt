package com.cukees.brew

import android.Manifest
import android.app.SearchManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import coil.compose.AsyncImage
import kotlinx.coroutines.*
import java.security.MessageDigest
import java.security.SecureRandom
import kotlin.math.abs
import kotlin.math.sin

/** where you are in the app */
object Nav {
    var tab by mutableStateOf("Home"); var category by mutableStateOf("Playlists"); var pages by mutableStateOf<List<String>>(emptyList()); var lyrics by mutableStateOf(0); var query by mutableStateOf("")
    fun open(card: String) { P.playerOpen = false; if (pages.lastOrNull() != card) pages = pages + card; BrewSounds.play("sparkle", 0.25f) }
    fun back(): Boolean { if (pages.isNotEmpty()) { pages = pages.dropLast(1); return true }; if (tab != "Home") { tab = "Home"; return true }; return false }
    fun go(t: String) { pages = emptyList(); if (tab != t) BrewSounds.play("whoosh", 0.2f); tab = t; Pick.end() }
    fun full(n: String, a: Any? = null) { P.sheet = Sheet.FullPage(n, a) }
}
/** choosing several songs in a list */
object Pick { var list by mutableStateOf<String?>(null); var ids by mutableStateOf<Set<String>>(emptySet()); fun begin(l: String, id: String) { list = l; ids = setOf(id); Haptics.tap() }; fun flip(id: String) { ids = if (id in ids) ids - id else ids + id; Haptics.tick() }; fun end() { list = null; ids = emptySet() } }

class MainActivity : ComponentActivity() {
    override fun onCreate(b: Bundle?) {
        installSplashScreen(); super.onCreate(b); val first = intent
        enableEdgeToEdge(SystemBarStyle.auto(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT) { !Look.now.light }, SystemBarStyle.auto(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT) { !Look.now.light })
        if (Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        P.loadPrefs(); Eq.reload(); BrewSounds.warm(); Notes.plan(this)
        if (b == null) handle(intent)
        go { if (!P.signedIn) P.refresh(); P.flushSignOut(); Relay.watch() }
        setContent { Theme { Root() } }
        Demo.maybe(first)
    }
    override fun onNewIntent(i: Intent) { super.onNewIntent(i); setIntent(i); handle(i); Demo.maybe(i) }
    override fun onStart() { super.onStart(); Notes.front = true; Line1.start(); Downloads.check(); Updates.look(true); CrashLog.send(); if (P.own) go { if (S.phoneMusic) MyMusic.scanPhone(true)?.let { if (it.added > 0 || it.gone > 0) P.applyOwn() }; if (MyMusic.sync()) P.applyOwn() } }
    override fun onStop() { super.onStop(); Notes.front = false; P.saveSession(); MyMusic.storeNow(); if (!P.playing && Together.id == null) Line1.stop() }
    private fun handle(i: Intent?) {
        val a = i?.action ?: return; val u = i.data
        when {
            a == "brew.player" -> P.playerOpen = P.current != null
            a == "brew.lyrics" -> if (P.current != null) { P.playerOpen = true; Nav.lyrics++ }
            a == "brew.note" -> if (i.getStringExtra("t") == "duel") Duels.look() else if (i.getStringExtra("t") == "update") Nav.full("Update") else Nav.go("Friends")
            a == Intent.ACTION_VIEW && u?.scheme == "cukeesbrew" -> link(u)
            a == Intent.ACTION_VIEW && u?.host == "cukees.com" && u.pathSegments.firstOrNull() == "join" -> u.pathSegments.getOrNull(1)?.let { join(it) }
            a == Intent.ACTION_VIEW && u?.host == "cukees.com" && u.pathSegments.firstOrNull() == "p" -> u.pathSegments.getOrNull(1)?.let { id -> ready { SongLinks.open(id) } }
            a == Intent.ACTION_VIEW && u != null -> take(listOf(u))
            a == Intent.ACTION_SEND -> uri(i)?.let { take(listOf(it)) }
            a == Intent.ACTION_SEND_MULTIPLE -> (if (Build.VERSION.SDK_INT >= 33) i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java) else @Suppress("DEPRECATION") i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM))?.let { take(it) }
            a == "android.media.action.MEDIA_PLAY_FROM_SEARCH" -> { val q = i.getStringExtra(SearchManager.QUERY) ?: ""; ready { Voice.search(q) } }
        }
        setIntent(Intent(Intent.ACTION_MAIN))
    }
    private fun uri(i: Intent): Uri? = if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java) else @Suppress("DEPRECATION") i.getParcelableExtra(Intent.EXTRA_STREAM)
    private fun ready(f: () -> Unit) = go { var n = 0; while ((!P.signedIn || P.songs.isEmpty()) && n++ < 80) delay(100); if (P.signedIn) f() }
    private fun join(r: String) = ready { go { Together.joinLink(r) } }
    private fun take(l: List<Uri>) = go { var n = 0; while (!P.signedIn && n++ < 80) delay(100); if (!P.own) { P.say("Sign in with your own account to add songs."); return@go }; val r = MyMusic.add(l); P.applyOwn(); P.say(r.said()) }
    private fun link(u: Uri) { when (u.host) {
        "play" -> { val w = u.lastPathSegment ?: ""; ready { Voice.start(w) } }; "search" -> Nav.go("Search"); "lyrics" -> if (P.current != null) { P.playerOpen = true; Nav.lyrics++ }
        "join" -> u.lastPathSegment?.let { join(it) }; "passkey" -> u.lastPathSegment?.let { Passkey.back(it) } } }
}
/** signing in with a passkey happens on cukees.com in the browser; Brew gets a code that works once, only together with its secret */
object Passkey {
    private var secret: String? = null
    private fun plain(b: ByteArray) = android.util.Base64.encodeToString(b, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)
    fun start(open: (String) -> Unit) { val s = plain(ByteArray(32).also { SecureRandom().nextBytes(it) }); secret = s; Prefs.put("brewPasskeySecret", s); open(API.root + "/passkey?app=" + plain(MessageDigest.getInstance("SHA-256").digest(s.encodeToByteArray()))) }
    fun back(code: String) { val s = secret ?: Prefs.str("brewPasskeySecret").ifEmpty { null } ?: return; secret = null; Prefs.put("brewPasskeySecret", null); go { try { API.call("/api/passkey/app", jo("code" to code, "secret" to s)); P.refresh(entered = true) } catch (c: CancellationException) { throw c } catch (e: Throwable) { P.message = e.said() } } }
}

@OptIn(ExperimentalComposeUiApi::class)
@Composable fun Root() {
    Box(Modifier.fillMaxSize().background(roast).semantics { testTagsAsResourceId = true }) {
        when { P.signedIn -> Shelf(); !P.ready -> Box(Modifier.fillMaxSize(), Alignment.Center) { Cup(110) }; else -> SignIn() }
        Dialogs()
    }
    LaunchedEffect(P.signedIn) { if (P.signedIn && !P.visitor && S.news != BuildConfig.VERSION_NAME) { val first = S.news.isEmpty(); S.news = BuildConfig.VERSION_NAME; if (first) { delay(700); if (P.sheet == null) P.sheet = Sheet.Profile("news") } } }
}
@Composable fun Dialogs() {
    P.message?.let { m -> AlertDialog({ P.message = null }, { TextButton({ P.message = null }) { T("OK", 15, X, rose) } }, title = { T("Brew", 19, X) }, text = { T(m, 15, W, latte) }, containerColor = mocha) }
    P.ask?.let { a -> AlertDialog({ P.ask = null }, { TextButton({ P.ask = null; a.go() }, Modifier.testTag("ask-yes")) { T(a.button, 15, X, rose) } }, dismissButton = { TextButton({ P.ask = null }) { T("Cancel", 15, B, latte) } }, title = { T(a.title, 18, X) }, text = a.text?.let { t -> { T(t, 15, W, latte) } }, containerColor = mocha) }
    Duels.invite?.let { i -> if (i.song != null) AlertDialog({ Duels.answer(i, false) }, { TextButton({ Duels.answer(i, true) }) { T("Play", 15, X, rose) } }, dismissButton = { TextButton({ Duels.answer(i, false) }) { T("Not now", 15, B, latte) } }, title = { T("@${i.who} wants a duel", 18, X) }, text = { T("${i.title} · ${i.artist}\nThe rhythm game of this song, both at the same moment.", 15, W, latte) }, containerColor = mocha)
        else AlertDialog({ Duels.answer(i, false) }, { TextButton({ Duels.answer(i, false) }) { T("OK", 15, X, rose) } }, title = { T("@${i.who} wants a duel", 18, X) }, text = { T("${i.title} · ${i.artist}\nYou don't have this song with word timing, so you can't play this one.", 15, W, latte) }, containerColor = mocha) }
}

// ---------------------------------------------------------------- signing in
@Composable fun SignIn() {
    var up by rememberSaveable { mutableStateOf(false) }; var user by rememberSaveable { mutableStateOf("") }; var mail by rememberSaveable { mutableStateOf("") }; var pw by remember { mutableStateOf("") }; var said by remember { mutableStateOf("") }; var forgot by rememberSaveable { mutableStateOf(false) }; val web = LocalUriHandler.current
    Box(Modifier.fillMaxSize()) { Sky(null, false); Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).safeDrawingPadding().imePadding().padding(horizontal = 26.dp), Arrangement.Center, Alignment.CenterHorizontally) { Column(Modifier.widthIn(max = 460.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Image(androidx.compose.ui.res.painterResource(R.drawable.bear), null, Modifier.size(150.dp).clip(RoundedCornerShape(39.dp))); Title("brew", 54, rose); T("Your own music, with word-by-word lyrics, playlists and friends.", 15, W, latte, align = TextAlign.Center, m = Modifier.padding(bottom = 10.dp))
        Field(user, { user = it.trim() }, "Username", tag = "user", ime = androidx.compose.ui.text.input.ImeAction.Next)
        Field(pw, { pw = it }, "Password", secret = true, tag = "pass", ime = androidx.compose.ui.text.input.ImeAction.Go, done = { if (pw.isNotEmpty() && !P.busy) go { P.refresh(pw, user) } })
        Pill(if (P.busy) "Signing in…" else "Sign in", { go { P.refresh(pw, user) } }, Modifier.fillMaxWidth(), enabled = !P.busy && pw.isNotEmpty(), h = 52, size = 16, tag = "signin")
        SoftPill("Sign in with a passkey", { Passkey.start { web.openUri(it) } }, Modifier.fillMaxWidth(), Icons.Rounded.Key, 48)
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) { T("Create an account", 15, X, rose, Modifier.tap { web.openUri(API.root + "/signup") }.padding(10.dp)); T("Forgot password?", 15, B, latte, Modifier.tap { web.openUri(API.root + "/forgot") }.padding(10.dp)) }
        SoftPill("Play the sample collection", { go { P.refresh(taste = true) } }, Modifier.fillMaxWidth(), Icons.Rounded.PlayArrow, 48); T("Three instrumentals with timed lyrics. No account needed.", 13, W, latte, align = TextAlign.Center)
        T("Privacy policy", 13, W, faded, Modifier.tap { web.openUri(API.root + "/privacy") }.padding(8.dp))
    } } }
}

// ---------------------------------------------------------------- the sky behind everything
@Composable fun Sky(s: Song?, moving: Boolean) {
    val look = Look.now; val aura = P.aura; val amount = S.sky; val backdrop = S.backdrop; val quietly = S.calm || amount == "none" || amount == "off"
    Box(Modifier.fillMaxSize().background(look.roast)) {
        if (backdrop && s?.cover != null) { val k = remember(s.cover) { Art.clouds(s.cover) }; AsyncImage(k, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.26f) }
        val a by animateColorAsState(aura?.color?.copy(0.24f) ?: look.rose.copy(0.10f), tween(850), label = "aura")
        Box(Modifier.fillMaxSize().drawBehind { drawRect(Brush.radialGradient(listOf(a, a.copy(a.alpha * 0.3f), Color.Transparent), Offset(size.width / 2, size.height), size.height * 0.62f)); drawRect(Brush.radialGradient(listOf(look.glow.copy(0.30f), Color.Transparent), Offset(size.width, 0f), size.width * 1.2f)) })
        if (!quietly) { var t by remember { mutableFloatStateOf(0f) }; var phase by remember { mutableFloatStateOf(0f) }
            LaunchedEffect(moving, look) { var last = 0L; var push = 0f; while (true) { withFrameNanos { n -> if (last != 0L) { val d = ((n - last) / 1e9f).coerceIn(0f, 0.1f); push += ((if (moving) P.bass(P.precise) else 0f) - push) * 0.05f; phase += d; t += d * (if (moving) 15f + push * 16 else 7f) }; last = n }; delay(if (moving) 24 else 45) } }
            val season = season; val few = amount == "few" || amount == "less"
            Canvas(Modifier.fillMaxSize()) { val n = if (few) 9 else 16; for (i in 0 until n) { val z = 0.5f + (i * 37 % 100) / 100f * 0.8f; val x0 = (i * 61 % 100) / 100f * size.width; val h = size.height + 120; val y = ((i * 173 % 1000) / 1000f * h + t * density * z * 1.1f) % h - 60; val x = x0 + sin(phase * 0.5f * z + i) * 16 * density
                val snow = season != null && i % 3 == 0 && look == Look.brew || season == "snow" && i % 4 == 0; val kind = if (snow) season!! else look.falls[i % look.falls.size]; val c = if (snow) (if (season == "heart") look.rose else if (look.light) hex(0xb9c9da) else Color.White) else look.fallColors[i % look.fallColors.size]
                translate(x, y) { rotateBy(phase * 14f * (if (i % 2 == 0) 1 else -1) * z + i * 40f, Offset.Zero) { scale(density * 0.72f * z, density * 0.72f * z, Offset.Zero) { drawIntoAlpha(if (look.light) 0.34f else 0.30f) { falling(kind, c) } } } } } } }
    }
}
private inline fun androidx.compose.ui.graphics.drawscope.DrawScope.rotateBy(d: Float, p: Offset, f: androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit) { drawContext.canvas.save(); drawContext.transform.rotate(d, p); f(); drawContext.canvas.restore() }
private val layer = Paint()
private fun androidx.compose.ui.graphics.drawscope.DrawScope.drawIntoAlpha(a: Float, f: androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit) { layer.alpha = a; drawContext.canvas.saveLayer(androidx.compose.ui.geometry.Rect(-12f, -12f, 12f, 12f), layer); f(); drawContext.canvas.restore() }

// ---------------------------------------------------------------- the app around the pages
val wide: Boolean @Composable get() = LocalConfiguration.current.screenWidthDp >= 720
private val tabs get() = listOfNotNull("Home" to "home", "Search" to "search", if (!P.visitor && !P.sample && !P.guest) "Friends" to "friends" else null, "Library" to "library", if (!P.guest) (if (P.own) "Add" else "Upload") to "upload" else null)
@Composable private fun TabIcon(k: String, on: Boolean) { val c = if (on) rose else faded; when (k) { "friends" -> Ic(Icons.Rounded.People, 24, c); "settings" -> Ic(Icons.Rounded.Settings, 23, c); else -> Glyph(k, 22, c) } }
@Composable fun Shelf() {
    val big = wide; LaunchedEffect(P.accountId) { Smart.open(P.accountId) }
    BackHandler(P.playerOpen || P.sheet != null || Nav.pages.isNotEmpty() || Nav.tab != "Home" || Pick.list != null) { if (P.sheet != null) P.sheet = null else if (P.playerOpen) P.playerOpen = false else if (Pick.list != null) Pick.end() else Nav.back() }
    Box(Modifier.fillMaxSize()) {
        Sky(P.current, P.playing && !P.playerOpen)
        val behind = (P.playerOpen && P.current != null) || P.sheet is Sheet.FullPage || P.game != null
        Row(Modifier.fillMaxSize().then(if (behind) Modifier.clearAndSetSemantics { } else Modifier)) {
            if (big) Side()
            Column(Modifier.weight(1f)) {
                Box(Modifier.weight(1f).clipToBounds()) { AnimatedContent(Nav.pages.lastOrNull() ?: Nav.tab, transitionSpec = { (fadeIn(tween(180)) + slideInVertically(tween(200)) { 24 }) togetherWith fadeOut(tween(110)) }, label = "page") { k -> if (k.contains(":") || k == "liked") CardPage(k) else when (k) { "Home" -> HomePage(); "Search" -> SearchPage(); "Friends" -> FriendsPage(); "Library" -> LibraryPage(); "Settings" -> SettingsPage(); else -> AddPage() } } }
                AnimatedVisibility(Together.id != null) { SessionBar() }
                if (Pick.list != null) PickBar()
                AnimatedVisibility(P.current != null, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) { P.current?.let { Mini(it) } }
                if (!big) Bar() else Spacer(Modifier.navigationBarsPadding())
            }
        }
        AnimatedVisibility(P.playerOpen && P.current != null, enter = slideInVertically(tween(300, easing = FastOutSlowInEasing)) { it }, exit = slideOutVertically(tween(240)) { it }) { PlayerPage() }
        (P.sheet as? Sheet.FullPage)?.let { s -> key(s.name) { FullPage(s) } }
        P.sheet?.takeIf { it !is Sheet.FullPage }?.let { Sheets(it) }
        P.game?.let { g -> GamePage(g) }
        Box(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = if (P.playerOpen) 36.dp else if (P.current != null) 150.dp else 90.dp)) { AnimatedVisibility(P.notice != null, enter = fadeIn() + slideInVertically { it }, exit = fadeOut()) { var last by remember { mutableStateOf("") }; P.notice?.let { last = it }; Box(Modifier.padding(horizontal = 24.dp).clip(RoundedCornerShape(22.dp)).background(cream).padding(horizontal = 18.dp, vertical = 11.dp)) { T(last, 14, B, if (Look.now.light) roast else ink, align = TextAlign.Center) } } }
        HeartRain()
    }
}
/** hearts fly up when you like a song */
@Composable private fun HeartRain() { val n = P.celebration; if (n == 0 || S.calm) return; key(n) { val a = remember { Animatable(0f) }; LaunchedEffect(n) { a.animateTo(1f, tween(1400, easing = LinearOutSlowInEasing)) }; if (a.value < 1f) Canvas(Modifier.fillMaxSize()) { for (i in 0 until 14) { val x = size.width * ((i * 71 + n * 13) % 100) / 100f; val y = size.height * (1f - a.value * (0.5f + (i * 29 % 50) / 100f)); translate(x + sin(a.value * 6 + i) * 20, y) { scale(density * (0.7f + i % 3 * 0.3f), density * (0.7f + i % 3 * 0.3f), Offset.Zero) { falling("heart", (if (i % 2 == 0) hex(0xff7fb5) else hex(0xffa6cb)).copy((1 - a.value) * 0.9f)) } } } } } }

@Composable private fun Bar() { val t = tabs; Row(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent, roast.copy(0.85f)))).navigationBarsPadding().height(62.dp)) {
    t.forEach { (n, k) -> val on = Nav.tab == n && Nav.pages.isEmpty() || Nav.tab == n; Column(Modifier.weight(1f).fillMaxHeight().testTag("tab-$n").tap(n) { Haptics.tick(); Nav.go(n) }, Arrangement.Center, Alignment.CenterHorizontally) {
        Box(contentAlignment = Alignment.Center) { if (on) { val c = rose; Canvas(Modifier.size(52.dp, 30.dp)) { drawRect(Brush.radialGradient(listOf(c.copy(0.30f), Color.Transparent), center, size.width * 0.5f)) } }; TabIcon(k, on); if (n == "Friends" && Together.id != null) Box(Modifier.align(Alignment.TopEnd).size(8.dp).clip(CircleShape).background(rose)) }
        T(n, 11.5, W, if (on) cream else latte) } } } }
@Composable private fun Side() = Column(Modifier.width(252.dp).fillMaxHeight().background(mocha.copy(0.5f)).systemBarsPadding().padding(horizontal = 10.dp)) {
    Row(Modifier.padding(12.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Cup(38); Title("brew", 32, rose) }
    (tabs + ("Settings" to "settings")).forEach { (n, k) -> val on = Nav.tab == n && Nav.pages.isEmpty(); Row(Modifier.fillMaxWidth().height(46.dp).testTag("tab-$n").clip(RoundedCornerShape(14.dp)).background(rose.copy(if (on) 0.16f else 0f)).tap(n) { Nav.go(n) }.padding(horizontal = 12.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) { TabIcon(k, on); T(n, 16, X, if (on) cream else latte) } }
    T("Playlists", 13, X, faded, Modifier.padding(start = 12.dp, top = 18.dp, bottom = 4.dp)); LazyColumn(Modifier.weight(1f)) { items(playlists(), key = { it.id }) { c -> Row(Modifier.fillMaxWidth().height(50.dp).tap(c.name) { Nav.pages = listOf(c.id) }.padding(horizontal = 12.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) { Cover(c.faceSong, Modifier.size(38.dp), liked = c.id == "liked"); T(c.name, 14.5, B, if (Nav.pages.lastOrNull() == c.id) rose else cream, lines = 1) } } }
}
@Composable private fun Mini(t: Song) { var dx by remember { mutableFloatStateOf(0f) }; var dy by remember { mutableFloatStateOf(0f) }
    Box(Modifier.padding(start = 8.dp, end = 8.dp, bottom = 4.dp).fillMaxWidth().testTag("mini").clip(RoundedCornerShape(14.dp)).background(mocha).pointerInput(Unit) { detectDragGestures({ dx = 0f; dy = 0f }, { if (dy < -60 && abs(dy) > abs(dx)) P.playerOpen = true else if (dx < -110) P.next() else if (dx > 110) P.previous() }) { c, d -> c.consume(); dx += d.x; dy += d.y } }.tap("Open player") { P.playerOpen = true }) {
        if (S.backdrop && t.cover != null) { val k = remember(t.cover) { Art.clouds(t.cover) }; AsyncImage(k, null, Modifier.matchParentSize(), contentScale = ContentScale.Crop); Box(Modifier.matchParentSize().background(roast.copy(0.63f))) }
        Row(Modifier.padding(8.dp), verticalAlignment = Alignment.CenterVertically) { Cover(t, Modifier.size(46.dp)); Column(Modifier.weight(1f).padding(horizontal = 12.dp)) { SongTitle(t); T(t.artist, 13, FontWeightN, latte, lines = 1) }
            HeartBtn(t); if (Together.id == null || Together.host) IconBtn(if (P.playing) "Pause" else "Play", { P.toggle() }) { Glyph(if (P.playing) "pause" else "play", 24) } }
        Line(Modifier.align(Alignment.BottomCenter).padding(horizontal = 12.dp).padding(bottom = 2.dp)) } }
val FontWeightN = androidx.compose.ui.text.font.FontWeight.Normal
@Composable private fun Line(m: Modifier) { val c = cream; val v = veil; Canvas(m.fillMaxWidth().height(2.dp)) { drawLine(v.copy(0.15f), Offset(0f, 1f), Offset(size.width, 1f), size.height, StrokeCap.Round); drawLine(c, Offset(0f, 1f), Offset(size.width * (P.seconds / maxOf(1.0, P.duration)).toFloat().coerceIn(0f, 1f), 1f), size.height, StrokeCap.Round) } }
@Composable fun HeartBtn(t: Song, size: Int = 24) { if (t.host) { IconBtn("The host's copy", { P.say("This is the host's copy. It plays for this session only.") }) { Ic(Icons.Rounded.People, 20, rose) }; return }
    val on = t.id in P.likes; val k = remember { Animatable(1f) }; LaunchedEffect(on) { if (on) { k.snapTo(0.6f); k.animateTo(1f, spring(0.35f, 500f)) } }; IconBtn(if (on) "Unlike" else "Like", { P.like(t) }) { Glyph(if (on) "heartFill" else "heart", size, if (on) rose else cream, Modifier.graphicsLayer { scaleX = k.value; scaleY = k.value }) } }

@Composable fun Page(title: String, m: Modifier = Modifier, settings: Boolean = true, back: (() -> Unit)? = null, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    val st = rememberSaveable(title, saver = androidx.compose.foundation.lazy.LazyListState.Saver) { androidx.compose.foundation.lazy.LazyListState() }; var pulling by remember { mutableStateOf(false) }
    androidx.compose.material3.pulltorefresh.PullToRefreshBox(pulling, { pulling = true; go { P.refresh(); if (P.own) { MyMusic.sync(true); P.applyOwn() }; if (Nav.tab == "Friends") Friends.load(); pulling = false; Haptics.success() } }, m.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize(), st, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 8.dp, bottom = 24.dp)) {
            item("head") { Row(Modifier.fillMaxWidth().padding(bottom = 16.dp).heightIn(min = 42.dp), verticalAlignment = Alignment.CenterVertically) { if (back != null) IconBtn("Back", back, Modifier.offset(x = (-10).dp)) { Glyph("chevLeft", 24) }; T(title, 28, X, m = Modifier.weight(1f), lines = 1); if (settings && !wide) Box(Modifier.size(40.dp).clip(CircleShape).background(mocha).testTag("settings").tap("Settings") { Nav.go("Settings") }, Alignment.Center) { T(P.name.take(1).uppercase(), 16, X, pale) } } }
            content() }
        Box(Modifier.fillMaxWidth().height(WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 10.dp).background(Brush.verticalGradient(0f to roast.copy(0.96f), 0.72f to roast.copy(0.9f), 1f to Color.Transparent))) }
}
@Composable fun FullPage(s: Sheet.FullPage) { val close = { P.sheet = null }
    Box(Modifier.fillMaxSize().background(roast).pointerInput(Unit) {}) { when (s.name) { "Update" -> UpdatePage(close); "Recap" -> RecapPage(close); "Guess" -> GuessPage(close); "Clock" -> ClockPage(close); "Computer" -> ComputerPage(close); "Check" -> CheckPage(close); "ProfileEdit" -> ProfileEditor(close); "Badges" -> BadgesPage(close); "Trash" -> TrashPage(close); "Smart" -> SmartPage(s.arg as? SmartList, close); "ImportList" -> ImportPage(close); "Order" -> OrderPage(s.arg as? OrderJob, close); "Calendar" -> CalendarPage(close); else -> close() } } }
@Composable fun Full(title: String, close: () -> Unit, action: String? = null, enabled: Boolean = true, go: () -> Unit = {}, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxSize().safeDrawingPadding()) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) { IconBtn("Close", close) { Ic(Icons.Rounded.Close, 24) }; T(title, 18, X, m = Modifier.weight(1f).padding(start = 6.dp), lines = 1); if (action != null) Pill(action, go, Modifier.padding(end = 8.dp), enabled = enabled, h = 38) }
    Column(Modifier.weight(1f).align(Alignment.CenterHorizontally).widthIn(max = 720.dp).fillMaxWidth(), content = content) }
