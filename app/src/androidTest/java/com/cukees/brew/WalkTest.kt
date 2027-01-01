package com.cukees.brew

import android.content.Intent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.*
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import java.io.File

/** Walks through the whole app like a person would, checks that things really happen, and takes a picture of every screen. */
@RunWith(AndroidJUnit4::class) class WalkTest {
    private val ins = InstrumentationRegistry.getInstrumentation(); private val d = UiDevice.getInstance(ins); private val out = File(ins.targetContext.getExternalFilesDir(null), "shots").also { it.mkdirs() }; private var n = 0; private val kind = InstrumentationRegistry.getArguments().getString("who") ?: "own"; private val trouble = ArrayList<String>()
    private fun shot(name: String, wait: Long = 900) { Thread.sleep(wait); d.takeScreenshot(File(out, "%s-%02d-%s.png".format(kind, ++n, name))) }
    private fun go(where: String) { ins.targetContext.startActivity(Intent(Intent.ACTION_MAIN).setClassName(ins.targetContext, "com.cukees.brew.MainActivity").putExtra("demo", kind).putExtra("go", where).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)); Thread.sleep(700) }
    private fun <T> main(f: () -> T): T { var r: T? = null; ins.runOnMainSync { r = f() }; @Suppress("UNCHECKED_CAST") return r as T }
    private fun until(what: String, ms: Long = 15000, f: () -> Boolean) { val end = System.currentTimeMillis() + ms; while (System.currentTimeMillis() < end) { if (main(f)) return; Thread.sleep(150) }; trouble.add(what + " [" + main { "in=${P.signedIn} songs=${P.songs.size} likes=${P.likes.size} playing=${P.playing} loaded=${P.loaded} at=${P.seconds} queue=${P.queue.size}/${P.index} now=${P.current?.title} msg=${P.message} work=${MyMusic.working} ${MyMusic.importing} err=${P.exo.playerError} state=${P.exo.playbackState} buffered=${P.exo.totalBufferedDuration} unstuck=${P.unstuck}" } + "]"); shot("TROUBLE") }
    private fun tap(s: BySelector, what: String = s.toString()): Boolean { val o = d.wait(Until.findObject(s), 6000); if (o == null) { trouble.add("not found: $what"); shot("MISSING"); return false }; runCatching { o.click() }.onFailure { d.findObject(s)?.click() }; Thread.sleep(500); return true }
    private fun step(name: String, f: () -> Unit) { try { f() } catch (e: Throwable) { trouble.add("$name: $e"); shot("FAILED-$name") } }

    @Test fun walk() {
        d.wakeUp(); d.pressHome(); go("Home"); until("signed in", 200000) { P.signedIn && P.songs.size == 12 && P.likes.size >= 4 }; Thread.sleep(1500); shot("home"); d.swipe(d.displayWidth / 2, d.displayHeight * 3 / 4, d.displayWidth / 2, d.displayHeight / 4, 25); shot("home-down")
        step("library") { go("Library"); shot("library"); for (c in listOf("Albums", "Artists", "Songs", "Charts")) { main { Nav.category = c }; shot("library-$c") } }
        step("album") { val a = main { P.catalog.albums.first { it.tracks.size == 3 }.id }; go("card:$a"); shot("album"); main { Nav.open("artist:" + Song.key("June Park")) }; shot("artist"); main { Nav.open("liked") }; shot("liked") }
        if (kind == "owner") step("from the computer") { go("Home"); until("offer") { Handoff.now != null }; shot("handoff"); main { Handoff.take() }; until("goes on here") { P.playing && P.current?.id == "s4" && P.seconds >= 12 } }
        step("play") { go("close"); main { P.begin(P.songs.filter { it.hasLyrics && it.title.startsWith("Paper") } + P.songs.filter { !it.title.startsWith("Paper") }, 0, "Test") }; until("plays") { P.playing && P.seconds > 1.5 }; main { P.playerOpen = true }; shot("player", 1600); tap(By.desc("Pause").clickable(true)); until("pauses") { !P.playing }; tap(By.desc("Play").clickable(true)); until("goes on") { P.playing }; main { Nav.lyrics++ }; shot("lyrics", 2500); main { P.seek(8.0) }; shot("lyrics-later", 1500)
            val t = main { P.current!!.id }; main { P.next() }; until("next song") { P.current?.id != t && P.seconds > 0.5 }; main { P.seek(P.duration - 3) }; val u = main { P.current!!.id }; until("goes on by itself", 12000) { P.current?.id != u && P.playing }; shot("player-next"); main { S.crossfade = 2; P.reloadUpcoming(); P.seek(P.duration - 5) }; val v = main { P.current!!.id }; until("crossfade", 12000) { P.current?.id != v && P.playing }; main { S.crossfade = 0; P.reloadUpcoming() } }
        step("like") { val s = main { P.songs.last { it.id !in P.likes } }; main { P.like(s) }; until("like") { s.id in P.likes }; main { P.like(s) }; until("unlike") { s.id !in P.likes } }
        step("queue") { main { P.playNext(P.songs[5]) }; main { assertEquals(P.songs[5].id, P.queue[P.index + 1].id) }; main { P.playerOpen = true }; if (tap(By.desc("Queue"))) { d.wait(Until.findObject(By.desc("Clear")), 6000); shot("queue", 2500) } }
        step("menus") { main { P.playerOpen = false }; Thread.sleep(1500); main { P.sheet = Sheet.SongMenu(P.songs[0]) }; shot("song-menu", 1300); main { P.sheet = Sheet.AddTo(listOf(P.songs[0].id)) }; shot("add-to", 1300); main { P.sheet = Sheet.LyricCard(P.songs.first { it.hasLyrics }) }; shot("lyric-card", 1600); main { P.sheet = null } }
        step("playlist") { val k = main { P.mixes.size }; main { P.sheet = Sheet.NewList() }; d.wait(Until.findObject(By.res("list-name")), 5000)?.text = "Made by a test"; Thread.sleep(1500); tap(By.res("list-save")); until("new playlist") { P.mixes.size == k + 1 && P.sheet == null }; shot("playlist"); main { Nav.full("Order", OrderJob("Order", P.songs.take(6).map { Triple(it.id, it.title, it) }) {}) }; shot("order") }
        step("search") { go("close"); go("Search"); shot("search"); main { Nav.query = "papr lantrns" }; shot("search-typo", 1500); main { Nav.query = "" } }
        step("friends") { go("Friends"); until("friends") { Friends.data != null }; shot("friends", 1500); repeat(2) { d.swipe(d.displayWidth / 2, d.displayHeight * 3 / 4, d.displayWidth / 2, d.displayHeight / 5, 25); shot("friends-down") }; go("sheet:pancake"); shot("profile", 1800); go("full:ProfileEdit"); shot("profile-edit", 1500); repeat(2) { d.swipe(d.displayWidth / 2, d.displayHeight * 3 / 4, d.displayWidth / 2, d.displayHeight / 5, 25); shot("profile-edit-down") }; if (kind != "own") { go("full:Badges"); shot("badges", 1500) }; go("close") }
        step("settings") { go("Settings"); shot("settings", 1300); repeat(7) { d.swipe(d.displayWidth / 2, d.displayHeight * 4 / 5, d.displayWidth / 2, d.displayHeight / 6, 25); shot("settings-down", 700) } }
        step("pages") { for (x in listOf("Recap", "Calendar", "Smart", "ImportList", "Computer", "Update", "Clock", "Trash") + if (kind == "own") listOf("Check") else emptyList()) { go("full:$x"); shot("page-$x", 1500); go("close") }; go("sheet:news"); shot("welcome", 1500); go("close") }
        step("guess") { go("full:Guess"); if (kind == "own") { tap(By.res("guess-start")); shot("guess", 1500); d.wait(Until.findObjects(By.res("guess-option")), 5000)?.firstOrNull()?.click(); shot("guess-answer", 1200) } else shot("guess"); go("close") }
        step("game") { go("game"); d.wait(Until.hasObject(By.res("game-play")), 20000); shot("game-start"); tap(By.res("game-play")); until("game runs", 15000) { P.playing && P.seconds > 2 }; val w = d.displayWidth; for (i in 0 until 46) { d.click(w / 8 + w / 4 * (i % 4), d.displayHeight * 4 / 5); if (i == 20) d.takeScreenshot(File(out, "$kind-game-playing.png")) }; tap(By.desc("Pause")); shot("game-pause"); go("close") }
        if (kind == "own") step("fix lyrics") { val s = main { P.songs.first { it.hasLyrics } }; main { P.sheet = Sheet.FixLyrics(s, 0) }; shot("fix-lyrics", 2500); main { P.sheet = Sheet.Edit(s) }; shot("edit-song", 1500); go("close"); val x = main { MyMusic.lyrics(s.id) }; assertNotNull(x); kotlinx.coroutines.runBlocking { val m = LyricFix.model(x)!!; val y = LyricFix.line(m, 0, "Paper boats over the harbour")!!; assertTrue(y["lines"].list[0].obj["text"].str.contains("boats")) } }
        if (kind == "own") step("trash") { val s = main { P.songs.last() }; main { P.removeOwn(setOf(s.id)) }; until("removed") { P.songs.none { it.id == s.id } && MyMusic.saved.trash.size == 1 }; main { MyMusic.bring(MyMusic.saved.trash[0]); P.applyOwn() }; until("back") { P.songs.size == 12 }; assertTrue(main { MyMusic.file(P.songs.first { it.title == s.title }.id) != null }) }
        step("looks") { for (l in Look.entries) { go("look:" + l.name); go("Home"); shot("look-" + l.name, 700) }; go("look:brew") }
        step("lock") { main { P.resume() }; d.executeShellCommand("cmd statusbar expand-notifications"); shot("notification", 2500); d.executeShellCommand("cmd statusbar collapse"); Thread.sleep(900) }
        step("turn") { go("close"); main { P.playerOpen = true }; d.setOrientationLandscape(); shot("player-landscape", 2000); d.setOrientationNatural(); main { P.playerOpen = false } }
        step("sign out") { main { P.signOut() }; until("signed out") { !P.signedIn && P.songs.isEmpty() }; shot("signed-out") }
        File(out, "$kind-result.txt").writeText(if (trouble.isEmpty()) "all fine" else trouble.joinToString("\n")); assertTrue(trouble.joinToString("\n"), trouble.isEmpty())
    }

    /** live sound: two ends on this phone; the host's end sends the song that plays, never the microphone */
    /** the blend into the next song, eleven times in a row */
    @Test fun fade() { d.wakeUp(); go("Home"); until("signed in", 200000) { P.songs.size == 12 && P.likes.size >= 4 }; main { S.crossfade = 2; P.begin(P.songs, 0, "Test") }; until("plays") { P.playing && P.seconds > 1 }
        val log = StringBuilder(); repeat(11) { n -> until("plays $n") { P.playing && P.seconds > 2.5 }; Thread.sleep(1500); val v = main { P.seek(P.duration - 5); P.current!!.id }; val from = System.currentTimeMillis(); until("fade $n", 15000) { P.current?.id != v && P.playing }; if (main { P.index } != n + 1) trouble.add("fade $n went to ${main { P.index }}"); log.append("$n ${System.currentTimeMillis() - from} ms, unstuck ${main { P.unstuck }}\n") }
        main { S.crossfade = 0; P.reloadUpcoming() }; File(out, "$kind-fade.txt").writeText("$trouble\n$log"); assertTrue(trouble.joinToString("\n"), trouble.isEmpty()) }
    @Test fun live() { if (kind != "own") return; d.wakeUp(); go("Home"); until("signed in", 200000) { P.songs.size == 12 && P.likes.size >= 4 }; main { P.begin(P.songs.filter { it.hasLyrics }, 0, "Test") }; until("sound for live") { P.playing && P.seconds > 1 }; main { Tap.clear(); Tap.live = true }
        val said = StringBuilder(); var heard = 0.0
        kotlinx.coroutines.runBlocking(kotlinx.coroutines.Dispatchers.Main) { var sa = ""; var sb = ""; val a = Rtc.connect("demo") { sa += "$it " }!!; val b = Rtc.connect("demo") { sb += "$it " }!!
            suspend fun gathered(c: org.webrtc.PeerConnection): org.webrtc.SessionDescription { var n = 0; while (c.iceGatheringState() != org.webrtc.PeerConnection.IceGatheringState.COMPLETE && n++ < 60) kotlinx.coroutines.delay(100); return c.localDescription }
            Rtc.track(a); Rtc.local(a, true); Rtc.remote(b, org.webrtc.SessionDescription.Type.OFFER, gathered(a).description); Rtc.local(b, false); Rtc.remote(a, org.webrtc.SessionDescription.Type.ANSWER, gathered(b).description); kotlinx.coroutines.delay(12000)
            suspend fun stats(c: org.webrtc.PeerConnection) = kotlinx.coroutines.CompletableDeferred<org.webrtc.RTCStatsReport>().also { e -> c.getStats { e.complete(it) } }.await().statsMap.values.filter { it.type in listOf("inbound-rtp", "outbound-rtp", "media-source") }
            val x = stats(a) + stats(b); heard = x.filter { it.type == "inbound-rtp" }.maxOfOrNull { (it.members["totalAudioEnergy"] as? Double) ?: 0.0 } ?: -1.0; said.append("host: $sa\nfriend: $sb\n"); x.forEach { said.append("$it\n") }; Tap.live = false; a.dispose(); b.dispose() }
        File(out, "$kind-live.txt").writeText("energy $heard\n$said"); assertTrue("live sound: energy $heard $said", heard > 0.001) }
}
