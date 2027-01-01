package com.cukees.brew

import kotlinx.serialization.json.*
import java.io.File
import java.text.Collator
import java.text.Normalizer
import java.util.Locale

val collator: Collator by lazy { Collator.getInstance().apply { strength = Collator.PRIMARY } }

data class Meta(val title: String? = null, val artist: String? = null, val album: String? = null, val lyricsOffset: Double? = null, val albumArtist: String? = null,
    val genre: String? = null, val disc: Int? = null, val track: Int? = null, val videoOffset: Double? = null, val duration: Double? = null, val year: String? = null) {
    companion object {
        private fun place(e: JsonElement?): Int? = e.str.trim().takeWhile { it.isDigit() }.toIntOrNull()?.takeIf { it > 0 }
        fun of(o: JsonObject) = Meta(o["title"].strOrNull, o["artist"].strOrNull, o["album"].strOrNull, o["lyricsOffset"].numOrNull, o["albumArtist"].strOrNull, o["genre"].strOrNull,
            place(o["discNo"]), place(o["trackNo"]) ?: place(o["track"]), o["videoOffset"].numOrNull, o["duration"].numOrNull?.takeIf { it.isFinite() }, o["year"].strOrNull)
    }
}
data class Song(val id: String, val akey: String = "", val cover: String? = null, val m: Meta = Meta(), val addedAt: Double? = null, val updated: Double? = null,
    val video: String? = null, val hasLyrics: Boolean = false, val shared: Boolean = false) {
    val title get() = m.title ?: "Untitled"
    val artist get() = m.artist ?: "Unknown artist"
    val leadArtist: String by lazy { val t = m.albumArtist?.trim().orEmpty(); all(t.ifEmpty { artist }).firstOrNull() ?: artist }
    val mainArtist: String by lazy { all(artist).firstOrNull() ?: artist }
    val versionLabel: String get() = Regex("[\\(\\[][^\\)\\]]*[\\)\\]]").findAll(title).joinToString(" ") { it.value }.ifEmpty { "Original" }
    val versionKey: String by lazy { key(baseTitle(title)) + "|" + key(leadArtist) }
    val host get() = id.startsWith("tog:")
    fun pictured(c: String) = copy(cover = c)
    companion object {
        fun of(o: JsonObject): Song? {
            val id = o["id"].strOrNull ?: return null
            return Song(id, o["akey"].str, o["cover"].strOrNull, Meta.of(o["m"].obj), o["addedAt"].numOrNull, o["updated"].numOrNull, o["video"].strOrNull, o["hasLyrics"].yes, o["shared"].yes)
        }
        // Names with "&" or "," that are one artist stay together, like on the web and the iPhone.
        private val one = listOf("Them & I", "Tyler, The Creator", "Earth, Wind & Fire", "Simon & Garfunkel", "Florence + The Machine", "Florence & The Machine", "Mumford & Sons", "Hall & Oates", "Daryl Hall & John Oates", "Kool & The Gang", "Nick Cave & The Bad Seeds", "Bob Marley & The Wailers", "Crosby, Stills, Nash & Young", "Crosby, Stills & Nash", "Emerson, Lake & Palmer", "Blood, Sweat & Tears", "Peter, Paul & Mary", "Peter, Paul and Mary", "Captain & Tennille", "Ike & Tina Turner", "Sam & Dave", "Belle & Sebastian", "Iron & Wine", "Angus & Julia Stone", "Matt & Kim", "Chase & Status", "Above & Beyond", "Dan + Shay", "Brooks & Dunn", "Big & Rich", "Eric B. & Rakim", "Jack & Jack", "Huey Lewis & The News", "Derek & The Dominos", "Prince & The Revolution", "Joan Jett & The Blackhearts", "KC & The Sunshine Band", "Sly & The Family Stone", "Gladys Knight & The Pips", "Smokey Robinson & The Miracles", "Marina & The Diamonds", "Nico & Vinz", "Siouxsie & The Banshees", "Echo & The Bunnymen", "Hootie & The Blowfish", "Bill Haley & His Comets", "Milk & Bone", "Now, Now", "Seals & Crofts", "Zager & Evans")
        private val onePattern by lazy { Regex("(?i)(?<![\\p{L}\\p{N}])(?:" + one.joinToString("|") { Regex.escape(it) } + "|(?=\\S)(?!(?:/|x|with|feat\\.?|ft\\.?|featuring)\\s)(?:(?!\\s(?:/|x|with|feat\\.?|ft\\.?|featuring)\\s)[^,;&+()])+ & (?:co|sons|daughters|company|his orchestra))(?![\\p{L}\\p{N}])") }
        private val cut = Regex("(?i)\\s*[,;]\\s*|\\s+(?:/|&|\\+|x|with|\\(?feat(?:uring)?\\.?|ft\\.?)\\s+")
        private val cache = java.util.concurrent.ConcurrentHashMap<String, List<String>>()
        fun all(value: String): List<String> = cache.getOrPut(value) {
            var text = value; val kept = ArrayList<String>()
            if (text.any { it == '&' || it == ',' || it == '+' }) while (true) { val r = onePattern.find(text) ?: break; kept.add(r.value); text = text.replaceRange(r.range, "\u0002${kept.size - 1}\u0002") }
            val out = ArrayList<String>()
            for (piece in cut.split(text)) {
                var n = piece; kept.forEachIndexed { i, o -> n = n.replace("\u0002$i\u0002", o) }
                n = n.replace("(", "").replace(")", "").trim()
                if (n.isNotEmpty() && out.none { it.equals(n, true) }) out.add(n)
            }
            out
        }
        private val keys = java.util.concurrent.ConcurrentHashMap<String, String>()
        fun key(v: String): String = keys.getOrPut(v) { fold(v).filter { it.isLetterOrDigit() } }
        fun fold(v: String): String = Normalizer.normalize(v, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase(Locale.ROOT)
        fun baseTitle(v: String): String {
            val b = v.replace(Regex("\\s*[\\(\\[][^\\)\\]]*[\\)\\]]"), "").replace(Regex("\\s{2,}"), " ").replace(Regex("[\\s\\-–—:|]+$"), "").trim()
            return b.ifEmpty { v.trim() }
        }
    }
}
data class Group(val key: String, val main: Song, val members: List<Song>)
data class Mix(val id: String, val name: String, val ids: List<String>, val cover: String? = null, val coverId: String? = null) {
    val picture get() = coverId ?: cover
    companion object { fun of(o: JsonObject): Mix? { val id = o["id"].strOrNull ?: return null; return Mix(id, o["name"].strOrNull ?: "Playlist", o["ids"].list.map { it.str }, o["cover"].strOrNull, o["data"].obj["coverId"].strOrNull) } }
}
data class Me(val id: Int?, val name: String, val username: String?, val kind: String?, val own: Boolean, val sample: Boolean, val visit: Boolean, val cloud: Boolean, val shared: Boolean) {
    companion object { fun of(o: JsonObject) = Me(o["id"].numOrNull?.toInt(), o["name"].strOrNull ?: "Brew", o["username"].strOrNull?.ifEmpty { null }, o["kind"].strOrNull, o["own"].yes, o["sample"].yes, o["visit"].yes, o["cloud"].yes, o["shared"].yes) }
}
data class Status(val id: String, val liked: Boolean, val likedAt: Double, val plays: Int, val last: Double)
class Library(val me: Me, val tracks: List<Song>, val mixes: List<Mix>, val state: List<Status>, val videos: Set<String>, val art: Map<String, String>) {
    companion object {
        fun of(o: JsonObject) = Library(Me.of(o["me"].obj), o["tracks"].list.mapNotNull { (it as? JsonObject)?.let(Song::of) }, o["playlists"].list.mapNotNull { (it as? JsonObject)?.let(Mix::of) },
            o["state"].list.mapNotNull { (it as? JsonArray)?.takeIf { a -> a.size > 1 }?.let { a -> Status(a[0].str, a[1].int == 1, a.getOrNull(2).num, a.getOrNull(3).int, a.getOrNull(4).num) } },
            o["vm"].list.map { it.str }.toSet(), o["artists"].list.mapNotNull { r -> val a = r.list; val pic = a.getOrNull(1).obj["avatarId"].strOrNull; if (a.isNotEmpty() && pic != null && a[0].str.isNotEmpty()) a[0].str to pic else null }.toMap())
    }
}
data class Card(val id: String, val name: String, val subtitle: String, val tracks: List<Song>, val face: Song? = null) {
    val faceSong get() = face ?: tracks.firstOrNull()
    val round get() = id.startsWith("artist:")
    val info: String get() {
        val parts = ArrayList<String>(); tracks.firstOrNull()?.m?.year?.takeIf { it.isNotEmpty() }?.let { parts.add(it) }; parts.add(count(tracks.size, "song"))
        val t = tracks.mapNotNull { it.m.duration }; if (t.size == tracks.size && t.sum() >= 60) parts.add("${(t.sum() / 60).toInt()} min")
        return parts.joinToString(" · ")
    }
}
/** albums, artists and versions, worked out once whenever the songs change */
class Catalog(songs: List<Song> = emptyList(), art: Map<String, String> = emptyMap(), mine: (String) -> String? = { null }) {
    val lookup = HashMap<String, Song>(songs.size * 2)
    val albums: List<Card>
    val artists: List<Card>
    val picks: List<String>
    val versionKeys = HashMap<String, String>()
    val versions = HashMap<String, ArrayList<Song>>()
    init {
        val counts = HashMap<String, Int>()
        for (t in songs) {
            lookup[t.id] = t; val vk = t.versionKey; versionKeys[t.id] = vk; versions.getOrPut(vk) { ArrayList() }.add(t)
            for (k in listOf(t.artist, t.m.genre ?: "")) if (k.isNotEmpty() && k.length <= 32 && k != "Unknown artist") counts[k] = (counts[k] ?: 0) + 1
        }
        picks = counts.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).take(6).map { it.key }
        albums = songs.filter { !it.m.album.isNullOrBlank() }.groupBy { Song.fold(it.m.album!!.trim() + "|" + it.leadArtist) }.filter { it.value.size >= 2 }.map { (k, l) ->
            val ordered = l.sortedWith(compareBy<Song> { it.m.disc ?: 1 }.thenBy { it.m.track ?: Int.MAX_VALUE }.thenComparing { a, b -> natural(a.title, b.title) }.thenBy { it.id })
            val f = l[0]; val name = f.m.album!!.trim(); val id = "album:$k"
            val pic = mine(id) ?: art["album:" + Song.key(name) + "|" + Song.key(f.leadArtist)]
            Card(id, name, f.leadArtist, ordered, pic?.let { ordered[0].pictured(it) })
        }.sortedWith(compareByDescending<Card> { c -> c.tracks.maxOf { it.addedAt ?: 0.0 } }.thenBy { it.id })
        val by = LinkedHashMap<String, ArrayList<Song>>(); val names = HashMap<String, String>()
        for (t in songs) for (n in Song.all(t.artist)) { val k = Song.key(n); if (k.isEmpty() || n == "Unknown artist") continue; by.getOrPut(k) { ArrayList() }.add(t); names.getOrPut(k) { n } }
        artists = by.map { (k, l) -> val pic = mine("artist:$k") ?: art[k]; Card("artist:$k", names[k] ?: k, count(l.size, "song"), l, pic?.let { l[0].pictured(it) } ?: l.firstOrNull { it.cover != null }) }
            .sortedWith { a, b -> collator.compare(a.name, b.name) }
    }
    fun grouped(tracks: List<Song>, plays: Map<String, Int>, pref: Map<String, String>): List<Group> {
        val here = LinkedHashMap<String, ArrayList<Song>>(); val seen = HashSet<String>()
        for (t in tracks) if (seen.add(t.id)) here.getOrPut(versionKeys[t.id] ?: t.versionKey) { ArrayList() }.add(t)
        return here.map { (k, l) ->
            val main = l.firstOrNull { it.id == pref[k] } ?: l.sortedWith(compareByDescending<Song> { plays[it.id] ?: 0 }.thenBy { it.addedAt ?: 0.0 }).first()
            val inList = l.map { it.id }.toSet()
            Group(k, main, listOf(main) + l.filter { it.id != main.id } + (versions[k] ?: emptyList()).filter { it.id !in inList })
        }
    }
}
/** "Track 2" before "Track 10" */
fun natural(a: String, b: String): Int {
    val r = Regex("\\d+|\\D+"); val x = r.findAll(a.lowercase()).map { it.value }.toList(); val y = r.findAll(b.lowercase()).map { it.value }.toList()
    for (i in 0 until minOf(x.size, y.size)) {
        val n = x[i].toLongOrNull(); val m = y[i].toLongOrNull()
        val c = if (n != null && m != null) n.compareTo(m) else collator.compare(x[i], y[i])
        if (c != 0) return c
    }
    return x.size - y.size
}

/** songs that aren't in your library but play for a moment: the host's copy when you listen together */
object TempSongs {
    val audio = HashMap<String, String>(); val art = HashMap<String, File>(); val lyrics = HashMap<String, String>()
    fun clear() { audio.clear(); art.clear(); lyrics.clear() }
}

/** names, fingerprints and lyric files: worked out exactly like Brew on the computer and the iPhone */
object BrewFiles {
    fun safe(t: String) = t.map { if (it.isLetterOrDigit() || it == '-' || it == '_') it else '_' }.joinToString("")
    fun isLocal(id: String) = id.startsWith("f:")
    fun isCloud(id: String) = id.length == 17 && id[0] == 'p' && id.drop(1).all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }
    fun cloudFp(id: String): String? = if (isCloud(id)) "t:" + id.drop(1) else null
    fun cloudId(fp: String): String? = ("p" + fp.drop(2)).takeIf { fp.startsWith("t:") && isCloud(it) }
    fun nrm(s: String): String {
        val b = StringBuilder(); val d = Normalizer.normalize(s.lowercase(Locale.ROOT), Normalizer.Form.NFKD); var i = 0
        while (i < d.length) {
            val c = d.codePointAt(i); i += Character.charCount(c)
            if (c in 0x300..0x36F) continue
            when (Character.getType(c).toByte()) {
                Character.UPPERCASE_LETTER, Character.LOWERCASE_LETTER, Character.TITLECASE_LETTER, Character.MODIFIER_LETTER, Character.OTHER_LETTER, Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER -> b.appendCodePoint(c)
            }
        }
        return b.toString()
    }
    private fun fnv(s: String): String { var h = 0x811c9dc5.toInt(); for (c in s) { h = h xor c.code; h *= 16777619 }; return "%08x".format(h) }
    fun fingerprint(title: String, artist: String): String { val k = nrm(title) + "|" + nrm(artist); return "t:" + fnv(k) + fnv("brew:$k") }
    fun keepUnseen(shown: List<String>, old: List<String>, seen: (String) -> Boolean): List<String> {
        val out = ArrayList(shown.distinct())
        old.forEachIndexed { n, fp -> if (!seen(fp) && fp !in out) { val before = old.subList(0, n).lastOrNull { it in out }; out.add(before?.let { out.indexOf(it) + 1 } ?: 0, fp) } }
        return out
    }
    fun leadingNumber(name: String): Pair<Int, Int> {
        val stem = name.substringBeforeLast('.', name).trim()
        Regex("^([1-9])[-.](\\d{2})[ \\-._]").find(stem)?.let { return it.groupValues[2].toInt() to it.groupValues[1].toInt() }
        Regex("^(\\d{1,2})[ \\-._)](?=.*[\\p{L}\\p{N}])").find(stem)?.let { val n = it.groupValues[1].toInt(); if (n > 0) return n to 0 }
        return 0 to 0
    }
    fun firstNumber(t: String?): Int = t?.trim()?.takeWhile { it.isDigit() }?.toIntOrNull()?.coerceAtMost(999) ?: 0
    fun parseFileName(name: String, known: String): Pair<String?, String?> {
        val base = name.substringBeforeLast('.', name).replace('_', ' ').replace(Regex("\\s+"), " ").trim()
        val parts = ArrayList(base.split(Regex("\\s+[-–—]\\s+")).map { it.trim() }.filter { it.isNotEmpty() })
        parts.firstOrNull()?.let { f -> if (Regex("^\\d{1,4}(?:[.\\s)]+.+)?$").matches(f)) { val rest = f.replace(Regex("^\\d{1,4}[.\\s)]*"), ""); if (rest.isEmpty()) parts.removeAt(0) else parts[0] = rest } }
        if (parts.isEmpty()) return base.ifEmpty { null } to null
        if (parts.size == 1) return parts[0] to null
        val ka = nrm(known)
        if (ka.isNotEmpty()) { val rest = parts.filter { nrm(it) != ka }; if (rest.isNotEmpty() && rest.size < parts.size) return rest.joinToString(" - ") to known }
        return parts.drop(1).joinToString(" - ") to parts[0]
    }
    private val stamp = Regex("\\[(\\d{1,3}):(\\d{1,2}(?:[.:]\\d{1,3})?)\\]")
    private fun r3(d: Double) = Math.round(d * 1000) / 1000.0
    /** .lrc or plain text → Brew's own way of keeping lyrics */
    fun lyricModel(text: String): JsonObject? {
        var offset = 0.0; val timed = ArrayList<Pair<Double, String>>(); val plain = ArrayList<String>()
        for (raw in text.replace("\r", "").split("\n")) {
            val line = raw.trim()
            val o = Regex("(?i)^\\[offset:\\s*([+-]?\\d+)\\]").find(line)
            if (o != null) { offset = (o.groupValues[1].toDoubleOrNull() ?: 0.0) / 1000; continue }
            val hits = stamp.findAll(line).toList()
            if (hits.isEmpty()) { if (!Regex("(?i)^\\[[a-z]+:.*").matches(line)) plain.add(line); continue }
            val words = line.substring(hits.last().range.last + 1).replace(Regex("<\\d{1,3}:\\d{1,2}(?:[.:]\\d{1,3})?>"), "").replace(Regex("\\s+"), " ").trim()
            for (h in hits) timed.add(maxOf(0.0, h.groupValues[1].toDouble() * 60 + (h.groupValues[2].replace(":", ".").toDoubleOrNull() ?: 0.0) - offset) to words)
        }
        if (timed.size >= 2) {
            timed.sortBy { it.first }
            val lines = timed.mapIndexed { i, t -> jo("start" to r3(t.first), "text" to t.second, "words" to null, "section" to null, "end" to timed.getOrNull(i + 1)?.let { r3(it.first) }) }
            return jo("model" to jo("synced" to true, "kind" to "line", "lines" to lines), "plain" to timed.map { it.second }.filter { it.isNotEmpty() }.joinToString("\n"))
        }
        val body = plain.joinToString("\n").trim(); if (body.isEmpty()) return null
        return jo("model" to jo("synced" to false, "kind" to "plain", "lines" to body.split("\n").map { jo("start" to null, "end" to null, "text" to it, "words" to null, "section" to null) }), "plain" to body)
    }
}

/** search that forgives one wrong letter (two in long words) */
object Find {
    private fun words(s: String) = Song.fold(s).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
    fun <T> rank(items: List<T>, query: String, text: (T) -> String): List<T> {
        val q = query.trim(); if (q.isEmpty()) return emptyList()
        val f = Song.fold(q); val parts = words(q); val exact = ArrayList<T>(); val near = ArrayList<T>()
        for (i in items) { val t = text(i); if (Song.fold(t).contains(f)) exact.add(i) else if (parts.isNotEmpty() && matches(t, parts)) near.add(i) }
        return exact + near
    }
    fun matches(text: String, parts: List<String>): Boolean {
        val hay = words(text); val all = hay.joinToString("")
        return parts.all { w -> all.contains(w) || (w.length >= 4 && (hay.any { near(it, w) || (it.length > w.length && near(it.take(w.length), w)) } || slide(all, w))) }
    }
    private fun slide(hay: String, w: String): Boolean {
        val lim = if (w.length >= 8) 2 else 1; if (hay.length < w.length - lim) return false
        for (i in hay.indices) { if (hay[i] != w[0] && hay.getOrNull(i + 1) != w[1] && hay[i] != w[1]) continue
            for (len in w.length - lim..w.length + lim) if (len > 0 && i + len <= hay.length && near(hay.substring(i, i + len), w)) return true }
        return false
    }
    fun near(a: String, b: String): Boolean {
        if (a == b) return true
        val lim = if (b.length >= 8) 2 else if (b.length >= 4) 1 else 0
        if (lim == 0 || kotlin.math.abs(a.length - b.length) > lim || a.isEmpty()) return false
        var before = IntArray(0); var prev = IntArray(b.length + 1) { it }
        for (i in 1..a.length) {
            val cur = IntArray(b.length + 1); cur[0] = i; var best = i
            for (k in 1..b.length) {
                var v = minOf(prev[k] + 1, cur[k - 1] + 1, prev[k - 1] + if (a[i - 1] == b[k - 1]) 0 else 1)
                if (i > 1 && k > 1 && a[i - 1] == b[k - 2] && a[i - 2] == b[k - 1] && before.isNotEmpty()) v = minOf(v, before[k - 2] + 1)
                cur[k] = v; best = minOf(best, v)
            }
            if (best > lim) return false
            before = prev; prev = cur
        }
        return prev[b.length] <= lim
    }
}
