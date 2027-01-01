package com.cukees.brew

import org.junit.Assert.*
import org.junit.Test

class PlainTest {
    private fun song(id: String, t: String, a: String, al: String? = null, y: String? = null, d: Double? = 100.0, added: Double? = 1.0) = Song(id, m = Meta(title = t, artist = a, album = al, year = y, duration = d), addedAt = added)
    @Test fun names() { assertEquals(listOf("Mira Vale", "Otto Lind"), Song.all("Mira Vale & Otto Lind")); assertEquals(listOf("Simon & Garfunkel"), Song.all("Simon & Garfunkel")); assertEquals("honeycomb", Song.key(Song.baseTitle("Honeycomb (v1)"))) }
    @Test fun fingerprint() { assertEquals(BrewFiles.fingerprint("Night Tram", "Otto Lind"), BrewFiles.fingerprint("night tram ", "OTTO LIND")); assertTrue(Regex("^t:[0-9a-f]{16}$").matches(BrewFiles.fingerprint("a", "b"))) }
    @Test fun lists() { val r = ListText.parse("#EXTM3U\n#EXTINF:200,Mira Vale - Paper Lanterns\nC:\\x\\y.mp3\n03. Otto Lind - Night Tram\n"); assertEquals(listOf(ListText.Row("Paper Lanterns", "Mira Vale"), ListText.Row("Night Tram", "Otto Lind")), r)
        val c = ListText.parse("\"Track Name\",\"Artist Name(s)\"\n\"Slow, River\",\"Mira Vale\"\n"); assertEquals(0, ListText.parse("").size); assertEquals("Slow, River", ListText.parse("Title,Artist\n\"Slow, River\",Mira Vale\n").single().title); assertNotNull(c)
        val m = ListText.match(r + ListText.Row("Nope", "Nobody"), listOf(song("1", "Night Tram", "Otto Lind"), song("2", "Paper Lanterns (v2)", "Mira Vale"))); assertEquals(listOf("2", "1"), m.first); assertEquals(1, m.second.size) }
    @Test fun rules() { val s = listOf(song("1", "A", "Ye", y = "2021"), song("2", "B", "Kanye West", y = "2009"), song("3", "C", "Lumi", y = "2022")); fun f(l: SmartList) = l.fill(s, 1e12) { SmartList.Facts(if (it.id == "3") 9 else 0, if (it.id == "3") 1e12 - 1000 else 0.0, it.id == "1") }.map { it.id }.sorted()
        assertEquals(listOf("1"), f(SmartList(rules = listOf(Rule("artist", "ye"))))); assertEquals(listOf("2"), f(SmartList(rules = listOf(Rule("artist", "kanye"))))); assertEquals(listOf("1", "3"), f(SmartList(rules = listOf(Rule("since", n = 2020))))); assertEquals(listOf("3"), f(SmartList(rules = listOf(Rule("lately", n = 7))))); assertEquals(listOf("1", "3"), f(SmartList(every = false, rules = listOf(Rule("liked"), Rule("played", n = 5))))); assertEquals(0, f(SmartList()).size) }
    @Test fun charts() { val now = System.currentTimeMillis().toDouble(); val l = ChartLog(listOf(ChartLog.Row("1", 5, listOf(now, now - 1000)), ChartLog.Row("2", 1, listOf(now - 40 * 86_400_000.0)))); val look = listOf(song("1", "A", "X", "Al"), song("2", "B", "Y")).associateBy { it.id }; val all = Charts.make(l, "all", look, null) { null }; assertEquals(6, all.plays); assertEquals("A", all.songs[0].name); assertEquals(2, Charts.make(l, "30", look, null) { null }.plays); val d = Days.of(l); assertTrue(d.isNotEmpty()) }
    @Test fun twins() { fun i(id: String, d: Double, al: String = "") = Item(id, id, id, "A", "B", al, d, fp = "t:1")
        assertEquals(1, Checkup.twins(listOf(i("1", 100.0), i("2", 100.5), i("3", 120.0), i("4", 100.0, "Live"))).size) }
    @Test fun files() { assertEquals("Song.mp3", Receiver.clean("../../Song.mp3")); assertNull(Receiver.clean("x.exe")); assertNull(Receiver.clean(".mp3")?.takeIf { it.startsWith(".") }) }
    @Test fun sort() { assertTrue(natural("Track 2", "Track 10") < 0) }
}
