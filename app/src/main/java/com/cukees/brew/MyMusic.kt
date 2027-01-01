package com.cukees.brew

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.documentfile.provider.DocumentFile
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*
import java.io.File
import java.security.MessageDigest

/**
 * Your own music files, like on the iPhone: songs are matched across your devices by title + artist (a fingerprint), and only text
 * goes through cukees.com (/api/local): likes, plays, playlists and lyrics. Never the audio.
 * On Android a song can also stay where it is on the phone ("m:<path>"): Brew then only reads it and never changes or deletes it.
 */
@Serializable data class Item(val id: String, var file: String, var origin: String, var title: String, var artist: String, var album: String = "", var duration: Double = 0.0,
    var cover: String? = null, var added: Double = 0.0, var bytes: Long = 0, var lyrics: Boolean = false, var lyricsSent: Boolean = false, var fp: String = "", var sha: String? = null,
    var track: Int = 0, var disc: Int = 0, var orderAt: Double = 0.0, var genre: String = "", var year: String = "", var albumArtist: String = "") {
    val onPhone get() = file.startsWith("m:")
}
@Serializable data class CloudSong(val fp: String, val title: String, val artist: String, val album: String, val albumArtist: String, val genre: String, val year: String, val track: Int, val disc: Int, val duration: Double, val cover: Boolean, val bytes: Long, val added: Double)
@Serializable data class CloudRoom(val used: Long = 0, val limit: Long = 0, val running: Boolean = false, val ending: Boolean = false, val until: Double = 0.0)
@Serializable data class Mark(val lk: Boolean = false, val la: Double = 0.0, val pc: Int = 0, val lp: Double = 0.0)
@Serializable data class ListEntry(val id: String, val name: String, val fps: List<String>, val at: Double, val made: Double)
@Serializable data class Gone(val id: String, val at: Double, val item: Item? = null, val list: ListEntry? = null) { val left get() = kotlin.math.ceil(30 - (now() - at) / 86_400_000).toInt().coerceAtLeast(0) }
@Serializable class Saved(val items: ArrayList<Item> = ArrayList(), val marks: HashMap<String, Mark> = HashMap(), val lists: ArrayList<ListEntry> = ArrayList(), val gone: HashMap<String, Double> = HashMap(),
    val dirty: HashSet<String> = HashSet(), val remote: HashMap<String, String> = HashMap(), val lyr: HashSet<String> = HashSet(), var since: Double = 0.0, var after: String = "",
    val art: HashMap<String, String> = HashMap(), var cloud: List<CloudSong> = emptyList(), var room: CloudRoom? = null, val lyrAt: HashMap<String, Double> = HashMap(),
    val lyrGone: HashSet<String> = HashSet(), val lyrWant: HashSet<String> = HashSet(), val lyrNo: HashMap<String, List<String>> = HashMap(), val artOut: HashMap<String, String> = HashMap(),
    val skip: HashSet<String> = HashSet(), var trash: List<Gone> = emptyList())
class Report(var added: Int = 0, var same: Int = 0, var failed: Int = 0, var lyrics: Int = 0, var gone: Int = 0) {
    fun said(): String = listOfNotNull(if (added > 0) count(added, "song") + " added" else null, if (lyrics > 0) count(lyrics, "lyric file") + " added" else null, if (same > 0) "$same already here" else null,
        if (failed > 0) "$failed couldn't be read" else null, if (gone > 0) "$gone no longer on this phone" else null).joinToString(" · ").ifEmpty { "Nothing new found" }
}
class Tags(var title: String? = null, var artist: String? = null, var album: String? = null, var albumArtist: String? = null, var genre: String? = null, var year: String? = null, var duration: Double = 0.0, var art: ByteArray? = null, var track: Int = 0, var disc: Int = 0, var playable: Boolean = false)

object MyMusic {
    private val js = Json { ignoreUnknownKeys = true; encodeDefaults = false; isLenient = true }
    val folder: File by lazy { File(app.filesDir, "Brew Music").also { f -> listOf("files", "covers", "lyrics", "trash").forEach { File(f, it).mkdirs() } } }
    var saved = Saved(); private set
    /** goes up with every change, so the screens follow */
    var rev by mutableIntStateOf(0); private set
    var working by mutableStateOf(false); private set
    var importing by mutableStateOf("")
    var problem by mutableStateOf<String?>(null)
    var syncedAt by mutableStateOf<Double?>(null)
    var account = -1; private set
    var cloudOn = false
    private var serial = 0
    private var soonJob: Job? = null
    private var storeJob: Job? = null
    private var lastPull = 0.0
    private var lastCloud = 0.0
    private var byId = HashMap<String, Item>()
    private var byFp = HashMap<String, ArrayList<Item>>()
    private var sharedIds = HashMap<String, String>()
    val audioTypes = setOf("mp3", "m4a", "m4b", "flac", "wav", "ogg", "oga", "opus", "aac", "aif", "aiff", "mka", "mp4", "3gp", "wma", "alac")
    val lyricTypes = setOf("lrc", "txt", "json")

    private fun index() { byId = HashMap(); byFp = HashMap(); for (i in saved.items) { byId[i.id] = i; byFp.getOrPut(i.fp) { ArrayList() }.add(i) }; rev++ }
    private fun indexFile(a: Int = account) = File(folder, "library-$a.json")
    suspend fun open(id: Int) {
        if (id == account) return
        account = id
        val got = withContext(IO) { runCatching { js.decodeFromString<Saved>(indexFile(id).readText()) }.getOrNull() ?: runCatching { js.decodeFromString<Saved>(File(folder, "library-$id.json.old").readText()) }.getOrNull() }
        if (account != id) return
        saved = got ?: Saved(); syncedAt = null; lastPull = 0.0; lastCloud = 0.0; problem = null; index(); burnOld()
    }
    fun close() { storeNow(); soonJob?.cancel(); account = -1; saved = Saved(); syncedAt = null; cloudOn = false; lastCloud = 0.0; sharedIds = HashMap(); index() }
    private fun store() { storeJob?.cancel(); storeJob = main.launch { delay(350); storeNow() } }
    fun storeNow() {
        if (account < 0) return
        storeJob?.cancel(); storeJob = null
        runCatching {
            val text = js.encodeToString(saved); val f = indexFile(); val t = File(f.path + ".new")
            t.writeText(text); if (f.exists()) { val o = File(f.path + ".old"); o.delete(); f.renameTo(o) }; t.renameTo(f)
        }
    }
    private fun changed() { index(); store() }

    // ---------------- what the player shows
    fun path(i: Item): File = if (i.onPhone) File(i.file.drop(2)) else File(folder, "files/" + i.file)
    fun file(id: String): File? = byId[id]?.let { path(it) }?.takeIf { it.exists() }
    fun item(id: String) = byId[id]
    val count get() = saved.items.size
    val cloudSongs: List<CloudSong> get() = saved.cloud.filter { it.fp !in byFp }
    fun songs(): List<Song> = saved.items.map { i ->
        Song(i.id, "", i.cover, Meta(i.title, i.artist, i.album.ifEmpty { null }, null, i.albumArtist.ifEmpty { null }, i.genre.ifEmpty { null }, i.disc.takeIf { it > 0 }, i.track.takeIf { it > 0 }, null, i.duration.takeIf { it > 0 }, i.year.ifEmpty { null }), i.added, hasLyrics = i.lyrics)
    } + cloudSongs.mapNotNull { c -> BrewFiles.cloudId(c.fp)?.let { id ->
        Song(id, "p/" + id.drop(1), if (c.cover) "p-" + id.drop(1) else null, Meta(c.title, c.artist, c.album.ifEmpty { null }, null, c.albumArtist.ifEmpty { null }, c.genre.ifEmpty { null }, c.disc.takeIf { it > 0 }, c.track.takeIf { it > 0 }, null, c.duration.takeIf { it > 0 }, c.year.ifEmpty { null }), c.added, hasLyrics = c.fp in saved.lyr) } }
    fun setShared(l: List<Song>) { sharedIds = HashMap(l.associate { it.id to BrewFiles.fingerprint(it.title, it.artist) }) }
    private fun idsByFp(): Map<String, String> {
        val out = HashMap<String, String>()
        for (i in saved.items) out.putIfAbsent(i.fp, i.id)
        for (c in cloudSongs) BrewFiles.cloudId(c.fp)?.let { out.putIfAbsent(c.fp, it) }
        for ((id, fp) in sharedIds.toSortedMap()) out.putIfAbsent(fp, id)
        return out
    }
    fun mixes(): List<Mix> { val m = idsByFp(); return saved.lists.map { l -> Mix(l.id, l.name, l.fps.mapNotNull { m[it] }) } }
    fun fp(id: String): String? = BrewFiles.cloudFp(id)?.let { f -> f.takeIf { saved.cloud.any { c -> c.fp == f } } } ?: byId[id]?.fp
    private fun listFp(id: String) = fp(id) ?: sharedIds[id]
    fun mark(id: String) = fp(id)?.let { saved.marks[it] } ?: Mark()

    // ---------------- changes made here
    fun like(id: String, on: Boolean) { val f = fp(id) ?: return; saved.marks[f] = (saved.marks[f] ?: Mark()).copy(lk = on, la = now()); saved.dirty.add(f); store(); soon() }
    fun played(id: String, at: Double) { val f = fp(id) ?: return; val m = saved.marks[f] ?: Mark(); saved.marks[f] = m.copy(pc = m.pc + 1, lp = maxOf(m.lp, at)); saved.dirty.add(f); store(); soon() }
    fun setOrder(ids: List<String>) { val at = now(); ids.forEachIndexed { n, id -> byId[id]?.let { it.track = n + 1; it.disc = 0; it.orderAt = at; saved.dirty.add(it.fp) } }; changed(); soon() }
    private fun newId() = "i" + java.util.UUID.randomUUID().toString().replace("-", "").take(15)
    fun newList(name: String, ids: List<String>): Mix { val id = newId(); saved.lists.add(ListEntry(id, name, ids.mapNotNull { listFp(it) }, now(), now())); saved.dirty.add("pl:$id"); store(); soon(); return Mix(id, name, ids) }
    fun updateList(id: String, name: String?, ids: List<String>?) {
        val i = saved.lists.indexOfFirst { it.id == id }; if (i < 0) return
        val old = saved.lists[i]; val known = idsByFp()
        saved.lists[i] = old.copy(name = name ?: old.name, fps = ids?.let { l -> BrewFiles.keepUnseen(l.mapNotNull { listFp(it) }, old.fps) { it in known } } ?: old.fps, at = now())
        saved.dirty.add("pl:$id"); store(); soon()
    }
    fun deleteList(id: String) {
        saved.lists.firstOrNull { it.id == id }?.let { l -> if (l.fps.isNotEmpty()) saved.trash = listOf(Gone("pl:$id", now(), list = l)) + saved.trash.filter { it.id != "pl:$id" } }
        saved.lists.removeAll { it.id == id }; saved.gone[id] = now(); saved.dirty.add("pl:$id"); changed(); soon()
    }
    fun lyricsFile(id: String) = File(folder, "lyrics/" + BrewFiles.safe(id) + ".json")
    fun lyrics(id: String): String? = lyricsFile(id).takeIf { it.exists() }?.let { runCatching { it.readText() }.getOrNull() }
    fun coverFile(key: String, large: Boolean): File = File(folder, "covers/" + BrewFiles.safe(key) + if (large) ".jpg" else ".t.jpg")

    // ---------------- recently deleted (30 days)
    private fun box(id: String) = File(folder, "trash/$account-" + BrewFiles.safe(id))
    suspend fun remove(ids: Set<String>) {
        val out = saved.items.filter { it.id in ids }
        saved.items.removeAll { it.id in ids }; val fresh = ArrayList<Gone>()
        withContext(IO) {
            for (i in out) {
                val b = box(i.id); b.deleteRecursively(); b.mkdirs()
                if (!i.onPhone) path(i).let { if (it.exists()) it.renameTo(File(b, "audio")) }
                lyricsFile(i.id).let { if (it.exists()) it.renameTo(File(b, "lyrics")) }
                i.cover?.let { c -> for (l in listOf(true, false)) coverFile(c, l).let { f -> if (f.exists()) runCatching { f.copyTo(File(b, if (l) "cover" else "thumb"), true) } } }
                fresh.add(Gone(i.id, now(), i))
            }
        }
        for (i in out) if (i.onPhone) saved.skip.add(i.file.drop(2))
        val keep = fresh.map { it.id }.toSet(); saved.trash = fresh + saved.trash.filter { it.id !in keep }
        dropCovers(out.mapNotNull { it.cover }); changed()
    }
    private fun dropCovers(keys: Collection<String>) { val used = saved.items.mapNotNull { it.cover }.toSet(); for (k in keys.toSet()) if (k !in used) { coverFile(k, true).delete(); coverFile(k, false).delete() } }
    fun bring(g: Gone): String {
        g.list?.let { l -> val id = newId(); saved.lists.add(l.copy(id = id, at = now())); saved.dirty.add("pl:$id"); saved.trash = saved.trash.filter { it.id != g.id }; changed(); soon(); return "“${l.name}” is back" }
        val i = g.item ?: return "That didn't work."
        if (saved.items.any { it.id == i.id || (it.sha != null && it.sha == i.sha) || (it.onPhone && it.file == i.file) }) { burn(g); return "This song is in Brew already" }
        val b = box(i.id)
        if (i.onPhone) { if (!path(i).exists()) return "The file is no longer on this phone."; saved.skip.remove(i.file.drop(2)) }
        else { val a = File(b, "audio"); if (!a.exists() || !a.renameTo(path(i))) return "That didn't work." }
        val w = File(b, "lyrics"); i.lyrics = w.exists() && w.renameTo(lyricsFile(i.id)); i.lyricsSent = false
        i.cover?.let { c -> for (l in listOf(true, false)) { val f = File(b, if (l) "cover" else "thumb"); if (f.exists() && !coverFile(c, l).exists()) f.renameTo(coverFile(c, l)) } }
        saved.items.add(i); saved.dirty.add(i.fp); burn(g); changed(); soon(); return "“${i.title}” is back"
    }
    fun burn(g: Gone) { g.item?.let { box(it.id).deleteRecursively() }; saved.trash = saved.trash.filter { it.id != g.id }; changed() }
    fun burnAll() { saved.trash.forEach { g -> g.item?.let { box(it.id).deleteRecursively() } }; saved.trash = emptyList(); changed() }
    private fun burnOld() { val old = saved.trash.filter { it.left <= 0 }; if (old.isNotEmpty()) old.forEach { burn(it) } }
    /** the account is closed: everything Brew copied goes. Songs that stay where they are on the phone aren't touched */
    fun removeAll() {
        for (i in saved.items) { if (!i.onPhone) path(i).delete(); lyricsFile(i.id).delete(); i.cover?.let { coverFile(it, true).delete(); coverFile(it, false).delete() } }
        saved.items.clear(); burnAll(); saved = Saved(); storeNow(); indexFile().delete(); File(indexFile().path + ".old").delete(); index()
    }

    // ---------------- adding
    val audioPermission get() = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO else Manifest.permission.READ_EXTERNAL_STORAGE
    fun mayRead() = ContextCompat.checkSelfPermission(app, audioPermission) == PackageManager.PERMISSION_GRANTED
    private suspend fun waitFree(): Boolean { var n = 0; while (working && n++ < 600) delay(100); return !working }
    private class Found(val path: String, val size: Long, val added: Double)
    /** every song in the phone's own music collection, without copying anything */
    suspend fun scanPhone(quiet: Boolean = false): Report? {
        val r = Report(); if (account < 0 || !mayRead() || !waitFree()) return null
        working = true; val mine = account
        try {
            val all = withContext(IO) {
                val out = ArrayList<Found>()
                val cols = arrayOf(MediaStore.Audio.Media.DATA, MediaStore.Audio.Media.SIZE, MediaStore.Audio.Media.DATE_ADDED, MediaStore.Audio.Media.DURATION)
                app.contentResolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, cols, "${MediaStore.Audio.Media.IS_MUSIC} != 0", null, null)?.use { c ->
                    while (c.moveToNext()) { val p = c.getString(0) ?: continue
                        if (c.getLong(3) in 1..25_000 || listOf("/Ringtones/", "/Notifications/", "/Alarms/", "/Recordings/", "/Voice Recorder/", "/WhatsApp", "/Android/", "/Call/").any { p.contains(it, true) }) continue
                        if (File(p).canRead()) out.add(Found(p, c.getLong(1), c.getLong(2) * 1000.0)) }
                }
                out
            }
            val here = all.map { it.path }.toSet()
            // a file that was deleted or moved on the phone leaves the library; a moved one is found again by its size and name
            val lost = saved.items.filter { it.onPhone && it.file.drop(2) !in here && !File(it.file.drop(2)).exists() }
            for (i in lost) { val twin = all.firstOrNull { it.size == i.bytes && File(it.path).name == i.origin }; if (twin != null) i.file = "m:" + twin.path }
            val dead = lost.filter { !File(it.file.drop(2)).exists() }
            if (dead.isNotEmpty() && all.isNotEmpty()) { saved.items.removeAll(dead.toSet()); dead.forEach { lyricsFile(it.id).delete() }; r.gone = dead.size }
            val known = saved.items.filter { it.onPhone }.map { it.file.drop(2) }.toHashSet()
            val fresh = all.filter { it.path !in known && it.path !in saved.skip }
            val copies = saved.items.filter { !it.onPhone }.associateBy { it.bytes }
            fresh.forEachIndexed { n, f ->
                if (account != mine) return r
                if (n % 5 == 0) importing = "Reading ${n + 1} of ${fresh.size}…"
                val twin = copies[f.size]
                if (twin != null && twin.origin == File(f.path).name) { r.same++; return@forEachIndexed }
                val item = withContext(IO) { make("m:" + f.path, File(f.path), File(f.path).name, f.added) }
                if (item == null) r.failed++ else { saved.items.add(item); saved.dirty.add(item.fp); r.added++ }
                if (n % 120 == 119) { index(); P.applyOwn() }
            }
        } finally { working = false; importing = ""; changed() }
        if (r.added > 0) { takeKnownLyrics(); soon() }
        return r
    }
    private fun make(ref: String, f: File, origin: String, added: Double, sha: String? = null): Item? {
        val t = readTags(f); if (!t.playable) return null
        val guess = BrewFiles.parseFileName(origin, t.artist ?: ""); val artist = t.artist ?: guess.second ?: "Unknown artist"; val title = t.title ?: guess.first ?: "Untitled"; val n = BrewFiles.leadingNumber(origin)
        return Item("f:" + java.util.UUID.randomUUID(), ref, origin, title, artist, t.album ?: "", t.duration, t.art?.let { keepCover(it) }, added, f.length(), fp = BrewFiles.fingerprint(title, artist), sha = sha,
            track = if (t.track > 0) t.track else n.first, disc = if (t.disc > 0) t.disc else n.second, genre = t.genre ?: "", year = t.year?.take(4) ?: "", albumArtist = t.albumArtist ?: "")
    }
    /** files and folders you picked, shared to Brew or sent from the computer: Brew keeps its own copy */
    suspend fun add(uris: List<Uri>): Report {
        val r = Report(); if (account < 0 || uris.isEmpty() || !waitFree()) return r
        working = true; val mine = account
        try {
            val audio = ArrayList<Pair<Uri, String>>(); val words = ArrayList<Pair<Uri, String>>()
            withContext(IO) {
                fun take(u: Uri, n: String) { val e = n.substringAfterLast('.', "").lowercase(); if (e in lyricTypes) words.add(u to n) else if (e in audioTypes || e.isEmpty() || app.contentResolver.getType(u)?.startsWith("audio/") == true) audio.add(u to n) }
                fun walk(d: DocumentFile, deep: Int) { if (deep > 8) return; for (c in d.listFiles()) if (c.isDirectory) walk(c, deep + 1) else take(c.uri, c.name ?: "") }
                for (u in uris) {
                    if (u.scheme == "file") { File(u.path!!).walkTopDown().filter { it.isFile }.forEach { take(Uri.fromFile(it), it.name) }; continue }
                    if (android.provider.DocumentsContract.isTreeUri(u)) DocumentFile.fromTreeUri(app, u)?.let { walk(it, 0) } else take(u, nameOf(u))
                }
            }
            audio.forEachIndexed { n, (u, name) -> if (account != mine) return r; importing = "Adding ${n + 1} of ${audio.size}…"
                when (addOne(u, name)) { 1 -> r.added++; 0 -> r.same++; else -> r.failed++ } }
            for ((u, name) in words.sortedBy { if (it.second.endsWith("json", true)) 1 else 0 }) { importing = "Adding lyrics…"; if (attach(u, name, null, audio.isEmpty())) r.lyrics++ }
        } finally { working = false; importing = ""; changed() }
        if (r.added > 0 || r.lyrics > 0) { takeKnownLyrics(); soon() }
        return r
    }
    fun nameOf(u: Uri): String = if (u.scheme == "file") File(u.path!!).name else runCatching { app.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } }.getOrNull() ?: u.lastPathSegment ?: ""
    private suspend fun addOne(u: Uri, name: String): Int {
        val got = withContext(IO) {
            val ext = name.substringAfterLast('.', "").lowercase().ifEmpty { "m4a" }; val f = File(folder, "files/" + java.util.UUID.randomUUID() + "." + ext); val md = MessageDigest.getInstance("SHA-256")
            runCatching {
                (if (u.scheme == "file") File(u.path!!).inputStream() else app.contentResolver.openInputStream(u)!!).use { i -> f.outputStream().use { o -> val b = ByteArray(1 shl 17); while (true) { val n = i.read(b); if (n < 0) break; md.update(b, 0, n); o.write(b, 0, n) } } }
                f to md.digest().joinToString("") { "%02x".format(it) }
            }.getOrElse { f.delete(); null }
        } ?: return -1
        val (f, sha) = got
        if (saved.items.any { it.sha == sha || (it.onPhone && it.bytes == f.length() && it.origin == name) }) { f.delete(); return 0 }
        val item = withContext(IO) { make(f.name, f, name, now(), sha) } ?: run { f.delete(); return -1 }
        saved.skip.remove(f.path); saved.items.add(item); saved.dirty.add(item.fp); byId[item.id] = item; byFp.getOrPut(item.fp) { ArrayList() }.add(item)
        return 1
    }
    fun readTags(f: File): Tags {
        val t = Tags(); val r = MediaMetadataRetriever()
        try {
            r.setDataSource(f.path)
            fun s(k: Int) = r.extractMetadata(k)?.trim()?.ifEmpty { null }
            t.playable = s(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"
            t.title = s(MediaMetadataRetriever.METADATA_KEY_TITLE); t.artist = s(MediaMetadataRetriever.METADATA_KEY_ARTIST); t.album = s(MediaMetadataRetriever.METADATA_KEY_ALBUM); t.albumArtist = s(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)
            t.genre = s(MediaMetadataRetriever.METADATA_KEY_GENRE); t.year = s(MediaMetadataRetriever.METADATA_KEY_YEAR) ?: s(MediaMetadataRetriever.METADATA_KEY_DATE)
            t.track = BrewFiles.firstNumber(s(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER)); t.disc = BrewFiles.firstNumber(s(MediaMetadataRetriever.METADATA_KEY_DISC_NUMBER))
            t.duration = (s(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0) / 1000.0; t.art = r.embeddedPicture
            if (t.art == null) f.parentFile?.let { d -> listOf("cover.jpg", "Cover.jpg", "folder.jpg", "Folder.jpg", "cover.png", "AlbumArt.jpg").map { File(d, it) }.firstOrNull { it.canRead() && it.length() in 1..12_000_000 } }?.let { t.art = runCatching { it.readBytes() }.getOrNull() }
        } catch (_: Throwable) { } finally { runCatching { r.release() } }
        return t
    }
    fun keepCover(b: ByteArray, key: String = "l_" + MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }.take(32)): String? {
        if (coverFile(key, true).exists() && coverFile(key, false).exists()) return key
        return runCatching {
            val big = Pics.decode(b, 900) ?: return null
            Pics.write(big, coverFile(key, true), 86); Pics.write(Pics.fit(big, 240), coverFile(key, false), 82); key
        }.getOrNull()
    }

    // ---------------- editing a song
    /** songs with the same picture share one: copy → the cover to use instead */
    fun useCovers(m: Map<String, String>) { for (i in saved.items) m[i.cover]?.let { i.cover = it }; dropCovers(m.keys); changed() }
    suspend fun edit(id: String, title: String, artist: String, album: String, picture: ByteArray?) {
        waitFree(); val fresh = picture?.let { withContext(IO) { keepCover(it) } }; val i = byId[id] ?: return; val old = i.fp; val was = i.cover
        title.trim().take(300).ifEmpty { null }?.let { i.title = it }; artist.trim().take(300).ifEmpty { null }?.let { i.artist = it }; i.album = album.trim().take(300)
        if (fresh != null) { i.cover = fresh; if (was != null && was != fresh) dropCovers(listOf(was)) }
        val new = BrewFiles.fingerprint(i.title, i.artist); i.fp = new
        if (new != old) {
            val still = saved.items.any { it.fp == old }
            saved.marks[old]?.let { m -> val n = saved.marks[new] ?: Mark(); saved.marks[new] = Mark(n.lk || m.lk, maxOf(n.la, m.la), maxOf(n.pc, m.pc), maxOf(n.lp, m.lp)); if (!still) saved.marks.remove(old) }
            if (!still) saved.lists.forEachIndexed { k, l -> if (old in l.fps) { saved.lists[k] = l.copy(fps = l.fps.map { if (it == old) new else it }.distinct(), at = now()); saved.dirty.add("pl:" + l.id) } }
            i.lyricsSent = false
            saved.lyrAt[old]?.let { a -> if ((saved.lyrAt[new] ?: 0.0) < a) saved.lyrAt[new] = a }
            saved.artOut.remove(old)?.let { saved.artOut[new] = it }
        }
        if (fresh != null) saved.artOut[new] = fresh
        saved.dirty.add(new); changed(); soon()
    }

    // ---------------- lyrics
    var lyricsRev by mutableIntStateOf(0); private set
    private fun remoteObj(f: String) = saved.remote[f]?.parseObj() ?: JsonObject(emptyMap())
    private fun remoteNum(f: String, k: String) = saved.remote[f]?.takeIf { it.contains("\"$k\"") }?.let { remoteObj(f)[k].num } ?: 0.0
    private fun stamp(f: String) { saved.lyrAt[f] = maxOf(now(), (saved.lyrAt[f] ?: 0.0) + 1, remoteNum(f, "lt") + 1) }
    private suspend fun refuse(f: String, old: String?) { val s = old?.let { LyricFix.sig(it) } ?: return; saved.lyrNo[f] = ((saved.lyrNo[f] ?: emptyList()).filter { it != s } + s).takeLast(8) }
    private suspend fun write(f: File, t: String) = withContext(IO) { runCatching { val n = File(f.path + ".new"); n.writeText(t); n.renameTo(f) }.getOrDefault(false) }
    private fun match(name: String): String? {
        val stem = name.substringBeforeLast('.', name); val clean = stem.replace(Regex("(?i)(?:[-_. (]+(?:lyrics?|synced|sync|karaoke|lrc|words?|timed|aligned|word-timing)[ )]*)+$"), "")
        val names = listOf(stem, clean, if (clean.substringAfterLast('.', "").lowercase() in audioTypes) clean.substringBeforeLast('.') else clean)
        for (n in names) {
            val b = BrewFiles.nrm(n); if (b.isEmpty()) continue
            val exact = saved.items.filter { BrewFiles.nrm(it.origin.substringBeforeLast('.', it.origin)) == b }
            val c = exact.ifEmpty { saved.items.filter { BrewFiles.nrm(it.title) == b || BrewFiles.nrm(it.artist + it.title) == b || BrewFiles.nrm(it.title + it.artist) == b } }
            if (c.size > 1) return null
            c.firstOrNull()?.let { return it.id }
        }
        return null
    }
    suspend fun attach(u: Uri, name: String, target: String?, byHand: Boolean = false): Boolean {
        val id = target ?: match(name) ?: return false
        val bytes = withContext(IO) { runCatching { (if (u.scheme == "file") File(u.path!!).inputStream() else app.contentResolver.openInputStream(u)!!).use { it.readBytes() } }.getOrNull() } ?: return false
        val text = LyricFix.read(bytes) ?: return false; val i = byId[id] ?: return false
        if (target == null && !name.endsWith("json", true) && Lyrics.of(lyrics(id))?.wordly == true) return false
        if (target != null || byHand) { stamp(i.fp); saved.lyrNo.remove(i.fp) } else if (saved.lyrNo[i.fp]?.contains(LyricFix.sig(text)) == true) return false
        saved.lyrGone.remove(i.fp); if (!write(lyricsFile(id), text)) return false
        i.lyrics = true; i.lyricsSent = false; saved.dirty.add(i.fp); lyricsRev++; changed(); if (target != null) soon(); return true
    }
    /** .lrc files lying next to songs on the phone */
    private suspend fun takeKnownLyrics() { val todo = saved.items.filter { it.onPhone && !it.lyrics }; if (todo.isEmpty()) return
        val hits = withContext(IO) { todo.mapNotNull { i -> val p = i.file.drop(2).substringBeforeLast('.'); listOf("$p.lrc", "$p.json").map { File(it) }.firstOrNull { it.canRead() }?.let { i to it } } }
        for ((i, f) in hits) attach(Uri.fromFile(f), f.name, null)
        for ((i, f) in hits) if (!i.lyrics) { val t = LyricFix.read(withContext(IO) { f.readBytes() }) ?: continue; if (saved.lyrNo[i.fp]?.contains(LyricFix.sig(t)) == true) continue; if (write(lyricsFile(i.id), t)) { i.lyrics = true; i.lyricsSent = false; saved.dirty.add(i.fp) } }
        if (hits.isNotEmpty()) { lyricsRev++; changed() }
    }
    suspend fun twins(id: String): List<String> {
        val me = byId[id] ?: return listOf(id); val same = LyricFix.model(lyrics(id)) ?: return listOf(id)
        fun key(i: Item) = Song.key(Song.baseTitle(i.title)) + "|" + Song.key(i.artist)
        val k = key(me)
        return listOf(id) + saved.items.filter { it.id != id && it.lyrics && key(it) == k && LyricFix.model(lyrics(it.id))?.let { m -> LyricFix.alike(m, same) } == true }.map { it.id }
    }
    /** null = remove. The file you once added stays where it is */
    suspend fun setLyrics(ids: List<String>, data: String?, undo: Boolean = false) {
        for (id in ids) {
            val i = byId[id] ?: continue; val f = i.fp; val old = lyrics(id)
            if (data != null) { if (!write(lyricsFile(id), data)) continue
                if (undo) LyricFix.sig(data)?.let { s -> saved.lyrNo[f] = (saved.lyrNo[f] ?: emptyList()).filter { it != s } }
                i.lyrics = true; i.lyricsSent = false; saved.lyrGone.remove(f); if (!undo && old != null && LyricFix.sig(old) != LyricFix.sig(data)) refuse(f, old)
            } else { refuse(f, old); lyricsFile(id).delete(); i.lyrics = false; i.lyricsSent = false; if (saved.items.none { it.fp == f && it.lyrics }) saved.lyrGone.add(f) }
            stamp(f); saved.lyrWant.remove(f); saved.dirty.add(f)
        }
        lyricsRev++; changed(); soon()
    }
    suspend fun setCloudLyrics(id: String, data: String?) {
        val f = BrewFiles.cloudFp(id) ?: return; val mine = account; val d = remoteObj(f).toMutableMap()
        saved.cloud.firstOrNull { it.fp == f }?.let { c -> d["ti"] = j(c.title); d["ar"] = j(c.artist); d["al"] = j(c.album); if (d["du"] == null) d["du"] = j(c.duration) }
        val at = maxOf(now(), d["lt"].num + 1); d["lt"] = j(at)
        API.call("/api/local", jo("items" to listOf(jo("fp" to f, "data" to JsonObject(d), "lyrics" to (data?.parseObj() ?: JsonNull)))))
        if (mine != account) return
        saved.lyrAt[f] = at; saved.remote[f] = JsonObject(d).toString(); if (data == null) saved.lyr.remove(f) else saved.lyr.add(f); lyricsRev++; changed()
    }
    /** looks for synced lyrics of one song online and keeps them */
    suspend fun fetchLyrics(id: String): Boolean {
        val i = byId[id] ?: return false; if (i.lyrics) return false; val mine = account
        val o = runCatching { API.obj("/api/lookup-lyrics?title=${API.enc(i.title)}&artist=${API.enc(i.artist)}&hint=1") }.getOrNull() ?: return false
        val m = o["lrc"].strOrNull?.let { BrewFiles.lyricModel(it) } ?: return false
        if (!m["model"].obj["synced"].yes || mine != account || i.lyrics || !write(lyricsFile(id), m.toString())) return false
        i.lyrics = true; i.lyricsSent = false; stamp(i.fp); saved.lyrGone.remove(i.fp); saved.dirty.add(i.fp); lyricsRev++; changed(); soon(); return true
    }
    fun coverHidden(id: String) = fp(id)?.let { remoteNum(it, "nc") > 0 } ?: false
    fun hideCover(id: String, on: Boolean) { val f = fp(id) ?: return; saved.remote[f] = JsonObject(remoteObj(f) + ("nc" to j(if (on) 1 else 0))).toString(); saved.dirty.add(f); store(); soon() }

    // ---------------- sync (text only)
    fun soon() { serial++; soonJob?.cancel(); soonJob = main.launch { delay(600); while (working) delay(150); if (sync()) P.applyOwn() } }
    suspend fun sync(force: Boolean = false): Boolean {
        if (account < 0 || working) return false
        if (!force && saved.dirty.isEmpty() && now() - lastPull < 110_000) return false
        working = true; val mine = account
        try {
            var c = pull(); if (mine != account) return false
            if (pullCloud(force)) c = true; if (mine != account) return false
            sendCovers(); if (mine != account) return false
            push(); if (mine != account) return false
            lastPull = now(); syncedAt = now(); problem = null; return c
        } catch (e: CancellationException) { throw e } catch (e: Throwable) { if (mine == account) { if (e is BrewError && e.code == 401) P.lostLogin() else problem = e.said() }; return false }
        finally { working = false; if (mine == account) changed() }
    }
    private suspend fun pull(): Boolean {
        val mine = account; var c = false; val art = HashMap<String, String>()
        for (n in 0 until 40) {
            val page = API.obj("/api/local?since=${saved.since.toLong()}&after=${API.enc(saved.after)}"); if (mine != account) return false
            for (r in page["items"].list) {
                val row = r.obj; val f = row["fp"].strOrNull ?: continue; val d = row["data"].obj; val up = row["updated"].num
                saved.remote[f] = d.toString(); saved.since = up; saved.after = f
                if (f.startsWith("st:")) { if (f == "st:look") Look.take(d); continue }
                if (f.startsWith("pl:")) { if (takeList(f.drop(3), d)) c = true }
                else if (f.startsWith("t:")) {
                    if (takeMark(f, d)) c = true
                    if (takeOrder(f, d)) c = true
                    d["cv"].strOrNull?.takeIf { it.length == 64 && it.all { x -> x.isLetterOrDigit() } }?.let { art[f] = it }
                }
                val has = row["lyr"].yes; if (has) saved.lyr.add(f) else saved.lyr.remove(f)
                if (f.startsWith("t:") && takeLyrics(f, d["lt"].num, has)) c = true
            }
            if (!page["more"].yes) break
        }
        var pics = 0
        for ((f, cv) in art) { if (saved.art[f] == cv || f !in byFp) continue; if (pics++ >= 40) break
            val raw = runCatching { API.call("/api/art/$cv") }.getOrNull() ?: continue; if (mine != account) return false
            val key = withContext(IO) { keepCover(raw, "l_" + cv.take(32)) } ?: continue
            val old = byFp[f].orEmpty().mapNotNull { it.cover }.filter { it != key }; if (saved.artOut[f] == null) byFp[f].orEmpty().forEach { it.cover = key }; dropCovers(old); saved.art[f] = cv; c = true }
        for (f in saved.items.filter { it.lyrics }.map { it.fp }.toSet()) { val lt = remoteNum(f, "lt"); if (lt > (saved.lyrAt[f] ?: 0.0) && takeLyrics(f, lt, f in saved.lyr)) c = true }
        var got = 0
        for (f in saved.items.filter { (!it.lyrics && it.fp in saved.lyr && it.fp !in saved.lyrGone) || it.fp in saved.lyrWant }.map { it.fp }.toSet()) {
            if (got++ >= 80) break
            val t = runCatching { API.call("/api/local/lyrics/" + API.enc(f)).decodeToString() }.getOrNull() ?: continue
            if (t.parseObj()?.get("model") == null) continue; if (mine != account) return false
            val lt = remoteNum(f, "lt"); val newer = lt > (saved.lyrAt[f] ?: 0.0)
            for (i in byFp[f].orEmpty()) if (newer || !i.lyrics) { if (write(lyricsFile(i.id), t)) { i.lyrics = true; i.lyricsSent = true; lyricsRev++ } }
            if (newer) saved.lyrAt[f] = lt; saved.lyrWant.remove(f); c = true
        }
        return c
    }
    private suspend fun takeLyrics(f: String, lt: Double, has: Boolean): Boolean {
        if (lt <= (saved.lyrAt[f] ?: 0.0) || f !in byFp) return false
        if (has) { saved.lyrWant.add(f); return false }
        saved.lyrAt[f] = lt; saved.lyrWant.remove(f); var c = false
        for (i in byFp[f].orEmpty()) if (i.lyrics) { refuse(f, lyrics(i.id)); lyricsFile(i.id).delete(); i.lyrics = false; i.lyricsSent = false; c = true; lyricsRev++ }
        return c
    }
    private fun takeMark(f: String, d: JsonObject): Boolean {
        val b = saved.marks[f] ?: Mark(); var m = b; val la = d["la"].num
        if (la > m.la) m = m.copy(lk = d["lk"].yes, la = la)
        val pc = d["pc"].int; val lp = d["lp"].num; if (m.pc > pc || m.lp > lp) saved.dirty.add(f)
        m = m.copy(pc = maxOf(m.pc, pc), lp = maxOf(m.lp, lp)); saved.marks[f] = m; return m != b && (f in byFp || saved.cloud.any { it.fp == f })
    }
    private fun takeOrder(f: String, d: JsonObject): Boolean { val at = d["ta"].num; val tn = d["tn"].int; if (at <= 0 || tn <= 0) return false; var c = false
        for (i in byFp[f].orEmpty()) if (i.orderAt < at) { i.track = tn; i.disc = maxOf(0, d["dn"].int); i.orderAt = at; c = true }; return c }
    private fun takeList(id: String, d: JsonObject): Boolean {
        val at = d["at"].num
        if ("pl:$id" in saved.dirty) { val mine = saved.lists.firstOrNull { it.id == id }?.at ?: saved.gone[id] ?: 0.0; if (mine >= at) return false; saved.dirty.remove("pl:$id") }
        if (d["del"].yes) return saved.lists.removeAll { it.id == id }
        val l = ListEntry(id, d["name"].strOrNull ?: "Playlist", d["fps"].list.map { it.str }, at, d["made"].num); val i = saved.lists.indexOfFirst { it.id == id }
        if (i >= 0) saved.lists[i] = l else saved.lists.add(l); return true
    }
    private suspend fun pullCloud(force: Boolean): Boolean {
        if (!cloudOn && saved.cloud.isEmpty()) return false
        if (!force && now() - lastCloud < 110_000) return false
        val mine = account; val page = runCatching { API.obj("/api/cloud") }.getOrNull() ?: return false; if (mine != account || page["files"] !is JsonArray) return false
        lastCloud = now()
        val l = page["files"].list.mapNotNull { r -> val o = r.obj; val f = o["fp"].strOrNull ?: return@mapNotNull null; if (BrewFiles.cloudId(f) == null) return@mapNotNull null; val m = o["meta"].obj; fun t(k: String) = m[k].str.trim()
            CloudSong(f, t("title").ifEmpty { o["name"].strOrNull ?: "Untitled" }, t("artist").ifEmpty { "Unknown artist" }, t("album"), t("albumArtist"), t("genre"), t("year"), (m["trackNo"] ?: m["no"]).int, (m["discNo"] ?: m["disc"]).int, m["duration"].num, o["cover"].yes, o["size"].num.toLong(), o["at"].num) }
        val room = CloudRoom(page["used"].num.toLong(), page["limit"].num.toLong(), page["plus"].yes, page["ending"].yes, page["until"].num)
        if (l == saved.cloud && room == saved.room) return false
        val kept = l.map { it.fp }.toSet(); Downloads.remove(saved.cloud.filter { it.fp !in kept }.mapNotNull { BrewFiles.cloudId(it.fp) }); saved.cloud = l; saved.room = room; return true
    }
    private suspend fun sendCovers() {
        val mine = account
        for ((f, key) in saved.artOut.toMap()) {
            val i = byFp[f]?.firstOrNull(); val file = coverFile(key, true); if (i == null || i.cover != key || !file.exists()) { saved.artOut.remove(f); continue }
            val small = withContext(IO) { Pics.decode(file.readBytes(), 600)?.let { Pics.jpeg(it, 200_000) } } ?: run { saved.artOut.remove(f); null } ?: continue
            val a = try { API.upload("/api/art", small, "image/jpeg") } catch (e: BrewError) { if (e.code in listOf(400, 403, 413, 415)) { saved.artOut.remove(f); continue }; return } catch (e: java.io.IOException) { return }
            if (mine != account) return
            saved.artOut.remove(f); val sha = a.decodeToString().parseObj()?.get("sha").str; if (sha.length != 64) continue
            val d = remoteObj(f).toMutableMap(); d["cv"] = j(sha); if (d["nc"] == null) d["nc"] = j(0); saved.remote[f] = JsonObject(d).toString(); saved.art[f] = sha; saved.dirty.add(f)
        }
    }
    private suspend fun push() {
        Look.toSync()?.let { l -> API.call("/api/local", jo("items" to listOf(jo("fp" to "st:look", "data" to l)))); S.lookSent = l["at"].num }
        val gen = serial; val mine = account; val parcel = ArrayList<JsonObject>(); val sent = ArrayList<String>(); var bytes = 0; val words = HashSet<String>(); val out = HashSet<String>()
        suspend fun flush(): Boolean {
            if (parcel.isEmpty()) return true
            API.call("/api/local", jo("items" to parcel)); if (gen != serial || mine != account) return false
            for (f in sent) { saved.dirty.remove(f); byFp[f].orEmpty().filter { it.id in words }.forEach { it.lyricsSent = true; saved.lyr.add(f) }; if (f in out) { saved.lyrGone.remove(f); saved.lyr.remove(f) } }
            for (e in parcel) saved.remote[e["fp"].str] = e["data"].toString()
            parcel.clear(); sent.clear(); bytes = 0; return true
        }
        for (f in saved.dirty.toList()) {
            val e = LinkedHashMap<String, JsonElement>(); e["fp"] = j(f)
            if (f.startsWith("pl:")) { val id = f.drop(3); val l = saved.lists.firstOrNull { it.id == id }
                e["data"] = if (l != null) jo("name" to l.name, "fps" to l.fps, "at" to l.at, "made" to l.made) else jo("del" to 1, "at" to (saved.gone[id] ?: now()))
            } else {
                val i = byFp[f]?.firstOrNull(); val c = if (i == null) saved.cloud.firstOrNull { it.fp == f } else null; if (i == null && c == null) { saved.dirty.remove(f); continue }
                val d = remoteObj(f).toMutableMap(); val m = saved.marks[f] ?: Mark()
                d["ti"] = j(i?.title ?: c!!.title); d["ar"] = j(i?.artist ?: c!!.artist); d["al"] = j(i?.album ?: c!!.album); d["du"] = j(Math.round((i?.duration ?: c!!.duration) * 10) / 10.0)
                d["lk"] = j(if (m.lk) 1 else 0); d["la"] = j(m.la); d["pc"] = j(m.pc); d["lp"] = j(m.lp)
                if (i != null && i.orderAt > 0 && i.track > 0 && i.orderAt >= d["ta"].num) { d["tn"] = j(i.track); d["dn"] = j(i.disc); d["ta"] = j(i.orderAt) }
                val there = d["lt"].num; val here = saved.lyrAt[f] ?: 0.0; if (here > there) d["lt"] = j(here)
                e["data"] = JsonObject(d)
                if (f in saved.lyrGone) { if (here >= there) e["lyrics"] = JsonNull; out.add(f) }
                else if (here >= there) byFp[f]?.firstOrNull { it.lyrics && !it.lyricsSent }?.let { x -> lyrics(x.id)?.takeIf { it.length < 6_500_000 }?.let { t -> t.parseObj()?.let { o -> words.add(x.id); e["lyrics"] = o; bytes += t.length } } }
            }
            parcel.add(JsonObject(e)); sent.add(f)
            if (parcel.size >= 200 || bytes > 1_800_000) if (!flush()) return
        }
        if (flush()) saved.gone.keys.retainAll { "pl:$it" in saved.dirty }
    }
}

object Pics {
    fun decode(b: ByteArray, edge: Int): Bitmap? {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }; BitmapFactory.decodeByteArray(b, 0, b.size, o); if (o.outWidth <= 0) return null
        var s = 1; while (minOf(o.outWidth, o.outHeight) / (s * 2) >= edge) s *= 2
        val raw = BitmapFactory.decodeByteArray(b, 0, b.size, BitmapFactory.Options().apply { inSampleSize = s }) ?: return null
        val turn = runCatching { when (android.media.ExifInterface(b.inputStream()).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) { 3 -> 180f; 6 -> 90f; 8 -> 270f; else -> 0f } }.getOrDefault(0f)
        val up = if (turn == 0f) raw else Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, android.graphics.Matrix().apply { postRotate(turn) }, true)
        return fit(up, edge)
    }
    fun fit(b: Bitmap, edge: Int): Bitmap { val k = edge.toFloat() / maxOf(b.width, b.height); return if (k >= 1) b else Bitmap.createScaledBitmap(b, maxOf(1, (b.width * k).toInt()), maxOf(1, (b.height * k).toInt()), true) }
    fun fill(b: Bitmap, w: Int, h: Int): Bitmap { val k = maxOf(w / b.width.toFloat(), h / b.height.toFloat()); val s = Bitmap.createScaledBitmap(b, maxOf(w, (b.width * k).toInt()), maxOf(h, (b.height * k).toInt()), true); return Bitmap.createBitmap(s, (s.width - w) / 2, (s.height - h) / 2, w, h) }
    fun write(b: Bitmap, f: File, q: Int) { val n = File(f.path + "." + Thread.currentThread().id); n.outputStream().use { b.compress(Bitmap.CompressFormat.JPEG, q, it) }; n.renameTo(f) }
    fun jpeg(b: Bitmap, most: Int): ByteArray? { for (q in listOf(86, 74, 60, 45, 30)) { val o = java.io.ByteArrayOutputStream(); b.compress(Bitmap.CompressFormat.JPEG, q, o); if (o.size() <= most) return o.toByteArray() }; return null }
}
