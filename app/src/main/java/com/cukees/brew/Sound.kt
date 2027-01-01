package com.cukees.brew

import android.media.AudioAttributes
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.SoundPool
import androidx.compose.ui.graphics.Color
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import kotlinx.coroutines.*
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*

/** the equalizer: the same bands and presets as Brew on the computer and the iPhone */
object Eq {
    val presets = listOf("off" to "Normal", "bass" to "Bass boost", "warm" to "Warm", "vocal" to "Vocals", "bright" to "Bright", "late" to "Late night", "own" to "My own")
    var own: List<Float> get() = Prefs.str("brewSoundOwn").split(",").mapNotNull { it.toFloatOrNull()?.coerceIn(-12f, 12f) }.takeIf { it.size == 5 } ?: List(5) { 0f }
        set(v) { Prefs.put("brewSoundOwn", v.joinToString(",")); reload() }
    private fun gains(p: String): List<Float> = when (p) { "bass" -> listOf(6f, 3f, 0f, 0f, 0f); "warm" -> listOf(3f, 2f, 0f, -1f, -2f); "vocal" -> listOf(-2f, 0f, 3f, 3f, 1f); "bright" -> listOf(0f, 0f, 0f, 2f, 5f); "late" -> listOf(4f, 1f, 0f, -2f, -4f); "own" -> own; else -> List(5) { 0f } }
    @Volatile var now: List<Float> = List(5) { 0f }; private set
    @Volatile var version = 0; private set
    fun reload() { now = gains(S.preset); version++ }
}
private class Biquad(val b0: Float = 1f, val b1: Float = 0f, val b2: Float = 0f, val a1: Float = 0f, val a2: Float = 0f) {
    companion object {
        fun make(kind: Int, f: Double, db: Double, rate: Double): Biquad {
            if (abs(db) < 0.01 || rate < 8000 || f >= rate * 0.45) return Biquad()
            val A = 10.0.pow(db / 40); val w = 2 * PI * f / rate; val c = cos(w); val s = sin(w)
            val (b, a) = when (kind) {
                1 -> { val al = s / 2; doubleArrayOf(1 + al * A, -2 * c, 1 - al * A) to doubleArrayOf(1 + al / A, -2 * c, 1 - al / A) }
                0 -> { val k = sqrt(A) * s * sqrt(2.0); doubleArrayOf(A * ((A + 1) - (A - 1) * c + k), 2 * A * ((A - 1) - (A + 1) * c), A * ((A + 1) - (A - 1) * c - k)) to doubleArrayOf((A + 1) + (A - 1) * c + k, -2 * ((A - 1) + (A + 1) * c), (A + 1) + (A - 1) * c - k) }
                else -> { val k = sqrt(A) * s * sqrt(2.0); doubleArrayOf(A * ((A + 1) + (A - 1) * c + k), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - k)) to doubleArrayOf((A + 1) - (A - 1) * c + k, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - k) }
            }
            return Biquad((b[0] / a[0]).toFloat(), (b[1] / a[0]).toFloat(), (b[2] / a[0]).toFloat(), (a[1] / a[0]).toFloat(), (a[2] / a[0]).toFloat())
        }
    }
}
/** The song's sound on its way to the speaker: a copy for friends when you host live, then the equalizer and Even volume. Gapless stays gapless. */
class BrewProcessor : BaseAudioProcessor() {
    private var f = Array(5) { Biquad() }; private var z = FloatArray(0); private var ver = -1; private var flat = true; private var pre = 1f; private var gain = 1f
    override fun onConfigure(i: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat = if (i.encoding == C.ENCODING_PCM_16BIT) i else if (i.encoding == C.ENCODING_PCM_FLOAT) AudioProcessor.AudioFormat.NOT_SET else AudioProcessor.AudioFormat.NOT_SET
    override fun onFlush() { z = FloatArray(5 * 2 * max(1, inputAudioFormat.channelCount)); ver = -1 }
    override fun queueInput(input: ByteBuffer) {
        val n = input.remaining(); if (n == 0) return; val ch = inputAudioFormat.channelCount; val rate = inputAudioFormat.sampleRate
        if (Tap.live) Tap.feed(input.duplicate().order(ByteOrder.nativeOrder()), ch, rate)
        if (ver != Eq.version) { ver = Eq.version; val g = Eq.now; val spec = listOf(0 to 60.0, 1 to 250.0, 1 to 1000.0, 1 to 4000.0, 2 to 12000.0)
            f = Array(5) { Biquad.make(spec[it].first, spec[it].second, g[it].toDouble(), rate.toDouble()) }; flat = g.all { abs(it) < 0.01f }; pre = 10f.pow(-max(0f, g.max()) * 0.5f / 20) }
        val out = replaceOutputBuffer(n); val want = (if (S.even) Loudness.now else 1f) * (if (flat) 1f else pre)
        if (flat && abs(want - 1) < 0.0005f && abs(gain - 1) < 0.0005f) { out.put(input); out.flip(); return }
        val frames = n / 2 / ch; val step = (want - gain) / max(1, frames); val src = input.asShortBuffer(); val dst = out.asShortBuffer(); var g = gain
        for (k in 0 until frames) { g += step
            for (c in 0 until ch) { var x = src.get(k * ch + c) / 32768f * g
                if (!flat) for (i in 0 until 5) { val b = f[i]; val m = (i * ch + c) * 2; val y = b.b0 * x + z[m]; z[m] = b.b1 * x - b.a1 * y + z[m + 1]; z[m + 1] = b.b2 * x - b.a2 * y; x = y }
                val a = abs(x); if (a > 0.9f) x = sign(x) * (0.9f + 0.1f * tanh((a - 0.9f) * 10))
                dst.put(k * ch + c, (x * 32767).roundToInt().coerceIn(-32768, 32767).toShort()) } }
        gain = want; input.position(input.limit()); out.position(n); out.flip()
    }
}
/** what friends hear when you host with live sound: 48 kHz stereo, kept a few seconds */
object Tap {
    val main = BrewProcessor()
    @Volatile var live = false
    private val ring = ShortArray(48000 * 2 * 10); private var r = 0; private var n = 0; private var pos = 0.0; private var lastL = 0f; private var lastR = 0f
    private var gate = 36000; private var priming = true; private var waited = 0
    @Synchronized fun clear() { r = 0; n = 0; priming = true; waited = 0; pos = 0.0 }
    @Synchronized private fun put(a: Short, b: Short) { if (n + 2 > ring.size) { r = (r + 2) % ring.size; n -= 2 }; var w = (r + n) % ring.size; ring[w] = a; w++; if (w == ring.size) w = 0; ring[w] = b; n += 2 }
    fun feed(b: ByteBuffer, ch: Int, rate: Int) {
        val s = b.asShortBuffer(); val frames = s.remaining() / ch; val step = rate / 48000.0
        for (k in 0 until frames) { val l = s.get(k * ch).toFloat(); val rr = if (ch > 1) s.get(k * ch + 1).toFloat() else l
            while (pos < 1.0) { val t = pos.toFloat(); put((lastL + (l - lastL) * t).toInt().toShort(), (lastR + (rr - lastR) * t).toInt().toShort()); pos += step }
            pos -= 1.0; lastL = l; lastR = rr }
    }
    /** 10 ms for the friends; silence until enough is waiting, so it never stutters */
    @Synchronized fun take(out: ByteBuffer, frames: Int) {
        if (!priming && n < frames * 2) { priming = true; gate = min(96000, gate + 24000); waited = 0 }
        if (priming) { if (n >= frames * 2) waited++; if (n / 2 >= gate || (waited > 210 && n >= frames * 2)) priming = false }
        for (k in 0 until frames * 2) { if (priming) out.putShort(0) else { out.putShort(ring[r]); r = (r + 1) % ring.size; n-- } }
    }
}

/** decodes a part of a file without playing it */
object Decode {
    fun run(f: File, from: Double, to: Double, each: (ShortArray, Int, Int, Int, Double) -> Boolean): Boolean {
        val ex = MediaExtractor(); var codec: MediaCodec? = null
        try {
            ex.setDataSource(f.path); val t = (0 until ex.trackCount).firstOrNull { ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true } ?: return false
            val fmt = ex.getTrackFormat(t); ex.selectTrack(t); if (from > 0) ex.seekTo((from * 1e6).toLong(), MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            codec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!); codec.configure(fmt, null, null, 0); codec.start()
            var rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE); var ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT); var enc = 2; val info = MediaCodec.BufferInfo(); var ended = false; var idle = 0
            while (true) {
                if (!ended) { val i = codec.dequeueInputBuffer(5000); if (i >= 0) { val b = codec.getInputBuffer(i)!!; val n = ex.readSampleData(b, 0); val at = ex.sampleTime
                    if (n < 0 || at > to * 1e6) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); ended = true } else { codec.queueInputBuffer(i, 0, n, at, 0); ex.advance() } } }
                val o = codec.dequeueOutputBuffer(info, 5000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) { val x = codec.outputFormat; rate = x.getInteger(MediaFormat.KEY_SAMPLE_RATE); ch = x.getInteger(MediaFormat.KEY_CHANNEL_COUNT); enc = if (x.containsKey(MediaFormat.KEY_PCM_ENCODING)) x.getInteger(MediaFormat.KEY_PCM_ENCODING) else 2; continue }
                if (o < 0) { if (++idle > 600) return false; continue }; idle = 0
                val b = codec.getOutputBuffer(o)!!.order(ByteOrder.nativeOrder()); b.position(info.offset); b.limit(info.offset + info.size)
                val s = when (enc) { 4 -> { val fb = b.asFloatBuffer(); ShortArray(fb.remaining()) { (fb.get(it).coerceIn(-1f, 1f) * 32767).toInt().toShort() } }; else -> { val sb = b.asShortBuffer(); ShortArray(sb.remaining()).also { sb.get(it) } } }
                codec.releaseOutputBuffer(o, false)
                if (s.isNotEmpty() && !each(s, s.size, ch, rate, info.presentationTimeUs / 1e6)) return true
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
            }
        } catch (_: Throwable) { return false } finally { runCatching { codec?.stop() }; runCatching { codec?.release() }; runCatching { ex.release() } }
    }
    fun length(f: File): Double { val ex = MediaExtractor(); return try { ex.setDataSource(f.path); (0 until ex.trackCount).map { ex.getTrackFormat(it) }.firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }?.getLong(MediaFormat.KEY_DURATION)?.let { it / 1e6 } ?: 0.0 } catch (_: Throwable) { 0.0 } finally { ex.release() } }
}
private val quiet = Dispatchers.IO.limitedParallelism(1)

/** silence before the first sound and after the last one is a gap too: looked up once per file */
object Edges {
    private val known = HashMap<String, DoubleArray>(); private val running = HashSet<String>()
    private val file by lazy { File(app.filesDir, "edges.json").also { f -> runCatching { f.readText().parseObj()?.forEach { (k, v) -> known[k] = v.list.map { it.num }.toDoubleArray() } } } }
    fun known(id: String): DoubleArray? { file; return known[id]?.takeIf { it.size == 3 } }
    fun start(e: DoubleArray) = if (e[0] > 0.2) max(0.0, e[0] - 0.06) else 0.0
    fun end(e: DoubleArray): Double? = if (e[2] - e[1] > 0.2) min(e[2], e[1] + 0.06) else null
    fun measure(id: String, f: File, done: () -> Unit) {
        if (!running.add(id)) return
        main.launch { val e = withContext(quiet) { look(f) }; running.remove(id); known[id] = e ?: DoubleArray(0); if (known.size > 6000) known.keys.take(600).forEach { known.remove(it) }
            withContext(IO) { runCatching { file.writeText(JsonObject(known.mapValues { j(it.value.toList()) }).toString()) } }; if (e != null) done() }
    }
    private fun look(f: File): DoubleArray? {
        val d = Decode.length(f); if (d <= 5 || d > 7200) return null; var first = -1.0
        Decode.run(f, 0.0, min(d, 40.0)) { s, n, ch, r, at -> val i = (0 until n).firstOrNull { s[it] > 33 || s[it] < -33 }; if (i != null) { first = at + i / ch / r.toDouble(); false } else true }
        if (first < 0) return null; var last = -1.0
        val see: (ShortArray, Int, Int, Int, Double) -> Boolean = { s, n, ch, r, at -> val i = (n - 1 downTo 0).firstOrNull { s[it] > 33 || s[it] < -33 }; if (i != null) last = at + (i / ch + 1) / r.toDouble(); true }
        Decode.run(f, max(0.0, d - 25), d, see); if (last < 0 && d > 25) Decode.run(f, max(0.0, d - 180), d, see)
        return if (last > first) doubleArrayOf(max(0.0, first), min(last, d), d) else null
    }
}
/** how loud a song is, measured once from its file on the phone */
object Loudness {
    @Volatile var now = 1f; private set
    suspend fun prepare(s: Song) {
        now = 1f; if (!S.even) return; val k = "loud-" + s.id; val kept = Prefs.str(k).toDoubleOrNull()
        val v = kept ?: (MyMusic.file(s.id) ?: Downloads.file(s.id))?.let { f -> withContext(quiet) { level(f) } }?.also { Prefs.put(k, it.toString()) } ?: return
        if (P.current?.id == s.id) now = 10.0.pow((-16 - v).coerceIn(-12.0, 9.0) / 20).toFloat()
    }
    private fun level(f: File): Double? {
        val blocks = ArrayList<Double>(); var sum = 0.0; var c = 0
        Decode.run(f, 0.0, 7200.0) { s, n, ch, r, _ -> var i = 0; val size = r * 2 / 5; while (i < n) { var x = 0.0; for (q in 0 until ch) if (i + q < n) x += s[i + q]; x /= 32768.0 * ch; sum += x * x; if (++c == size) { blocks.add(sum / size); sum = 0.0; c = 0 }; i += ch }; true }
        val loud = blocks.filter { it > 1e-7 }; if (loud.isEmpty()) return null; val gate = loud.average() * 0.1; val m = loud.filter { it > gate }.average(); return if (m > 0) 10 * log10(m) else null
    }
}
data class FileQuality(val codec: String, val lossless: Boolean, val bits: Int?, val rate: Int?, val kbps: Int?, val channels: Int?) {
    val hiRes get() = lossless && ((bits ?: 0) > 16 || (rate ?: 0) > 48000)
    val tag get() = if (hiRes) "HI-RES" else if (lossless) "LOSSLESS" else null
    private val kHz get() = rate?.takeIf { it > 0 }?.let { r -> (if (r % 1000 == 0) "${r / 1000}" else "%.1f".format(r / 1000.0)) + " kHz" }
    fun text(long: Boolean) = (listOf(codec) + if (lossless) listOfNotNull(bits?.let { "$it-bit" }, kHz, if (long) kbps?.let { "%,d kbps".format(it) } else null) else listOfNotNull(kbps?.let { "$it kbps" }, if (long) kHz else null)).plus(if (long) listOfNotNull(channels?.let { if (it == 1) "mono" else if (it == 2) "stereo" else "$it channels" }) else emptyList()).joinToString(" · ")
    companion object {
        suspend fun of(s: Song, f: Format): FileQuality {
            val m = f.sampleMimeType ?: ""; val lossless = m in listOf(MimeTypes.AUDIO_FLAC, MimeTypes.AUDIO_RAW, MimeTypes.AUDIO_WAV, MimeTypes.AUDIO_ALAC)
            val codec = when (m) { MimeTypes.AUDIO_MPEG -> "MP3"; MimeTypes.AUDIO_AAC -> "AAC"; MimeTypes.AUDIO_FLAC -> "FLAC"; MimeTypes.AUDIO_RAW, MimeTypes.AUDIO_WAV -> "WAV"; MimeTypes.AUDIO_ALAC -> "ALAC"; MimeTypes.AUDIO_OPUS -> "Opus"; MimeTypes.AUDIO_VORBIS -> "Vorbis"; else -> m.substringAfter('/').uppercase().ifEmpty { "Audio" } }
            val file = MyMusic.file(s.id) ?: Downloads.file(s.id)
            val (bits, rate) = withContext(IO) { file?.let { flac(it) } } ?: (when (f.pcmEncoding) { C.ENCODING_PCM_16BIT -> 16; C.ENCODING_PCM_24BIT -> 24; C.ENCODING_PCM_32BIT, C.ENCODING_PCM_FLOAT -> 32; else -> null } to null)
            val d = s.m.duration ?: 0.0; val kbps = f.averageBitrate.takeIf { it > 0 }?.let { it / 1000 } ?: f.bitrate.takeIf { it > 0 }?.let { it / 1000 } ?: if (file != null && d > 5) (file.length() * 8 / d / 1000).toInt() else null
            return FileQuality(codec, lossless, if (lossless) bits else null, rate ?: f.sampleRate.takeIf { it > 0 }, kbps, f.channelCount.takeIf { it > 0 })
        }
        private fun flac(f: File): Pair<Int?, Int?>? = runCatching { f.inputStream().use { i -> val b = ByteArray(64); if (i.read(b) < 42 || b.copyOf(4).decodeToString() != "fLaC") return null
            val v = ByteBuffer.wrap(b, 18, 8).long; ((((v ushr 36) and 31) + 1).toInt()) to ((v ushr 44).toInt() and 0xFFFFF) } }.getOrNull()
    }
}
/** Brew's own little sounds */
object BrewSounds {
    private val pool by lazy { SoundPool.Builder().setMaxStreams(4).setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build() }
    private val ids by lazy { mapOf("pop" to R.raw.pop, "sparkle" to R.raw.sparkle, "tick" to R.raw.tick, "untick" to R.raw.untick, "whoosh" to R.raw.whoosh).mapValues { pool.load(app, it.value, 1) } }
    var on by Pref("brewSounds", true)
    fun warm() { if (on) ids }
    fun play(n: String, v: Float = 0.5f) { if (on) ids[n]?.let { pool.play(it, v, v, 1, 0, 1f) } }
    /** something else makes sound (the metronome): it stops when a song starts */
    var other: (() -> Unit)? = null
    fun stop() { other?.invoke(); other = null }
}

/** lyrics on the lock screen, in the notification and the car: a long line comes in pieces that fit */
object LockLines {
    private const val ROOM = 30
    private fun width(s: String) = s.sumOf { c -> val v = c.code; (if (Character.getType(c) == Character.NON_SPACING_MARK.toInt()) 0 else if (v in 0x1100..0x115F || v in 0x2E80..0xA4CF || v in 0xAC00..0xD7A3 || v in 0xF900..0xFAFF || v in 0xFF00..0xFF60) 2 else 1).toInt() }
    fun make(l: List<Line>): List<Pair<Double, String>> {
        val t = l.filter { it.start != null }.sortedBy { it.start }; val out = ArrayList<Pair<Double, String>>()
        t.forEachIndexed { i, x -> val s = x.start!!; val text = x.text.trim(); if (text.isEmpty()) { out.add(s to "♪"); return@forEachIndexed }; val next = t.getOrNull(i + 1)?.start ?: (s + 8)
            split(tokens(x, text, s, next)).forEachIndexed { k, p -> out.add((if (k == 0) s else max(s, min(p.first, max(s, next - 0.3)))) to p.second) } }
        return out.sortedBy { it.first }
    }
    private fun tokens(l: Line, text: String, start: Double, next: Double): List<Pair<Double, String>> {
        val w = l.words
        if (w != null && w.size > 1 && w.all { it.start != null }) { val said = w.any { it.space != null }; val o = ArrayList<Pair<Double, String>>(); var glue = false
            for (x in w) { val t = x.text.trim(); if (t.isEmpty()) continue; if (glue && o.isNotEmpty()) o[o.size - 1] = o.last().first to o.last().second + t else o.add(x.start!! to t); glue = !(x.space ?: !said) && !x.text.last().isWhitespace() }
            if (o.joinToString("") { it.second }.filter { !it.isWhitespace() } == text.filter { !it.isWhitespace() }) return o }
        var p = text.split(Regex("\\s+")).filter { it.isNotEmpty() }; if (p.size == 1 && width(text) > ROOM) p = text.map { it.toString() }
        val all = max(1, p.sumOf { width(it) + 1 }).toDouble(); val len = min(max(0.4, next - start), all * 0.11); var at = 0.0
        return p.map { x -> (start + at / all * len to x).also { at += width(x) + 1 } }
    }
    private fun split(t: List<Pair<Double, String>>): List<Pair<Double, String>> {
        if (t.isEmpty()) return t; val letters = t.size > 1 && t.all { it.second.length == 1 && it.second[0].code > 127 }; val gap = if (letters) "" else " "; val g = gap.length
        fun pack(m: Int): List<Pair<Double, String>> { val o = ArrayList<Pair<Double, String>>(); for (w in t) { val x = o.lastOrNull(); if (x != null && width(x.second) + g + width(w.second) <= m) o[o.size - 1] = x.first to x.second + gap + w.second else o.add(w) }; return o }
        val best = pack(ROOM); if (best.size < 2) return best
        for (m in min(ROOM, width(t.joinToString(gap) { it.second }) / best.size)..ROOM) { val p = pack(m); if (p.size == best.size) return p }
        return best
    }
}

/** the colours of a cover: the player's background and the lock screen follow them */
data class Aura(val id: String, val color: Color, val light: Color, val kind: String) {
    companion object {
        suspend fun of(s: Song): Aura? { val b = Art.bitmap(s, 200) ?: return null
            return withContext(Dispatchers.Default) {
                val t = android.graphics.Bitmap.createScaledBitmap(if (b.config == android.graphics.Bitmap.Config.HARDWARE) b.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else b, 8, 8, true); var r = 0.0; var g = 0.0; var bl = 0.0; var w = 0.0
                for (y in 0 until 8) for (x in 0 until 8) { val p = t.getPixel(x, y); val a = (p shr 16 and 255) / 255.0; val c = (p shr 8 and 255) / 255.0; val d = (p and 255) / 255.0; val hi = max(a, max(c, d)); val lo = min(a, min(c, d)); val k = 0.25 + if (hi > 0) (hi - lo) / hi else 0.0; r += a * k; g += c * k; bl += d * k; w += k }
                val h = FloatArray(3); android.graphics.Color.RGBToHSV((r / w * 255).toInt(), (g / w * 255).toInt(), (bl / w * 255).toInt(), h)
                val deg = h[0]; val kind = if (h[1] < 0.18f || h[2] < 0.14f) "note" else if (deg < 18 || deg >= 320) "heart" else if (deg < 65) "star" else if (deg < 165) "petal" else if (deg < 200) "snow" else if (deg < 260) "bubble" else "star"
                val sat = if (h[1] < 0.18f) h[1] else min(0.85f, max(0.5f, h[1]))
                Aura(s.cover ?: s.id, Color(android.graphics.Color.HSVToColor(floatArrayOf(deg, sat, 0.95f))), Color(android.graphics.Color.HSVToColor(floatArrayOf(deg, sat * 0.45f, 1f))), kind)
            } }
    }
}
