package com.cukees.brew

import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File

/** Songs of your cloud (or cookie's library) kept on the phone. Android's own downloader brings them, also when Brew is closed. */
object Downloads {
    @Serializable data class Entry(val file: String, val bytes: Long)
    @Serializable data class JobInfo(val id: String, val akey: String, val lyrics: Boolean, val cover: String?, val ref: Long = -1)
    val entries = mutableStateMapOf<String, Entry>()
    val waiting = mutableStateMapOf<String, JobInfo>()
    private var extras = ArrayList<JobInfo>()
    var offline by mutableStateOf(false)
    private var tidying = false
    val folder: File by lazy { File(app.getExternalFilesDir(null) ?: app.filesDir, "songs").also { it.mkdirs() } }
    private val side: File by lazy { File(app.filesDir, "Brew Downloads").also { File(it, "covers").mkdirs() } }
    val libraryFile get() = File(side, "library.json")
    private val dm get() = app.getSystemService(DownloadManager::class.java)
    fun start() {
        runCatching { Json.decodeFromString<Map<String, Entry>>(Prefs.str("brewDownloads", "{}")).filter { File(folder, it.value.file).exists() }.let { entries.putAll(it) } }
        runCatching { waiting.putAll(Json.decodeFromString<Map<String, JobInfo>>(Prefs.str("brewDownloadWaiting", "{}"))) }
        runCatching { extras.addAll(Json.decodeFromString<List<JobInfo>>(Prefs.str("brewDownloadExtras", "[]"))) }
        check()
    }
    private fun save() { Prefs.put("brewDownloads", Json.encodeToString(entries.toMap())); Prefs.put("brewDownloadWaiting", Json.encodeToString(waiting.toMap())); Prefs.put("brewDownloadExtras", Json.encodeToString(extras.toList())) }
    fun has(id: String) = entries.containsKey(id)
    fun busy(id: String) = waiting.containsKey(id)
    fun file(id: String): File? = entries[id]?.let { File(folder, it.file) }?.takeIf { it.exists() }
    val active get() = waiting.isNotEmpty()
    val bytes get() = entries.values.sumOf { it.bytes }
    fun lyrics(id: String): String? = File(side, BrewFiles.safe(id) + ".lyrics.json").takeIf { it.exists() }?.readText()
    fun bass(id: String): String? = File(side, BrewFiles.safe(id) + ".bass.json").takeIf { it.exists() }?.readText()
    fun cover(key: String, large: Boolean): File? {
        TempSongs.art[key]?.let { return it }
        if (key.startsWith("pic_")) return Pictures.file(key)
        if (key.startsWith("l_")) return MyMusic.coverFile(key, large).takeIf { it.exists() } ?: MyMusic.coverFile(key, !large).takeIf { it.exists() }
        return File(side, "covers/" + BrewFiles.safe(key) + if (large) ".jpg" else ".t.jpg").takeIf { it.exists() }
    }
    fun download(l: List<Song>) {
        val fresh = l.filter { !has(it.id) && !busy(it.id) && !BrewFiles.isLocal(it.id) && !it.shared && !it.host && it.akey.isNotEmpty() }; if (fresh.isEmpty()) return
        for (s in fresh) {
            val name = BrewFiles.safe(s.id) + ".audio"; File(folder, name).delete()
            val r = DownloadManager.Request(Uri.parse(API.root + "/m/" + s.akey)).setTitle(s.title).setDescription(s.artist).addRequestHeader("Cookie", API.Jar.header()).setDestinationInExternalFilesDir(app, null, "songs/$name")
                .setAllowedOverMetered(!S.wifiOnly).setAllowedOverRoaming(false).setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            val ref = runCatching { dm.enqueue(r) }.getOrElse { P.say("Downloads are switched off in your phone's settings."); return }
            waiting[s.id] = JobInfo(s.id, s.akey, s.hasLyrics, s.cover, ref)
        }
        save(); Haptics.tap()
    }
    /** looks at what Android has finished */
    fun check() {
        if (waiting.isEmpty()) { go { more() }; return }
        val refs = waiting.values.associateBy { it.ref }; val seen = HashSet<Long>(); var any = false; var bad = 0
        runCatching { dm.query(DownloadManager.Query().setFilterById(*refs.keys.toLongArray())) }.getOrNull()?.use { c ->
            val id = c.getColumnIndexOrThrow(DownloadManager.COLUMN_ID); val st = c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS); val ty = c.getColumnIndexOrThrow(DownloadManager.COLUMN_MEDIA_TYPE)
            while (c.moveToNext()) { val ref = c.getLong(id); seen.add(ref); val w = refs[ref] ?: continue
                when (c.getInt(st)) {
                    DownloadManager.STATUS_SUCCESSFUL -> { val f = File(folder, BrewFiles.safe(w.id) + ".audio"); any = true; waiting.remove(w.id)
                        if (f.length() > 2000 && c.getString(ty)?.startsWith("text/") != true) { entries[w.id] = Entry(f.name, f.length()); extras.add(w) } else { f.delete(); bad++ } }
                    DownloadManager.STATUS_FAILED -> { any = true; waiting.remove(w.id); bad++; dm.remove(ref) }
                }
            }
        }
        refs.values.filter { it.ref !in seen }.forEach { waiting.remove(it.id); any = true }
        if (any) { save(); if (bad > 0) P.say(count(bad, "song") + " didn't download. Try again later.") else if (waiting.isEmpty()) P.say("Downloads are done") }
        go { more() }
    }
    private suspend fun more() {
        if (tidying) return; tidying = true
        try { var miss = 0
            while (extras.isNotEmpty() && miss < 3) { val w = extras.first(); if (!has(w.id) || extra(w)) { extras.remove(w); save() } else { miss++; extras.remove(w); extras.add(w) } }
        } finally { tidying = false }
    }
    private suspend fun extra(w: JobInfo): Boolean = withContext(IO) {
        var ok = true
        suspend fun get(path: String, f: File) { if (f.exists()) return; try { f.writeBytes(API.call(path)) } catch (e: BrewError) { } catch (e: java.io.IOException) { ok = false } }
        if (w.lyrics) get(API.lyricsPath(w.id), File(side, BrewFiles.safe(w.id) + ".lyrics.json"))
        if (!BrewFiles.isCloud(w.id)) get("/api/bass/" + w.id, File(side, BrewFiles.safe(w.id) + ".bass.json"))
        w.cover?.let { k -> if (!k.startsWith("l_")) { get("/m/c/$k", File(side, "covers/" + BrewFiles.safe(k) + ".jpg")); get("/m/c/$k.t", File(side, "covers/" + BrewFiles.safe(k) + ".t.jpg")) } }
        ok
    }
    fun remove(ids: Collection<String>) {
        for (id in ids) {
            waiting.remove(id)?.let { dm.remove(it.ref) }
            entries.remove(id)?.let { File(folder, it.file).delete() }
            listOf(".lyrics.json", ".bass.json").forEach { File(side, BrewFiles.safe(id) + it).delete() }
            if (BrewFiles.isCloud(id)) listOf(".jpg", ".t.jpg").forEach { File(side, "covers/p-" + id.drop(1) + it).delete() }
        }
        if (ids.isNotEmpty()) save()
    }
    fun cancel() { waiting.values.forEach { dm.remove(it.ref) }; waiting.clear(); save() }
    fun removeCloud() = remove((entries.keys + waiting.keys).filter { BrewFiles.isCloud(it) })
    fun removeAll() { cancel(); remove(entries.keys.toList()) }
}
class DownloadDone : BroadcastReceiver() { override fun onReceive(c: Context, i: Intent) { if (i.action == DownloadManager.ACTION_DOWNLOAD_COMPLETE) Downloads.check() } }

/** pictures you picked for a playlist, album or artist on this phone */
object Pictures {
    private val folder: File by lazy { File(app.filesDir, "Brew pictures").also { it.mkdirs() } }
    private val map = mutableStateMapOf<String, String>()
    fun start() { Prefs.obj("brewPhonePictures").forEach { (k, v) -> map[k] = v.str } }
    fun key(card: String): String? = map[card]
    fun file(key: String): File? = File(folder, BrewFiles.safe(key) + ".jpg").takeIf { it.exists() }
    private fun save() = Prefs.put("brewPhonePictures", j(map.toMap()).toString())
    suspend fun set(card: String, u: Uri) {
        val k = "pic_" + java.util.UUID.randomUUID().toString().replace("-", "")
        val ok = withContext(IO) { runCatching { val b = app.contentResolver.openInputStream(u)!!.use { it.readBytes() }; Pics.decode(b, 900)?.let { Pics.write(it, File(folder, "$k.jpg"), 86); true } ?: false }.getOrDefault(false) }
        if (!ok) { P.say("This picture can't be read."); return }
        remove(card); map[card] = k; save(); P.rebuild(); share(card, k)
    }
    /** playlists, and the owner's artists: the picture goes to cukees.com too, so the computer and the website show it */
    private suspend fun share(card: String, k: String) {
        if (P.own || P.guest || P.sample || P.visitor) return; val mix = card.startsWith("mix:"); if (!mix && !(card.startsWith("artist:") && P.owner)) return; val cid = k.drop(4).take(20); val id = card.substringAfter(':')
        runCatching { val (full, small) = withContext(IO) { val b = Pics.decode(file(k)!!.readBytes(), 900)!!; fun jpg(n: Int) = java.io.ByteArrayOutputStream().also { Pics.fill(b, n, n).compress(android.graphics.Bitmap.CompressFormat.JPEG, 86, it) }.toByteArray()
                jpg(minOf(900, b.width, b.height).coerceAtLeast(160)) to jpg(160) }
            API.upload("/api/up/c/$cid", full, "image/jpeg", method = "PUT"); API.upload("/api/up/c/$cid.t", small, "image/jpeg", method = "PUT")
            if (mix) { API.call("/api/playlists/$id", jo("cover" to cid), "PUT"); P.pictured(id, cid) } else API.call("/api/artists/" + Uri.encode(id), jo("merge" to true, "data" to jo("id" to id, "name" to (P.catalog.artists.firstOrNull { it.id == card }?.name ?: id), "avatarId" to cid)), "PUT")
        }.onFailure { e -> if (e is CancellationException) throw e; P.say("The picture is on this phone. It couldn't reach cukees.com.") }
    }
    fun remove(card: String) { map.remove(card)?.let { file(it)?.delete(); save(); P.rebuild() } }
}
