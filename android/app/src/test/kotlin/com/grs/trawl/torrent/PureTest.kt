package com.grs.trawl.torrent

import com.grs.trawl.channel.DlType
import com.grs.trawl.channel.Rows
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.State
import com.grs.trawl.engine.Event
import com.grs.trawl.engine.StateMachine
import com.grs.trawl.system.Policy
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val HEX = "0123456789abcdef0123456789abcdef01234567"

class PureTest {
    @After fun tearDown() {
        TorrentStates.sharing.clear()
        TorrentStates.live.clear()
    }

    private fun hash(text: String) = (parseSource(text) as? Source.Magnet)?.hash

    @Test fun `a proxy that carries no UDP switches off everything that would go around it`() {
        val s = com.grs.trawl.engine.TestSettings()
        s.set("net.proxy.enabled", false)
        assertNull(torrentProxy(s))
        s.set("net.proxy.enabled", true); s.set("net.proxy.host", "10.0.0.1"); s.set("net.proxy.port", 8080); s.set("net.proxy.type", "http")
        val ways = listOf("dht", "lsd", "pex", "upnp", "natpmp", "utp")
        val http = torrentProxy(s)!!
        assertEquals(listOf("pex"), ways.filter(http::allows))
        assertFalse(http.reaches("UDP://tracker.example:80"))
        assertTrue(http.reaches("https://tracker.example/announce"))
        s.set("net.proxy.type", "socks5")
        val socks = torrentProxy(s)!!
        assertEquals(listOf("dht", "pex", "utp"), ways.filter(socks::allows))
        assertTrue(socks.reaches("udp://tracker.example:80"))
    }

    @Test fun `magnet links and info hashes, hex and base32`() {
        assertEquals(HEX, hash("magnet:?xt=urn:btih:${HEX.uppercase()}&dn=a"))
        assertEquals(HEX, hash(HEX))
        // The same twenty bytes in base32.
        assertEquals(HEX, hash("AERUKZ4JVPG66AJDIVTYTK6N54ASGRLH"))
        assertEquals(HEX, hash("magnet:?dn=a&xt=urn:btmh:1220aa&xt=urn:btih:$HEX"))
        for (bad in listOf("magnet:?dn=a", "magnet:?xt=urn:btih:123", "file:///data/x.torrent", "hello", "", "trawl-torrent:../x")) assertNull(bad, parseSource(bad))
        assertTrue(parseSource("https://h/a.torrent") is Source.Web)
        assertTrue(parseSource("content://a/1") is Source.Content)
        assertEquals(HEX, (parseSource("trawl-torrent:$HEX") as Source.Stored).hash)
    }

    @Test fun `magnet parts, and building one`() {
        val m = magnetOf(HEX, "A & b", listOf("udp://t.example:80/a", "http://u.example/announce"))
        assertEquals("A & b", magnetName(m))
        assertEquals(listOf("udp://t.example:80/a", "http://u.example/announce"), magnetTrackers(m))
        assertEquals(listOf("127.0.0.1" to 6881, "::1" to 2), magnetPeers("magnet:?x.pe=127.0.0.1:6881&x.pe=[::1]:2&x.pe=bad"))
        assertEquals(listOf("udp://a/x", "https://b"), trackerLines("udp://a/x\nhttps://b  udp://a/x\nftp://c junk"))
    }

    @Test fun `paths stay inside the torrent's folder`() {
        assertEquals(listOf("Set", "Disc 1", "a_b.bin"), safePath("Set/Disc 1/a:b.bin"))
        assertEquals(listOf("a", "b"), safePath("a//./b"))
        for (bad in listOf("../x", "a/../../x", "a/..", "/etc/passwd", "\\x", "", ".")) assertNull(bad, safePath(bad))
    }

    @Test fun `the first sharing limit reached wins and zero is no limit`() {
        val l = Limits(true, 1.0, 120, false)
        assertFalse(l.reached(99, 100, 0))
        assertTrue(l.reached(100, 100, 0))
        assertTrue(l.reached(0, 100, 120 * 60_000))
        assertFalse(Limits(true, 0.0, 0, false).reached(1000, 100, Long.MAX_VALUE))
        assertTrue(Limits(false, 0.0, 0, false).reached(0, 100, 0))
    }

    @Test fun `at most so many share, oldest first, and only those allowed`() {
        assertEquals(listOf(1, 3), pickSeeds(listOf(3, 2, 1, 4), 2, { it.toLong() }) { it != 2 })
        assertEquals(emptyList<Int>(), pickSeeds(listOf(1), 0, { 0 }) { true })
    }

    @Test fun `pieces squeeze into at most 48 cells`() {
        assertArrayEquals(byteArrayOf(100, 0, 100), cells(3) { it != 1 })
        val many = cells(480) { it < 245 }
        assertEquals(48, many.size)
        assertEquals(100, many[23].toInt())
        assertEquals(50, many[24].toInt())
        assertEquals(0, many[25].toInt())
        assertEquals(0, cells(0) { true }.size)
    }

    @Test fun `web seeds, one or a list, with a slash when there are several files`() {
        fun seeds(s: String) = Bencode.webSeeds(s.toByteArray())
        assertEquals(listOf("http://a/f"), seeds("d4:infod4:name1:ae8:url-list10:http://a/fe"))
        assertEquals(listOf("http://a/f/", "https://b/"), seeds("d4:infod5:filesle4:name1:ae8:url-listl10:http://a/f10:https://b/7:ftp://xee"))
        assertEquals(emptyList<String>(), seeds("d4:infod4:name1:aee"))
    }

    @Test fun `bencode gives the raw info, trackers, and refuses what is not bencode`() {
        val info = "d6:lengthi5e4:name1:a12:piece lengthi16384e6:pieces0:e".toByteArray()
        val file = Bencode.torrentFile(info, listOf("udp://a/1", "http://b/2"))
        assertArrayEquals(info, Bencode.parse(file)!!.second)
        assertEquals(listOf("udp://a/1", "http://b/2"), Bencode.trackers(file))
        assertNull(Bencode.parse(Bencode.torrentFile(info, emptyList()))!!.first["announce"])
        for (bad in listOf("", "hello", "d4:info", "i5e", "d1:a99999999999999:e", "l".repeat(100_000))) assertNull(bad.take(10), Bencode.parse(bad.toByteArray()))
    }

    @Test fun `block list lines in dat and p2p form`() {
        fun range(line: String) = blockedRange(line)?.let { it.first.hostAddress to it.second.hostAddress }
        assertEquals("1.2.3.0" to "1.2.3.255", range("001.002.003.000 - 001.002.003.255 , 000 , Bad people"))
        assertNull(range("001.002.003.000 - 001.002.003.255 , 200 , Allowed"))
        assertEquals("4.5.6.7" to "4.5.6.8", range("Some: name:4.5.6.7-4.5.6.8"))
        for (none in listOf("# comment", "", "name:evil.example-host.example", "junk")) assertNull(none, range(none))
    }

    @Test fun `a check moves a torrent row to Verifying and back`() {
        assertTrue(StateMachine.canGo(State.PROBING, State.VERIFYING))
        assertTrue(StateMachine.canGo(State.DOWNLOADING, State.VERIFYING))
        assertTrue(StateMachine.canGo(State.VERIFYING, State.DOWNLOADING))
        assertEquals(State.MERGING, StateMachine.next(State.VERIFYING, Event.VerifyOk, State.MERGING))
    }

    private fun row(state: State, type: DownloadType = DownloadType.TORRENT) =
        Download(id = 7, type = type, state = state, url = "magnet:?xt=urn:btih:$HEX", folderUri = "f", finalName = "n", tempName = "n", queuedAt = 0, addedAt = 0)

    @Test fun `a sharing row keeps the process, and every torrent row says what it does`() {
        assertFalse(Policy.wants(row(State.COMPLETED)))
        TorrentStates.sharing[7] = true
        assertTrue(Policy.wants(row(State.COMPLETED)))
        assertFalse(Policy.downloading(row(State.COMPLETED)))
        assertFalse(Policy.wants(row(State.PAUSED)))

        assertEquals(DlType.TORRENT, Rows.row(row(State.PROBING), null, null).type)
        assertTrue(Rows.row(row(State.PROBING), null, null).torrent!!.gettingInfo)
        assertNull(Rows.row(row(State.PROBING, DownloadType.HTTP), null, null).torrent)
    }
}
