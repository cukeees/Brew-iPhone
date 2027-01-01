package com.cukees.brew

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.SharedPreferences
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.disk.DiskCache
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

lateinit var app: BrewApp
val main = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
val ui = Handler(Looper.getMainLooper())
val IO = Dispatchers.IO
fun now(): Double = System.currentTimeMillis().toDouble()

class BrewApp : Application(), ImageLoaderFactory {
    override fun onCreate() {
        super.onCreate()
        app = this
        Prefs.sp = getSharedPreferences("brew", Context.MODE_PRIVATE)
        CrashLog.install(this)
        Net.start(this)
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("play", "Music", NotificationManager.IMPORTANCE_LOW))
        nm.createNotificationChannel(NotificationChannel("friends", "Friends", NotificationManager.IMPORTANCE_DEFAULT))
        nm.createNotificationChannel(NotificationChannel("news", "News from Brew", NotificationManager.IMPORTANCE_DEFAULT))
    }
    /** covers need the login, so pictures go through the same client */
    override fun newImageLoader() = ImageLoader.Builder(this).okHttpClient(API.client).crossfade(160).allowHardware(true)
        .diskCache { DiskCache.Builder().directory(File(cacheDir, "pictures")).maxSizeBytes(300L shl 20).build() }.respectCacheHeaders(false).build()
}

/** the last crash, kept on the phone: shown in Settings so it can be sent to support */
object CrashLog {
    private fun file(c: Context) = File(c.filesDir, "last-crash.txt")
    fun install(c: Context) {
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            runCatching { file(c).writeText("Brew ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}) · Android ${Build.VERSION.RELEASE} · ${Build.MANUFACTURER} ${Build.MODEL}\n" + e.stackTraceToString().take(12000)) }
            before?.uncaughtException(t, e)
        }
    }
    fun read(): String? = file(app).takeIf { it.exists() }?.readText()
    fun clear() { file(app).delete() }
    /** sent without your login: a report isn't tied to an account */
    fun send() { val t = read() ?: return; clear(); if (!S.crash) return; val l = t.split("\n", limit = 2); val stack = l.getOrElse(1) { "" }
        go { runCatching { val b = jo("kind" to "crash", "app" to BuildConfig.VERSION_NAME, "build" to "android ${BuildConfig.VERSION_CODE}", "os" to "Android ${Build.VERSION.RELEASE}", "device" to "${Build.MANUFACTURER} ${Build.MODEL}", "why" to stack.lineSequence().first().take(300), "stack" to stack)
            API.raw(Request.Builder().url(API.root + "/api/crash").header("X-Brew", "1").post(b.toString().toRequestBody("application/json".toMediaType())).build(), API.client.newBuilder().cookieJar(CookieJar.NO_COOKIES).build()).close() } } }
}

// ---------------------------------------------------------------- settings
object Prefs {
    lateinit var sp: SharedPreferences
    fun str(k: String, d: String = ""): String = sp.getString(k, d) ?: d
    fun put(k: String, v: Any?) = sp.edit().apply {
        when (v) { null -> remove(k); is String -> putString(k, v); is Boolean -> putBoolean(k, v); is Int -> putInt(k, v); is Long -> putLong(k, v); is Float -> putFloat(k, v); is Double -> putString(k, v.toString()); else -> putString(k, v.toString()) }
    }.apply()
    fun dbl(k: String, d: Double = 0.0) = runCatching { sp.getString(k, null)?.toDoubleOrNull() }.getOrNull() ?: d
    fun obj(k: String): JsonObject = runCatching { Json.parseToJsonElement(str(k, "{}")).jsonObject }.getOrDefault(JsonObject(emptyMap()))
}
/** a setting the screens follow by themselves */
class Pref<T : Any>(private val key: String, private val d: T) : ReadWriteProperty<Any?, T> {
    private val state by lazy { mutableStateOf(read()) }
    @Suppress("UNCHECKED_CAST") private fun read(): T = when (d) {
        is Boolean -> Prefs.sp.getBoolean(key, d); is Int -> Prefs.sp.getInt(key, d); is Float -> Prefs.sp.getFloat(key, d)
        is Double -> Prefs.dbl(key, d); else -> Prefs.str(key, d as String) } as T
    override fun getValue(thisRef: Any?, property: KProperty<*>): T = state.value
    override fun setValue(thisRef: Any?, property: KProperty<*>, value: T) { state.value = value; Prefs.put(key, value) }
}
object S {
    var sprinkles by Pref("titleSprinkles", true)
    var lyricSize by Pref("lyricSize", 30)
    var lyricPink by Pref("lyricPink", false)
    var backdrop by Pref("artBackdrop", true)
    var versions by Pref("brewGroupVersions", true)
    var vinyl by Pref("brewVinyl", false)
    var look by Pref("brewLook", "brew")
    var lookAt by Pref("brewLookAt", 0.0)
    var lookSent by Pref("brewLookSentAt", 0.0)
    var sky by Pref("brewSkyAmount", "some")
    var crossfade by Pref("brewCrossfade", 0)
    var preset by Pref("brewSoundPreset", "off")
    var even by Pref("brewEvenVolume", false)
    var wifiOnly by Pref("brewWifiOnly", false)
    var lockLyrics by Pref("lockLyrics", true)
    var haptics by Pref("brewHaptics", true)
    var tidyEdges by Pref("brewTidyEdges", true)
    var phoneMusic by Pref("brewPhoneMusic", false)
    var startHidden by Pref("brewStartHidden", false)
    var startSeen by Pref("brewStartSeen", "")
    var left by Pref("brewLeft", false)
    var notifyFriends by Pref("brewNotifyFriends", true)
    var notifyNews by Pref("brewNotifyNews", true)
    var video by Pref("brewVideo", false)
    var calm by Pref("brewCalm", false)
    var crash by Pref("brewCrashReports", true)
    var news by Pref("brewNews", "")
}

// ---------------------------------------------------------------- feel
object Haptics {
    private val v: Vibrator? by lazy {
        if (Build.VERSION.SDK_INT >= 31) app.getSystemService(VibratorManager::class.java)?.defaultVibrator
        else @Suppress("DEPRECATION") app.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }
    private fun go(ms: Long, amp: Int, effect: Int) {
        if (!S.haptics) return
        runCatching { if (Build.VERSION.SDK_INT >= 29) v?.vibrate(VibrationEffect.createPredefined(effect)) else v?.vibrate(VibrationEffect.createOneShot(ms, amp)) }
    }
    fun tap() = go(12, 90, if (Build.VERSION.SDK_INT >= 29) VibrationEffect.EFFECT_CLICK else 0)
    fun tick() = go(8, 50, if (Build.VERSION.SDK_INT >= 29) VibrationEffect.EFFECT_TICK else 0)
    fun heavy() = go(18, 200, if (Build.VERSION.SDK_INT >= 29) VibrationEffect.EFFECT_HEAVY_CLICK else 0)
    fun success() = go(25, 140, if (Build.VERSION.SDK_INT >= 29) VibrationEffect.EFFECT_DOUBLE_CLICK else 0)
}

// ---------------------------------------------------------------- internet
object Net {
    var online by mutableStateOf(true)
    private val up = HashSet<Network>()
    fun start(c: Context) {
        val cm = c.getSystemService(ConnectivityManager::class.java) ?: return
        online = cm.activeNetwork != null
        runCatching {
            cm.registerNetworkCallback(NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(), object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(n: Network) { ui.post { up.add(n); online = true } }
                override fun onLost(n: Network) { ui.post { up.remove(n); online = up.isNotEmpty() } }
            })
        }
    }
    fun onWifi(): Boolean = app.getSystemService(ConnectivityManager::class.java)?.let { it.getNetworkCapabilities(it.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) } ?: false
}

class BrewError(val code: Int, message: String) : IOException(message)

object API {
    const val root = "https://cukees.com"
    private val host = root.toHttpUrl()
    /** only Brew's own cookies, kept in the app's private settings */
    object Jar : CookieJar {
        private val all = HashMap<String, Cookie>()
        init { Prefs.obj("brewCookies").forEach { (k, v) -> Cookie.parse(host, v.str)?.let { all[k] = it } } }
        @Synchronized override fun loadForRequest(url: HttpUrl): List<Cookie> = if (url.host == host.host) { val t = System.currentTimeMillis(); all.values.filter { it.expiresAt > t && it.matches(url) } } else emptyList()
        @Synchronized override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
            if (url.host != host.host || cookies.isEmpty()) return
            for (c in cookies) if (c.value.isEmpty() || c.expiresAt < System.currentTimeMillis()) all.remove(c.name) else all[c.name] = c
            save()
        }
        private fun save() = Prefs.put("brewCookies", JsonObject(all.mapValues { JsonPrimitive(it.value.toString()) }).toString())
        @Synchronized fun token(): String? = all["brew_s"]?.value
        @Synchronized fun clear() { all.clear(); save() }
        @Synchronized fun header(): String = all.values.joinToString("; ") { it.name + "=" + it.value }
    }
    val client: OkHttpClient by lazy {
        OkHttpClient.Builder().dispatcher(okhttp3.Dispatcher().apply { maxRequestsPerHost = 10 }).cookieJar(Jar).connectTimeout(15, TimeUnit.SECONDS).readTimeout(40, TimeUnit.SECONDS).writeTimeout(60, TimeUnit.SECONDS)
            .addInterceptor { c -> Demo.answer(c.request()) ?: c.proceed(c.request().newBuilder().header("User-Agent", "Brew/${BuildConfig.VERSION_NAME} (Android ${Build.VERSION.RELEASE}; ${Build.MODEL})").build()) }.build()
    }
    private val json = "application/json".toMediaType()
    fun url(path: String) = if (path.startsWith("http")) path else root + (if (path.startsWith("/")) path else "/$path")
    /** songs have a lane of their own: the library lets only a few requests run at once, and a page full of covers must never keep a song waiting */
    val songs: OkHttpClient by lazy { client.newBuilder().dispatcher(okhttp3.Dispatcher().apply { maxRequestsPerHost = 16 }).build() }
    suspend fun raw(r: Request, c: OkHttpClient = client): Response = suspendCancellableCoroutine { k ->
        val call = c.newCall(r)
        k.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) { if (k.isActive) k.resumeWithException(e) }
            override fun onResponse(call: Call, response: Response) { if (k.isActive) k.resume(response) else response.close() }
        })
    }
    private suspend fun send(r: Request): ByteArray {
        val res = raw(r)
        return kotlinx.coroutines.withContext(IO) {
            res.use {
                val b = it.body?.bytes() ?: ByteArray(0)
                if (it.isSuccessful) return@use b
                val said = runCatching { Json.parseToJsonElement(b.decodeToString()).jsonObject["error"]?.str }.getOrNull()?.takeIf { s -> s.isNotEmpty() && s.length <= 200 }
                throw BrewError(it.code, said ?: if (it.code == 401) "Please check your username and password, or sign in again." else "Brew answered with an error (${it.code}). Try again.")
            }
        }
    }
    suspend fun call(path: String, body: JsonElement? = null, method: String? = null): ByteArray {
        val b = Request.Builder().url(url(path)).cacheControl(CacheControl.FORCE_NETWORK)
        val m = method ?: if (body != null) "POST" else "GET"
        if (m != "GET") b.header("X-Brew", "1")
        b.method(m, if (m == "GET") null else (body?.toString() ?: "{}").toRequestBody(json))
        return send(b.build())
    }
    suspend fun upload(path: String, bytes: ByteArray, type: String, headers: Map<String, String> = emptyMap(), method: String = "POST"): ByteArray {
        val b = Request.Builder().url(url(path)).header("X-Brew", "1").method(method, bytes.toRequestBody(type.toMediaType()))
        headers.forEach { (k, v) -> b.header(k, v) }
        return send(b.build())
    }
    suspend fun obj(path: String, body: JsonElement? = null, method: String? = null): JsonObject = call(path, body, method).let { b -> kotlinx.coroutines.withContext(Dispatchers.Default) { b.decodeToString().parseObj() ?: throw IOException("Brew's answer couldn't be read.") } }
    suspend fun arr(path: String): JsonArray = (Json.parseToJsonElement(call(path).decodeToString()) as? JsonArray) ?: JsonArray(emptyList())
    fun enc(s: String): String = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")
    fun lyricsPath(id: String) = BrewFiles.cloudFp(id)?.let { "/api/local/lyrics/" + enc(it) } ?: "/api/lyrics/$id"
}
fun Throwable.said(): String = when (this) {
    is BrewError -> message ?: "Something went wrong."
    is java.net.UnknownHostException, is java.net.ConnectException, is java.net.SocketTimeoutException -> "No connection to cukees.com. Check your internet."
    is IOException -> message?.takeIf { it.length < 120 && !it.contains("Exception") } ?: "The connection broke off. Try again."
    else -> "Something went wrong. Try again."
}

// ---------------------------------------------------------------- small JSON help
fun String.parseObj(): JsonObject? = runCatching { Json.parseToJsonElement(this) as? JsonObject }.getOrNull()
val JsonElement?.str: String get() = (this as? JsonPrimitive)?.contentOrNull ?: ""
val JsonElement?.strOrNull: String? get() = (this as? JsonPrimitive)?.contentOrNull
val JsonElement?.num: Double get() = (this as? JsonPrimitive)?.let { it.doubleOrNull ?: if (it.booleanOrNull == true) 1.0 else 0.0 } ?: 0.0
val JsonElement?.numOrNull: Double? get() = (this as? JsonPrimitive)?.doubleOrNull
val JsonElement?.int: Int get() = num.let { if (it.isFinite()) it.toLong().coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt() else 0 }
val JsonElement?.yes: Boolean get() = (this as? JsonPrimitive)?.let { it.booleanOrNull ?: ((it.doubleOrNull ?: 0.0) > 0) } ?: false
val JsonElement?.list: List<JsonElement> get() = (this as? JsonArray) ?: emptyList()
val JsonElement?.obj: JsonObject get() = (this as? JsonObject) ?: JsonObject(emptyMap())
operator fun JsonObject?.get(k: String): JsonElement? = this?.get(k)
fun j(v: Any?): JsonElement = when (v) {
    null -> JsonNull; is JsonElement -> v; is String -> JsonPrimitive(v); is Boolean -> JsonPrimitive(v); is Number -> JsonPrimitive(v)
    is Map<*, *> -> JsonObject(v.entries.associate { it.key.toString() to j(it.value) }); is Iterable<*> -> JsonArray(v.map { j(it) }); else -> JsonPrimitive(v.toString())
}
fun jo(vararg p: Pair<String, Any?>) = JsonObject(p.associate { it.first to j(it.second) })
fun clock(s: Double): String { val t = s.coerceAtLeast(0.0).toInt(); return if (t >= 3600) "%d:%02d:%02d".format(t / 3600, t / 60 % 60, t % 60) else "%d:%02d".format(t / 60, t % 60) }
fun size(n: Long): String = when { n >= 1L shl 30 -> "%.1f GB".format(n / 1073741824.0); n >= 1L shl 20 -> "%d MB".format(n shr 20); else -> "%d KB".format((n shr 10).coerceAtLeast(if (n > 0) 1 else 0)) }
fun count(n: Int, one: String, many: String = one + "s") = "%,d %s".format(n, if (n == 1) one else many)
fun go(block: suspend CoroutineScope.() -> Unit) = main.launch(block = block)
