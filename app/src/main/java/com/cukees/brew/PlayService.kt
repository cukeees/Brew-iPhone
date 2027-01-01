package com.cukees.brew

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.service.quicksettings.TileService
import android.widget.RemoteViews
import androidx.media3.common.*
import androidx.media3.common.util.BitmapLoader
import androidx.media3.session.*
import coil.imageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import coil.size.Scale
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.SettableFuture
import kotlinx.coroutines.*
import java.io.File

/** covers, wherever they live */
object Art {
    fun model(cover: String?, large: Boolean): Any? { val k = cover ?: return null; Downloads.cover(k, large)?.let { return it }; if (k.startsWith("http")) return k; if (k.startsWith("l_") || k.startsWith("pic_") || k.startsWith("tog_")) return null
        if (large && Downloads.offline) Downloads.cover(k, false)?.let { return it }; return API.root + "/m/c/" + k + if (large) "" else ".t" }
    suspend fun bitmap(s: Song, size: Int): Bitmap? = bitmap(s.cover, size)
    suspend fun bitmap(cover: String?, size: Int): Bitmap? = withContext(IO) { for (m in listOfNotNull(model(cover, size > 240), model(cover, false)).distinct()) { val r = app.imageLoader.execute(ImageRequest.Builder(app).data(m).size(size).scale(Scale.FILL).allowHardware(false).build()); ((r as? SuccessResult)?.drawable as? android.graphics.drawable.BitmapDrawable)?.bitmap?.let { return@withContext it } }; null }
    fun soft(b: Bitmap): Bitmap = if (b.config == Bitmap.Config.HARDWARE) b.copy(Bitmap.Config.ARGB_8888, false) else b
    /** a soft cloud of the cover's colours. Made here because Android's own blur does nothing on phones older than Android 12 */
    fun cloud(src: Bitmap): Bitmap { val n = 192; val r = 19; val b = Bitmap.createScaledBitmap(Pics.fill(soft(src), 240, 240), n, n, true); var a = IntArray(n * n); b.getPixels(a, 0, n, 0, 0, n, n); val w = 2 * r + 1
        repeat(6) { val o = IntArray(n * n)   // three rounds in each direction: the picture is turned every time
            for (y in 0 until n) { var x0 = 0; var x1 = 0; var x2 = 0; fun at(i: Int) = a[y * n + i.coerceIn(0, n - 1)]
                for (i in -r..r) { val c = at(i); x0 += c shr 16 and 255; x1 += c shr 8 and 255; x2 += c and 255 }
                for (x in 0 until n) { o[x * n + y] = (255 shl 24) or (x0 / w shl 16) or (x1 / w shl 8) or (x2 / w); val p = at(x + r + 1); val q = at(x - r); x0 += (p shr 16 and 255) - (q shr 16 and 255); x1 += (p shr 8 and 255) - (q shr 8 and 255); x2 += (p and 255) - (q and 255) } }
            a = o }
        return Bitmap.createBitmap(a, n, n, Bitmap.Config.ARGB_8888) }
    private object Cloud : coil.transform.Transformation { override val cacheKey = "cloud1"; override suspend fun transform(input: Bitmap, size: coil.size.Size) = cloud(input) }
    fun clouds(cover: String?): ImageRequest? = model(cover, false)?.let { ImageRequest.Builder(app).data(it).size(240).scale(Scale.FILL).allowHardware(false).transformations(Cloud).crossfade(300).build() }
    val cup: Bitmap by lazy { val d = app.getDrawable(R.drawable.g_cup)!!; val b = Bitmap.createBitmap(400, 400, Bitmap.Config.ARGB_8888); val c = android.graphics.Canvas(b); c.drawColor(0xFF3A2230.toInt()); d.setBounds(90, 90, 310, 310); d.draw(c); b }
    fun uri(s: Song): Uri = Uri.parse("content://com.cukees.brew.covers/c/" + Uri.encode(s.cover ?: "none"))
}
/** covers for the notification, the car and Android's own player */
class CoverProvider : ContentProvider() {
    override fun onCreate() = true
    override fun openFile(u: Uri, mode: String): ParcelFileDescriptor? {
        val k = u.lastPathSegment ?: return null; val d = File(context!!.cacheDir, "covers").also { it.mkdirs() }; val f = File(d, BrewFiles.safe(k).take(90) + ".jpg")
        if (!f.exists()) { val b = if (k == "none") Art.cup else runBlocking { withTimeoutOrNull(8000) { Art.bitmap(k, 512) } } ?: Art.cup; if (b === Art.cup && k != "none") { val t = File(d, "none.jpg"); if (!t.exists()) Pics.write(b, t, 85); return ParcelFileDescriptor.open(t, ParcelFileDescriptor.MODE_READ_ONLY) }; Pics.write(Art.soft(b), f, 85); d.listFiles()?.takeIf { it.size > 400 }?.sortedBy { it.lastModified() }?.take(150)?.forEach { it.delete() } }
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
    }
    override fun getType(u: Uri) = "image/jpeg"
    override fun query(u: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun insert(u: Uri, v: ContentValues?): Uri? = null
    override fun delete(u: Uri, s: String?, a: Array<String>?) = 0
    override fun update(u: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0
}
private class CoverLoader : BitmapLoader {
    override fun supportsMimeType(m: String) = m.startsWith("image/")
    override fun decodeBitmap(d: ByteArray): ListenableFuture<Bitmap> = android.graphics.BitmapFactory.decodeByteArray(d, 0, d.size)?.let { Futures.immediateFuture(it) } ?: Futures.immediateFailedFuture(IllegalArgumentException())
    override fun loadBitmap(u: Uri): ListenableFuture<Bitmap> { val f = SettableFuture.create<Bitmap>(); main.launch { f.set(runCatching { Art.bitmap(u.lastPathSegment?.takeIf { it != "none" }, 640) }.getOrNull() ?: Art.cup) }; return f }
}

/** Brew's player for Android: the notification, the lock screen, headphones, the watch, Assistant and Android Auto */
class PlayService : MediaLibraryService() {
    private var session: MediaLibrarySession? = null
    companion object {
        private var controller: ListenableFuture<MediaController>? = null
        /** makes sure the service runs: Android then keeps the music going with the screen off */
        fun wake() { if (controller != null) return; controller = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlayService::class.java))).buildAsync() }
        fun stop() { controller?.let { MediaController.releaseFuture(it) }; controller = null }
        private var shown = ""
        fun changed() {
            val s = P.current ?: return; val line = P.lockLine; val k = s.id + s.title + s.artist + s.cover + line + (s.id in P.likes) + P.shuffled + P.repeat; if (k == shown || !P.loaded) return; shown = k
            val x = P.exo; val i = x.currentMediaItemIndex; val c = x.currentMediaItem ?: return; x.replaceMediaItem(i, c.buildUpon().setMediaMetadata(P.meta(s, line)).build()); live?.buttons()
        }
        private var live: PlayService? = null
    }
    private val likeCmd = SessionCommand("like", Bundle.EMPTY); private val shuffleCmd = SessionCommand("shuffle", Bundle.EMPTY)
    private fun buttons() { val on = P.current?.id in P.likes; session?.setCustomLayout(listOf(CommandButton.Builder().setDisplayName(if (on) "Unlike" else "Like").setIconResId(if (on) R.drawable.ic_heart_on else R.drawable.ic_heart_off).setSessionCommand(likeCmd).build(), CommandButton.Builder().setDisplayName("Shuffle").setIconResId(R.drawable.ic_shuffle).setSessionCommand(shuffleCmd).build())) }
    override fun onCreate() {
        super.onCreate(); live = this
        setMediaNotificationProvider(DefaultMediaNotificationProvider.Builder(this).setChannelId("play").setChannelName(R.string.app_name).build().apply { setSmallIcon(R.drawable.ic_note) })
        val open = PendingIntent.getActivity(this, 1, Intent(this, MainActivity::class.java).setAction("brew.player").addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session = MediaLibrarySession.Builder(this, Face(P.exo), Calls()).setSessionActivity(open).setBitmapLoader(CacheBitmapLoader(CoverLoader())).build(); buttons(); if (!P.signedIn) main.launch { P.refresh() }
    }
    override fun onGetSession(c: MediaSession.ControllerInfo) = session
    override fun onTaskRemoved(i: Intent?) { if (!P.playing) { P.saveSession(); stopSelf() } }
    override fun onDestroy() { live = null; P.saveSession(); session?.release(); session = null; super.onDestroy() }

    /** next, back and play go through Brew itself (queue, sessions, sleep timer) */
    private class Face(p: Player) : ForwardingPlayer(p) {
        override fun getAvailableCommands(): Player.Commands = super.getAvailableCommands().buildUpon().addAll(COMMAND_SEEK_TO_NEXT, COMMAND_SEEK_TO_PREVIOUS, COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM, COMMAND_PLAY_PAUSE, COMMAND_PREPARE, COMMAND_SET_MEDIA_ITEM, COMMAND_CHANGE_MEDIA_ITEMS).build()
        override fun isCommandAvailable(c: Int) = availableCommands.contains(c)
        override fun play() { if (!P.hostControls()) P.resume() }
        override fun pause() { if (!P.hostControls()) P.pause() }
        override fun setPlayWhenReady(b: Boolean) { if (b) play() else pause() }
        override fun seekToNext() = P.next(); override fun seekToNextMediaItem() = P.next(); override fun seekToPrevious() = P.previous(); override fun seekToPreviousMediaItem() = P.previous()
        override fun hasNextMediaItem() = P.index + 1 < P.queue.size || P.repeat == 2; override fun hasPreviousMediaItem() = true
        override fun seekTo(ms: Long) { if (!P.hostControls()) P.seek(ms / 1000.0) }
        override fun setMediaItems(l: List<MediaItem>) {}
        override fun setMediaItems(l: List<MediaItem>, r: Boolean) {}
        override fun setMediaItems(l: List<MediaItem>, i: Int, p: Long) {}
        override fun setMediaItem(i: MediaItem) {}
        override fun setMediaItem(i: MediaItem, p: Long) {}
        override fun setMediaItem(i: MediaItem, r: Boolean) {}
        override fun addMediaItems(l: List<MediaItem>) {}
        override fun addMediaItems(i: Int, l: List<MediaItem>) {}
        override fun prepare() {}
        override fun stop() { P.pause() }
    }
    private fun song(s: Song, from: String): MediaItem = MediaItem.Builder().setMediaId("s|$from|" + s.id).setMediaMetadata(MediaMetadata.Builder().setTitle(s.title).setArtist(s.artist).setArtworkUri(Art.uri(s)).setIsPlayable(true).setIsBrowsable(false).setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC).build()).build()
    private fun dir(id: String, title: String, sub: String? = null, face: Song? = null, play: Boolean = false): MediaItem = MediaItem.Builder().setMediaId(id).setMediaMetadata(MediaMetadata.Builder().setTitle(title).setSubtitle(sub).apply { face?.let { setArtworkUri(Art.uri(it)) } }.setIsPlayable(play).setIsBrowsable(!play).setMediaType(if (play) MediaMetadata.MEDIA_TYPE_MIXED else MediaMetadata.MEDIA_TYPE_FOLDER_MIXED).build()).build()
    private fun recent() = P.recent.entries.sortedByDescending { it.value }.mapNotNull { P.catalog.lookup[it.key] }.take(40)
    private fun songs(id: String): List<Song> = when { id == "liked" -> P.liked; id == "recent" -> recent(); id == "all" -> P.mains(P.songs); id.startsWith("mix:") -> P.mixes.firstOrNull { "mix:" + it.id == id }?.let { P.card(it).tracks } ?: emptyList(); else -> (P.catalog.albums + P.catalog.artists + Mixes.cards()).firstOrNull { it.id == id }?.tracks ?: emptyList() }
    private fun children(id: String): List<MediaItem> = when (id) {
        "root" -> listOf(dir("home", "Home"), dir("lists", "Playlists"), dir("albums", "Albums"), dir("artists", "Artists"))
        "home" -> listOfNotNull(if (P.songs.isNotEmpty()) dir("p|shuffle", "Shuffle all", count(P.songs.size, "song"), null, true) else null, if (P.likes.isNotEmpty()) dir("liked", "Liked Songs", count(P.likes.size, "song"), P.liked.firstOrNull()) else null) + Mixes.cards().map { dir(it.id, it.name, it.subtitle, it.faceSong) } + recent().take(20).map { song(it, "recent") }
        "lists" -> P.mixCards.map { dir(it.id, it.name, it.subtitle, it.faceSong) } + Smart.cards().map { dir(it.id, it.name, it.subtitle, it.faceSong) }
        "albums" -> P.catalog.albums.sortedBy { it.name.lowercase() }.map { dir(it.id, it.name, it.subtitle, it.faceSong) }
        "artists" -> P.catalog.artists.map { dir(it.id, it.name, it.subtitle, it.faceSong) }
        else -> songs(id).map { song(it, id) }
    }
    private inner class Calls : MediaLibrarySession.Callback {
        private fun <T> later(f: suspend () -> T): ListenableFuture<T> { val r = SettableFuture.create<T>(); main.launch { try { if (!P.signedIn) { P.refresh(); withTimeoutOrNull(8000) { while (!P.signedIn) delay(100) } }; r.set(f()) } catch (e: Throwable) { r.setException(e) } }; return r }
        override fun onConnect(s: MediaSession, c: MediaSession.ControllerInfo): MediaSession.ConnectionResult = MediaSession.ConnectionResult.AcceptedResultBuilder(s).setAvailableSessionCommands(MediaSession.ConnectionResult.DEFAULT_SESSION_AND_LIBRARY_COMMANDS.buildUpon().add(likeCmd).add(shuffleCmd).build()).build()
        override fun onCustomCommand(s: MediaSession, c: MediaSession.ControllerInfo, k: SessionCommand, a: Bundle): ListenableFuture<SessionResult> { if (k.customAction == "like") P.current?.let { P.like(it) } else if (k.customAction == "shuffle") { P.shuffle(); changed() }; return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS)) }
        override fun onGetLibraryRoot(s: MediaLibrarySession, c: MediaSession.ControllerInfo, p: LibraryParams?) = Futures.immediateFuture(LibraryResult.ofItem(dir("root", "Brew"), p))
        override fun onGetItem(s: MediaLibrarySession, c: MediaSession.ControllerInfo, id: String): ListenableFuture<LibraryResult<MediaItem>> = later { P.catalog.lookup[id.substringAfterLast('|')]?.let { LibraryResult.ofItem(song(it, "all"), null) } ?: LibraryResult.ofItem(dir(id, "Brew"), null) }
        override fun onGetChildren(s: MediaLibrarySession, c: MediaSession.ControllerInfo, id: String, page: Int, size: Int, p: LibraryParams?): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> = later { LibraryResult.ofItemList(ImmutableList.copyOf(children(id).drop(page * size).take(size.coerceAtMost(500))), p) }
        private fun find(q: String) = Find.rank(P.songs, q) { it.title + " " + it.artist + " " + (it.m.album ?: "") }
        override fun onSearch(s: MediaLibrarySession, c: MediaSession.ControllerInfo, q: String, p: LibraryParams?): ListenableFuture<LibraryResult<Void>> = later { s.notifySearchResultChanged(c, q, find(q).size.coerceAtMost(100), p); LibraryResult.ofVoid() }
        override fun onGetSearchResult(s: MediaLibrarySession, c: MediaSession.ControllerInfo, q: String, page: Int, size: Int, p: LibraryParams?): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> = later { LibraryResult.ofItemList(ImmutableList.copyOf(find(q).take(100).drop(page * size).take(size).map { song(it, "all") }), p) }
        override fun onAddMediaItems(s: MediaSession, c: MediaSession.ControllerInfo, l: MutableList<MediaItem>): ListenableFuture<MutableList<MediaItem>> = Futures.immediateFuture(l)
        override fun onSetMediaItems(s: MediaSession, c: MediaSession.ControllerInfo, l: MutableList<MediaItem>, i: Int, at: Long): ListenableFuture<MediaSession.MediaItemsWithStartPosition> = later { l.firstOrNull()?.let { x -> val q = x.requestMetadata.searchQuery; if (q != null) say(q) else ask(x.mediaId) }; MediaSession.MediaItemsWithStartPosition(l, i, at) }
        override fun onPlaybackResumption(s: MediaSession, c: MediaSession.ControllerInfo): ListenableFuture<MediaSession.MediaItemsWithStartPosition> = later { P.resume(); MediaSession.MediaItemsWithStartPosition(listOfNotNull(P.current?.let { song(it, "all") }), 0, 0) }
        private fun ask(id: String) { if (id.startsWith("p|")) { Voice.start(id.drop(2)); return }; val a = id.split("|", limit = 3); if (a.size < 3) { P.begin(P.mains(songs(id)), 0, "Brew"); return }; val l = songs(a[1]).ifEmpty { listOfNotNull(P.catalog.lookup[a[2]]) }; val at = l.indexOfFirst { it.id == a[2] }; if (at >= 0) P.begin(l, at, "Brew") else P.catalog.lookup[a[2]]?.let { P.begin(listOf(it), 0, "Brew") } }
        private fun say(q: String) { Voice.search(q) }
    }
}
/** "Play … on Brew", shortcuts, widgets */
object Voice {
    fun start(w: String): Boolean {
        when { w == "liked" -> P.begin(P.liked, 0, "Liked Songs"); w == "shuffle" -> P.begin(P.mains(P.songs), 0, "Brew", true)
            w == "recent" -> P.begin(P.recent.entries.sortedByDescending { it.value }.mapNotNull { P.catalog.lookup[it.key] }.take(100), 0, "Recently played")
            w.startsWith("song:") -> P.catalog.lookup[w.drop(5)]?.let { P.begin(listOf(it), 0, "Brew") } ?: return false; else -> return false }
        return true
    }
    fun search(q: String): Boolean { if (q.isBlank()) { if (P.current != null) P.resume() else start("shuffle"); return true }
        (P.mixCards + P.catalog.artists + P.catalog.albums).firstOrNull { Song.key(it.name) == Song.key(q) && it.tracks.isNotEmpty() }?.let { P.begin(P.mains(it.tracks), 0, it.name, it.round); return true }
        val l = Find.rank(P.songs, q) { it.title + " " + it.artist + " " + it.title }; if (l.isEmpty()) { P.say("Nothing found for “$q”"); return false }; P.begin(l, 0, "“$q”"); return true }
}
class Buttons : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) { val a = i.getStringExtra("do") ?: return; val r = goAsync(); main.launch { try { if (!P.signedIn) { P.refresh(); withTimeoutOrNull(6000) { while (!P.signedIn) delay(80) } }; PlayService.wake()
        when (a) { "toggle" -> P.toggle(); "next" -> P.next(); "prev" -> P.previous(); else -> Voice.start(a) }; delay(700) } finally { r.finish() } } }
}
class Tile : TileService() {
    override fun onStartListening() { qsTile?.apply { state = if (P.playing) android.service.quicksettings.Tile.STATE_ACTIVE else android.service.quicksettings.Tile.STATE_INACTIVE; label = P.current?.title ?: "Brew"; updateTile() } }
    override fun onClick() { sendBroadcast(Intent(this, Buttons::class.java).putExtra("do", if (P.current != null) "toggle" else "shuffle")); qsTile?.apply { state = if (P.playing) 1 else 2; updateTile() } }
}

object Widgets {
    private val mgr get() = AppWidgetManager.getInstance(app); private var job: Job? = null
    fun ids(c: Class<*>): IntArray = runCatching { mgr.getAppWidgetIds(ComponentName(app, c)) }.getOrDefault(IntArray(0))
    private fun does(a: String) = PendingIntent.getBroadcast(app, a.hashCode(), Intent(app, Buttons::class.java).putExtra("do", a), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    private fun open(a: String) = PendingIntent.getActivity(app, a.hashCode(), Intent(app, MainActivity::class.java).setAction(a).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    fun round(b: Bitmap, px: Int = 180): Bitmap { val s = Pics.fill(Art.soft(b), px, px); val o = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888); val p = android.graphics.Paint(3).apply { shader = android.graphics.BitmapShader(s, android.graphics.Shader.TileMode.CLAMP, android.graphics.Shader.TileMode.CLAMP) }; android.graphics.Canvas(o).drawRoundRect(0f, 0f, px.toFloat(), px.toFloat(), px * 0.2f, px * 0.2f, p); return o }
    fun update() { val a = ids(NowWidget::class.java); val b = ids(LyricsWidget::class.java); val r = ids(RecentWidget::class.java); if (a.isEmpty() && b.isEmpty() && r.isEmpty()) return
        job?.cancel(); job = main.launch { delay(120); val s = P.current; val cover = withContext(Dispatchers.Default) { round(s?.let { Art.bitmap(it, 200) } ?: Art.cup) }
            val play = if (P.playing) R.drawable.ic_pause else R.drawable.ic_play
            if (a.isNotEmpty()) mgr.updateAppWidget(a, RemoteViews(app.packageName, R.layout.w_now).apply { setTextViewText(R.id.title, s?.title ?: "Open Brew"); setTextViewText(R.id.artist, s?.artist ?: "and play a song"); setImageViewBitmap(R.id.cover, cover); setImageViewResource(R.id.play, play); setOnClickPendingIntent(R.id.play, does("toggle")); setOnClickPendingIntent(R.id.next, does("next")); setOnClickPendingIntent(R.id.root, open("brew.player")) })
            if (b.isNotEmpty()) mgr.updateAppWidget(b, lyrics(play))
            if (r.isNotEmpty()) { val l = P.recent.entries.sortedByDescending { it.value }.mapNotNull { P.catalog.lookup[it.key] }.take(4); val v = RemoteViews(app.packageName, R.layout.w_recent); val box = listOf(R.id.b0, R.id.b1, R.id.b2, R.id.b3); val im = listOf(R.id.c0, R.id.c1, R.id.c2, R.id.c3); val tx = listOf(R.id.t0, R.id.t1, R.id.t2, R.id.t3)
                for (k in 0 until 4) { val x = l.getOrNull(k); v.setTextViewText(tx[k], x?.title ?: ""); if (x != null) { v.setImageViewBitmap(im[k], withContext(Dispatchers.Default) { round(Art.bitmap(x, 160) ?: Art.cup, 150) }); v.setOnClickPendingIntent(box[k], does("song:" + x.id)) } else v.setImageViewBitmap(im[k], null) }; v.setOnClickPendingIntent(R.id.root, open("brew.home")); mgr.updateAppWidget(r, v) } } }
    private fun lyrics(play: Int) = RemoteViews(app.packageName, R.layout.w_lyrics).apply { val s = P.current; setTextViewText(R.id.line, P.lockLine ?: if (s == null) "♪" else if (s.hasLyrics) "♪ ♪ ♪" else s.title); setTextViewText(R.id.title, s?.let { it.title + " · " + it.artist } ?: "Open Brew and play a song"); setImageViewResource(R.id.play, play); setOnClickPendingIntent(R.id.play, does("toggle")); setOnClickPendingIntent(R.id.root, open("brew.lyrics")) }
    fun line() { val b = ids(LyricsWidget::class.java); if (b.isNotEmpty()) mgr.updateAppWidget(b, lyrics(if (P.playing) R.drawable.ic_pause else R.drawable.ic_play)) }
}
open class WidgetBase : AppWidgetProvider() { override fun onUpdate(c: Context, m: AppWidgetManager, i: IntArray) { if (!P.signedIn) main.launch { P.refresh(); Widgets.update() }; Widgets.update() } }
class NowWidget : WidgetBase()
class LyricsWidget : WidgetBase()
class RecentWidget : WidgetBase()
