package com.grs.trawl.system

import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.TestSettings
import com.grs.trawl.engine.newDownload
import com.grs.trawl.torrent.TorrentStates
import java.time.ZoneOffset
import java.time.ZonedDateTime
import org.junit.Assert.*
import org.junit.Test

class PolicyTest {
    private fun row(state: State, id: Long = 1) = newDownload("http://h/f").copy(id = id, state = state)

    @Test fun `jobs from Android 14 until one is refused`() {
        assertFalse(Policy.useJobs(33, false))
        assertTrue(Policy.useJobs(34, false))
        assertFalse(Policy.useJobs(36, true))
    }

    @Test fun `who keeps the process`() {
        assertEquals(
            setOf(State.QUEUED, State.WAITING_SLOT, State.PROBING, State.DOWNLOADING, State.RETRYING, State.VERIFYING, State.MERGING),
            State.entries.filter { Policy.wants(row(it)) }.toSet(),
        )
        assertTrue(Policy.keeps(row(State.WAITING_NETWORK)))
        assertFalse(Policy.keeps(row(State.PAUSED)))
        assertFalse(Policy.keeps(row(State.SCHEDULED)))
    }

    @Test fun `close when done, only from the background and only once nothing runs or shares`() {
        val s = TestSettings()
        val done = listOf(row(State.COMPLETED), row(State.PAUSED, 2))
        assertFalse(Policy.closes(done, s, onScreen = false))
        s.set("q.finishAction", "close")
        assertTrue(Policy.closes(done, s, onScreen = false))
        assertFalse(Policy.closes(done, s, onScreen = true))
        assertFalse(Policy.closes(done + row(State.DOWNLOADING, 3), s, onScreen = false))
        TorrentStates.sharing[1] = false
        try { assertFalse(Policy.closes(done, s, onScreen = false)) } finally { TorrentStates.sharing.remove(1L) }
    }

    @Test fun `the job carries the network rule`() {
        val s = TestSettings()
        assertEquals(Policy.JobNet(false, true), Policy.jobNet(row(State.QUEUED), s))
        s.set("net.wifiOnly", true)
        s.set("net.roaming", true)
        assertEquals(Policy.JobNet(true, false), Policy.jobNet(row(State.QUEUED), s))
        assertEquals(Policy.JobNet(false, false), Policy.jobNet(row(State.QUEUED).copy(overrides = "mobileData"), s))
    }

    @Test fun `locks only while bytes move`() {
        val down = listOf(row(State.DOWNLOADING))
        assertEquals(Policy.Locks(cpu = true, wifi = true), Policy.locks(down, lastByteAt = 10_000, now = 11_000, keepAwake = true))
        assertEquals(Policy.Locks(false, false), Policy.locks(down, 10_000, 16_000, true))
        assertEquals(Policy.Locks(false, false), Policy.locks(down, 10_000, 11_000, false))
        assertEquals(Policy.Locks(false, false), Policy.locks(listOf(row(State.WAITING_NETWORK)), 10_000, 11_000, true))
        assertEquals(Policy.Locks(cpu = true, wifi = false), Policy.locks(listOf(row(State.VERIFYING)), 0, 99_000, true))
    }

    @Test fun `alarm when allowed, else WorkManager`() {
        assertEquals(Policy.Path.ALARM, Policy.schedulePath(exactAllowed = true, exactWanted = true, batteryUnrestricted = true))
        assertEquals(Policy.Path.ALARM, Policy.schedulePath(true, false, false))
        assertEquals(Policy.Path.WORK, Policy.schedulePath(true, false, true))
        assertEquals(Policy.Path.WORK, Policy.schedulePath(false, true, false))
    }

    @Test fun `the next start is the window or a download's own time`() {
        val now = ZonedDateTime.of(2026, 12, 22, 10, 0, 0, 0, ZoneOffset.UTC)
        val at = now.toInstant().toEpochMilli()
        val days = (1..7).toSet()
        fun next(rows: List<Download>, enabled: Boolean = true) = Schedules.nextStart(rows, enabled, 11 * 60, 12 * 60, days, true, now)
        val marked = row(State.SCHEDULED).copy(scheduled = true)
        assertEquals(at + 3_600_000, next(listOf(marked)))
        assertNull(next(listOf(marked), enabled = false))
        assertNull(next(listOf(row(State.QUEUED))))
        assertEquals(at + 60_000, next(listOf(marked, row(State.SCHEDULED, 2).copy(startAt = at + 60_000))))
    }
}
