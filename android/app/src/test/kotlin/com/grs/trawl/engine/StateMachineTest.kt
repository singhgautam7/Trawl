package com.grs.trawl.engine

import com.grs.trawl.data.State
import org.junit.Assert.*
import org.junit.Test
import java.time.ZoneId
import java.time.ZonedDateTime

class StateMachineTest {
    private val all: List<State?> = listOf<State?>(null) + State.entries

    @Test fun `table has 37 rows, one per event`() {
        assertEquals(37, StateMachine.table.size)
        assertEquals((1..37).toList(), StateMachine.table.map { it.event.row }.sorted())
    }

    @Test fun `every event from every state allows exactly the table`() {
        for (t in StateMachine.table) for (from in all) for (to in State.entries) {
            val expected = from in t.from && to in t.to && (t.event != Event.ProcessDeath && t.event != Event.RecoverPhase || to == from)
            assertEquals("${t.event} $from -> $to", expected, StateMachine.allowed(from, t.event, to))
        }
    }

    @Test fun `a row with one target needs no choice, a row with several refuses without one`() {
        assertEquals(State.QUEUED, StateMachine.next(null, Event.Enqueue))
        assertNull(StateMachine.next(State.DOWNLOADING, Event.PartTransient))
        assertEquals(State.RETRYING, StateMachine.next(State.DOWNLOADING, Event.PartTransient, State.RETRYING))
        assertNull(StateMachine.next(State.COMPLETED, Event.UserPause))
    }

    @Test fun `wrong checksum ends as Failed, never NeedsAction`() {
        assertNull(StateMachine.next(State.VERIFYING, Event.VerifyMismatch, State.NEEDS_ACTION))
        assertEquals(State.FAILED, StateMachine.next(State.VERIFYING, Event.VerifyMismatch))
    }

    @Test fun `schedule window across midnight and day selection`() {
        val z = ZoneId.of("UTC")
        fun at(d: Int, h: Int) = ZonedDateTime.of(2026, 1, d, h, 0, 0, 0, z)   // 2026-01-05 is a Monday
        val days = setOf(1)
        assertTrue(Schedule.isOpen(at(5, 23), 22 * 60, 6 * 60, days))
        assertTrue("the next morning still belongs to Monday's window", Schedule.isOpen(at(6, 3), 22 * 60, 6 * 60, days))
        assertFalse(Schedule.isOpen(at(6, 7), 22 * 60, 6 * 60, days))
        assertFalse(Schedule.isOpen(at(7, 23), 22 * 60, 6 * 60, days))
        assertEquals(at(5, 22), Schedule.nextChange(at(5, 10), 22 * 60, 6 * 60, days))
        assertNull(Schedule.nextChange(at(5, 10), 22 * 60, 6 * 60, emptySet()))
    }
}
