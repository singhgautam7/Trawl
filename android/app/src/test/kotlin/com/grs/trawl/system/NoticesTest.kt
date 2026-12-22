package com.grs.trawl.system

import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.TestSettings
import com.grs.trawl.engine.newDownload
import org.junit.Assert.*
import org.junit.Test

class NoticesTest {
    private val s = TestSettings()
    private fun row(state: State, id: Long = 1, sub: String? = null, args: String? = null, name: String = "ubuntu.iso") =
        newDownload("https://h.example/$name?token=secret", name).copy(id = id, state = state, subState = sub, errorArgs = args, totalSize = 1000L * 1024 * 1024)

    private fun acts(n: Notice?) = n!!.buttons.map { it.act }

    @Test fun `progress shows percent, speed and time left`() {
        val d = row(State.DOWNLOADING)
        val n = Notices.progress(d, Live(1, d.totalSize * 63 / 100, 8808038, 240, 630), s)
        assertEquals("63% · 8.4 MB/s · 4 min left", n.text)
        assertEquals(630, n.permille)
        assertEquals(listOf(Act.PAUSE, Act.CANCEL), acts(n))
        assertEquals("Checking the file", Notices.progress(row(State.VERIFYING), null, s).text)
        assertEquals("Putting the file in place", Notices.progress(row(State.MERGING), null, s).text)
    }

    @Test fun `the summary counts, and follows nt detail and nt actions`() {
        val rows = listOf(row(State.DOWNLOADING), row(State.QUEUED, 2), row(State.FAILED, 3), row(State.COMPLETED, 4))
        val live = mapOf(1L to Live(1, 0, 10L * 1024 * 1024, 1, 0))
        val n = Notices.summary(rows, live, s)
        assertEquals("1 downloading, 10 MB/s", n.title)
        assertEquals("1 queued, 1 needs a fix, 1 finished", n.text)
        assertEquals(listOf(Act.PAUSE_ALL, Act.STOP_ALL), acts(n))
        s.set("nt.detail", false)
        s.set("nt.actions", false)
        val bare = Notices.summary(rows, live, s)
        assertEquals("", bare.text)
        assertEquals(emptyList<Act>(), acts(bare))
        assertEquals(emptyList<Act>(), acts(Notices.progress(rows[0], null, s)))
    }

    @Test fun `paused from a notification offers the way back`() {
        val rows = listOf(row(State.PAUSED), row(State.PAUSED, 2))
        val one = Notices.paused(rows, false, s).single()
        assertEquals("2 paused", one.title)
        assertEquals(listOf(1L, 2L), one.buttons.first { it.act == Act.RESUME_ALL }.ids)
        assertEquals(listOf(Act.RESUME, Act.CANCEL), acts(Notices.paused(rows, true, s)[0]))
    }

    @Test fun `results per state`() {
        val done = Notices.result(row(State.COMPLETED), s)!!
        assertEquals("Finished: ubuntu.iso", done.title)
        assertEquals("1000 MB", done.text)
        assertEquals(listOf(Act.OPEN_FILE, Act.SHARE), acts(done))

        val failed = Notices.result(row(State.FAILED, args = """{"errorId":"E-25"}""", sub = "E-25"), s)!!
        assertEquals("The server says this file isn't there any more.", failed.text)
        assertEquals(listOf(Act.FIX, Act.RETRY), acts(failed))
        assertEquals("fix", failed.open)

        val stuck = Notices.result(row(State.NEEDS_ACTION, sub = "LINK_EXPIRED", args = """{"errorId":"E-05"}"""), s)!!
        assertEquals(listOf(Act.FIX), acts(stuck))
        val ask = Notices.result(row(State.NEEDS_ACTION, sub = "MOBILE_ASK", args = """{"errorId":"E-47","size":"2097152"}"""), s)!!
        assertEquals("This file is 2 MB. Download it on mobile data?", ask.text)

        val wifi = Notices.result(row(State.WAITING_NETWORK, sub = "WIFI_ONLY"), s)!!
        assertEquals("Waiting for Wi-Fi", wifi.title)
        assertEquals(listOf(Act.MOBILE_ONCE), acts(wifi))
        assertNull(Notices.result(row(State.WAITING_NETWORK, sub = "OFFLINE"), s))
        assertNull(Notices.result(row(State.PAUSED), s))
    }

    @Test fun `nt settings silence results`() {
        s.set("nt.clearFinished", "now")
        assertNull(Notices.result(row(State.COMPLETED), s))
        s.set("nt.allDone", false)
        assertNull(Notices.allDone(6, 10, s))
        s.set("nt.enabled", false)
        assertNull(Notices.result(row(State.FAILED, sub = "E-25"), s))
    }

    @Test fun `all done needs more than one file`() {
        assertNull(Notices.allDone(1, 10, s))
        assertEquals("6 downloads finished, 1.9 GB", Notices.allDone(6, 2040109466, s)!!.text)
    }

    @Test fun `battery and a full disk get one notice for all`() {
        val held = listOf(row(State.WAITING_NETWORK, sub = "POLICY", args = """{"why":"battery"}"""), row(State.WAITING_NETWORK, 2, "POLICY", """{"why":"saver"}"""))
        assertEquals(listOf(1L, 2L), Notices.battery(held, s)!!.buttons.single().ids)
        assertEquals("2 downloads paused.", Notices.noSpace(listOf(row(State.NEEDS_ACTION, sub = "STORAGE_FULL"), row(State.NEEDS_ACTION, 2, "STORAGE_FULL")), s)!!.text)
        assertNull(Notices.battery(emptyList(), s))
    }

    @Test fun `no notification carries a link`() {
        val url = "https://h.example/get?token=secret"
        val d = row(State.FAILED, args = """{"errorId":"E-36","clean name":"$url"}""", name = url)
        for (n in listOf(Notices.progress(d.copy(state = State.DOWNLOADING), null, s), Notices.result(d, s)!!)) {
            assertFalse(n.title + n.text, "secret" in n.title + n.text)
        }
    }
}
