package com.cukees.brew

import com.whl.quickjs.android.QuickJSLoader
import com.whl.quickjs.wrapper.QuickJSContext
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.util.concurrent.Executors

/** The computer's own lyric code (and the game's note maker), run as it is, always on one thread. */
object Js {
    private val thread = Executors.newSingleThreadExecutor { Thread(null, it, "brew-js", 8L shl 20) }.asCoroutineDispatcher()
    private var ctx: QuickJSContext? = null
    private val loaded = HashSet<String>()
    private fun engine(file: String): QuickJSContext {
        val c = ctx ?: run { QuickJSLoader.init(); QuickJSContext.create().also { ctx = it } }
        if (loaded.add(file)) c.evaluate(app.assets.open("$file.js").use { it.readBytes().decodeToString() } + "\n;0")
        return c
    }
    /** call a function of a file with text, get text back */
    suspend fun call(file: String, fn: String, vararg args: String): String? = withContext(thread) {
        runCatching {
            val c = engine(file)
            val list = args.joinToString(",") { JsonPrimitive(it).toString().replace("\u2028", "\\u2028").replace("\u2029", "\\u2029") }
            c.evaluate("(function(){ try { const r = $fn($list); return r == null ? '' : String(r); } catch (e) { return ''; } })()") as? String
        }.getOrNull()?.ifEmpty { null }
    }
    fun now(file: String, fn: String, vararg args: String): String? = runBlocking { call(file, fn, *args) }
}

object LyricFix {
    suspend fun run(name: String, vararg args: Any?): JsonElement? = Js.call("lyrfix", "brewFix", name, j(args.toList()).toString())?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() }
    fun model(file: String?): JsonObject? = file?.parseObj()?.get("model")?.let { it as? JsonObject }?.takeIf { it["lines"].list.isNotEmpty() }
    fun lines(file: String): List<String>? = model(file)?.get("lines").list.map { it.obj["text"].str }.ifEmpty { null }
    fun alike(a: JsonObject, b: JsonObject) = a["synced"].yes == b["synced"].yes && a["lines"] == b["lines"]
    /** what the lyrics say as one short number, to know them again */
    suspend fun sig(file: String): String? = lines(file)?.let { l -> run("sig", jo("lines" to l.map { jo("text" to it) })).str.ifEmpty { null } }
    suspend fun text(m: JsonObject) = run("toText", m).str
    suspend fun line(m: JsonObject, i: Int, t: String) = run("setLine", m, i, t) as? JsonObject
    suspend fun whole(m: JsonObject, t: String) = run("text", m, t) as? JsonObject
    suspend fun move(m: JsonObject, i: Int, by: Double) = (run("moveLine", m, i, by) as? JsonObject)?.get("model") as? JsonObject
    fun untimed(m: JsonObject) = jo("synced" to false, "kind" to "plain", "lines" to m["lines"].list.map { l -> JsonObject(mapOf("start" to JsonNull, "end" to JsonNull, "words" to JsonNull, "text" to j(l.obj["text"].str), "section" to (l.obj["section"] ?: JsonNull)) + (l.obj["bg"]?.let { mapOf("bg" to it) } ?: emptyMap())) })
    /** what Brew keeps: the lyrics as before, with the new lines */
    fun file(m: JsonObject, old: String?): String {
        val raw = (old?.parseObj() ?: JsonObject(emptyMap())).toMutableMap()
        fun words(x: JsonObject?) = x?.get("lines").list.sumOf { it.obj["words"].list.size }
        if (words(raw["model"] as? JsonObject) != words(m)) raw.remove("sylTap")
        raw["model"] = m; raw["plain"] = JsonPrimitive(m["lines"].list.joinToString("\n") { it.obj["text"].str })
        return JsonObject(raw).toString()
    }
    fun mine(id: String) = BrewFiles.isLocal(id) || BrewFiles.isCloud(id)
    /** a JSON, LRC or text file as Brew keeps lyrics */
    suspend fun read(bytes: ByteArray): String? {
        if (bytes.isEmpty() || bytes.size > 8_388_608) return null
        val text = runCatching { Charsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString() }.getOrNull() ?: bytes.toString(Charsets.ISO_8859_1)
        if (text.trimStart('\uFEFF', ' ', '\n', '\r', '\t').let { it.startsWith("{") || it.startsWith("[{") || it.startsWith("[\n") }) Js.call("lyrics-parse", "brewParse", text)?.let { if (model(it) != null) return it }
        return BrewFiles.lyricModel(text)?.toString()
    }
}

data class Word(val text: String, val start: Double?, val end: Double?, val space: Boolean?)
data class Line(val start: Double?, val text: String, val words: List<Word>?, val bg: Boolean, val section: String?, val end: Double?)
class Lyrics(val synced: Boolean, val lines: List<Line>) {
    val wordly = lines.any { !it.words.isNullOrEmpty() }
    companion object {
        fun of(file: String?): Lyrics? {
            val m = LyricFix.model(file) ?: return null
            return Lyrics(m["synced"].yes, m["lines"].list.map { r -> val o = r.obj
                Line(o["start"].numOrNull, o["text"].str, (o["words"] as? JsonArray)?.mapNotNull { w -> (w as? JsonObject)?.let { Word(it["text"].str, it["start"].numOrNull, it["end"].numOrNull, (it["space"] as? JsonPrimitive)?.booleanOrNull) } }?.ifEmpty { null }, o["bg"].yes, o["section"].strOrNull?.ifEmpty { null }, o["end"].numOrNull) })
        }
        /** lyrics of any song: on the phone, with the host's copy, downloaded, or from cukees.com */
        suspend fun raw(s: Song): String? {
            TempSongs.lyrics[s.id]?.let { return it }
            if (BrewFiles.isLocal(s.id)) return MyMusic.lyrics(s.id)
            val there = runCatching { API.call(API.lyricsPath(s.id)).decodeToString() }
            there.getOrNull()?.let { return it }
            return Downloads.lyrics(s.id)
        }
    }
}
