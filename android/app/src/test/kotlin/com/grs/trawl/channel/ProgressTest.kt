package com.grs.trawl.channel

import com.grs.trawl.engine.Live
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProgressTest {
    private fun live(id: Long, done: Long = 1) = Live(id, done, 10, 1, 1)
    private fun ProgressBatcher.ids() = tick()?.items?.map { it.id }

    @Test fun rowsOnScreenFourTimesASecondOthersOnce() {
        val b = ProgressBatcher()
        b.setVisible(listOf(1), true)
        val seen = (1..8).map {
            b.offer(live(1))
            b.offer(live(2))
            b.ids()
        }
        assertEquals(listOf(listOf(1L), listOf(1L), listOf(1L), listOf(1L, 2L), listOf(1L), listOf(1L), listOf(1L), listOf(1L, 2L)), seen)
    }

    @Test fun nothingInTheBackgroundThenTheLatestNumbers() {
        val b = ProgressBatcher()
        b.setVisible(listOf(1), false)
        b.offer(live(1, 5))
        assertNull(b.tick())
        assertEquals(false, b.hasWork())
        b.offer(live(1, 9))
        b.setVisible(listOf(1), true)
        val e = b.tick()!!
        assertEquals(9L, e.items.single().doneBytes)
        assertEquals(10L, e.totalSpeed)
        assertNull(b.tick())
    }

    @Test fun aStoppedRowIsForgotten() {
        val b = ProgressBatcher()
        b.setVisible(listOf(1), true)
        b.offer(live(1))
        b.forget(1)
        assertNull(b.tick())
        assertEquals(0L, b.totalSpeed())
    }
}
