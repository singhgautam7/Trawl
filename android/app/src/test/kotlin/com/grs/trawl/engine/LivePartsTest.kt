package com.grs.trawl.engine

import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class LivePartsTest : RunnerBase() {
    private fun s(start: Long, end: Long, pos: Long) = Slice(0, start, end, pos, pos > end)

    @Test fun `finished ranges are parts of the file, touching ones joined`() {
        assertArrayEquals(intArrayOf(0, 3000, 5000, 5500), LiveParts.ranges(1000, listOf(s(0, 249, 250), s(250, 499, 300), s(500, 749, 550), s(750, 999, 750))))
        assertArrayEquals(intArrayOf(0, 10_000), LiveParts.ranges(1000, listOf(s(0, 499, 500), s(500, 999, 1000))))
        // Sizes past what an Int or a Long times 10000 holds.
        val tb = 1L shl 50
        assertArrayEquals(intArrayOf(0, 2500, 5000, 7500), LiveParts.ranges(tb, listOf(s(0, tb / 2 - 1, tb / 4), s(tb / 2, tb - 1, tb / 4 * 3))))
    }

    @Test fun `nothing to show for one part, an unknown size or no bytes`() {
        assertNull(LiveParts.ranges(1000, listOf(s(0, 999, 400))))
        assertNull(LiveParts.ranges(-1, listOf(s(0, 499, 400), s(500, 999, 600))))
        assertNull(LiveParts.ranges(1000, listOf(s(0, 499, 0), s(500, 999, 500))))
    }

    @Test fun `a stopped download leaves where its parts are`() {
        val res = srv.add("/tint.bin", Res(2_000_000))
        settings.set("dl.parts", 4)
        settings.set("dl.minPartSize", 65_536)
        settings.set("dl.retry.perPart", 0)
        res.onBody = { _, off -> if (off % 500_000 >= 16384L * 8) throw srv.cut }
        val id = add("/tint.bin")
        assertNotNull(runOnce(id))
        val saved = runBlocking { store.parts(id) }.sortedBy { it.start }
        val shown = LiveParts.of(id)!!
        assertTrue(saved.size > 1)
        assertEquals(saved.map { Triple(it.start, it.end, it.offset) }, shown.map { Triple(it.start, it.end, it.pos) })
        assertArrayEquals(LiveParts.ranges(2_000_000, shown), LiveParts.fill(id))
    }
}
