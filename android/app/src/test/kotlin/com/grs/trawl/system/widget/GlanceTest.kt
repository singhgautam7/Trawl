package com.grs.trawl.system.widget

import com.grs.trawl.data.State
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.newDownload
import org.junit.Assert.*
import org.junit.Test

class GlanceTest {
    private fun row(id: Long, state: State, total: Long = 1000) =
        newDownload("https://h.example/f$id.iso?token=secret", "f$id.iso").copy(id = id, state = state, totalSize = total, downloadedBytes = 100)

    @Test fun `splits rows into running, waiting and paused, preferring live numbers`() {
        val rows = listOf(row(1, State.DOWNLOADING), row(2, State.QUEUED), row(3, State.PAUSED), row(4, State.COMPLETED), row(5, State.VERIFYING))
        val g = Glance.of(rows, mapOf(1L to Live(1, 630, 8808038, 240, 630)))
        assertEquals(listOf(1L, 5L), g.running.map { it.id })
        assertEquals(listOf(2L), g.waiting)
        assertEquals(listOf(3L), g.paused)
        assertEquals("63%", g.running[0].percent)
        assertEquals("4 min left", g.running[0].line)
        assertEquals("Checking the file", g.running[1].line)
        assertEquals("8.4 MB/s", g.speed)
        assertTrue(g.busy)
    }

    @Test fun `says what is there when nothing runs`() {
        assertEquals("Nothing running", Glance.of(listOf(row(1, State.COMPLETED)), emptyMap()).idleTitle)
        assertEquals("2 paused", Glance.of(listOf(row(1, State.PAUSED), row(2, State.PAUSED)), emptyMap()).idleTitle)
        assertEquals("1 waiting", Glance.of(listOf(row(1, State.QUEUED), row(2, State.PAUSED)), emptyMap()).idleTitle)
        assertEquals("100 B", Glance.of(listOf(row(1, State.DOWNLOADING, total = -1)), emptyMap()).running[0].percent)
    }
}
