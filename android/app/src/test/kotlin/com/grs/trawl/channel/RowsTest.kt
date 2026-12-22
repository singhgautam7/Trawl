package com.grs.trawl.channel

import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.LiveParts
import com.grs.trawl.engine.Slice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RowsTest {
    private fun d(id: Long, state: State, sub: String? = null, args: String? = null) = Download(
        id = id, url = "https://example.org/f$id.zip", folderUri = "media:x", finalName = "f$id.zip", tempName = "t",
        state = state, subState = sub, errorArgs = args, kind = "compressed", queuedAt = id, addedAt = id,
        totalSize = 1000, downloadedBytes = 250,
    )

    @Test fun runningRowTakesLiveNumbersAndAStoppedOneDoesNot() {
        val live = Live(1, 500, 100, 5, 500)
        val running = Rows.row(d(1, State.DOWNLOADING), live, null)
        assertEquals(listOf(500L, 100L, 500L, 5L), listOf(running.doneBytes, running.speed, running.percent, running.etaSec))
        assertEquals("example.org", running.host)
        assertEquals(FileKind.COMPRESSED, running.kind)
        val paused = Rows.row(d(1, State.PAUSED), live, null)
        assertEquals(listOf(250L, 0L, 250L, -1L), listOf(paused.doneBytes, paused.speed, paused.percent, paused.etaSec))
    }

    @Test fun onlyARunningOrPausedRowShowsItsFinishedRanges() {
        LiveParts.put(1, 1000, listOf(Slice(0, 0, 499, 500, true), Slice(1, 500, 999, 600, false)))
        for (s in State.entries.filter { it != State.REMOVED }) {
            val fill = Rows.row(d(1, s), null, null).fill?.toList()
            assertEquals(s.name, if (s == State.DOWNLOADING || s == State.PAUSED) listOf(0, 6000) else null, fill)
        }
        LiveParts.forget(1)
        assertNull(Rows.row(d(1, State.PAUSED), null, null).fill)
    }

    @Test fun errorsAndWaitReasons() {
        val failed = Rows.row(d(1, State.NEEDS_ACTION, "STORAGE_FULL", """{"need":"5","errorId":"E-03"}"""), null, null)
        assertEquals("E-03", failed.errorId)
        assertEquals(mapOf("need" to "5"), failed.errorArgs)
        val saver = Rows.row(d(2, State.WAITING_NETWORK, "POLICY", """{"why":"saver"}"""), null, null)
        assertEquals("saver", saver.waitReason)
        assertNull(saver.errorId)
        assertNull(saver.errorArgs)
        assertEquals("wifi", Rows.row(d(3, State.WAITING_NETWORK, "WIFI_ONLY"), null, null).waitReason)
        assertEquals("E-60", Rows.row(d(4, State.PAUSED, "E-60"), null, null).errorId)
    }

    @Test fun tabsCountsAndQueuePlaces() {
        val all = listOf(d(1, State.DOWNLOADING), d(2, State.QUEUED), d(3, State.QUEUED).copy(priority = 1), d(4, State.FAILED), d(5, State.COMPLETED))
        val counts = Rows.counts(all, 7, setOf(5L)).byTab
        assertEquals(5L, counts[ListTab.ALL])
        assertEquals(1L, counts[ListTab.DOWNLOADING])
        assertEquals(2L, counts[ListTab.QUEUED])
        assertEquals(1L, counts[ListTab.FAILED])
        assertEquals(1L, counts[ListTab.MISSING])
        assertEquals(mapOf(3L to 1, 2L to 2), Rows.queuePositions(all))
        val q = DlQuery(ListTab.QUEUED, SortBy.NEWEST, emptyList(), false, "F")
        assertEquals(listOf(3L, 2L), Rows.list(all, q, emptySet()).map { it.id })
    }
}
