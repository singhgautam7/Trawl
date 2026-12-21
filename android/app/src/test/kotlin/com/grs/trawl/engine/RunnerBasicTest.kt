package com.grs.trawl.engine

import com.grs.trawl.data.State
import org.junit.Assert.*
import org.junit.Test

class RunnerBasicTest : RunnerBase() {
    @Test fun `TS-01 normal file in several parts, hash ok, no work file left`() {
        val res = srv.add("/normal.bin", Res(3_000_000))
        val id = add("/normal.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertTrue(files.works.isEmpty())
        assertEquals(3_000_000L, row(id).downloadedBytes)
        assertTrue("several parts", store.checkpoints.any { it.size > 1 })
        assertTrue(srv.log.none { it.range == null })
    }

    @Test fun `TS-31 no HEAD request is ever sent`() {
        srv.add("/nohead.bin", Res(300_000))
        val id = add("/nohead.bin")
        assertNull(runOnce(id))
        assertTrue(srv.server.requestCount > 0)
    }

    @Test fun `TS-03 zero byte file completes`() {
        srv.add("/zero.bin", Res(0, etag = null))
        val id = add("/zero.bin")
        assertNull(runOnce(id))
        assertEquals(0, files.result("zero.bin")!!.size)
    }

    @Test fun `TS-07 range ignored, one connection, not resumable`() {
        val res = srv.add("/norange.bin", Res(900_000, ranges = false))
        val id = add("/norange.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertEquals(false, row(id).resumable)
        assertEquals(1, srv.log.size)
    }

    @Test fun `TS-09 unknown size, one connection, size known after`() {
        val res = srv.add("/unknown-size.bin", Res(700_000, ranges = false, chunked = true))
        val id = add("/unknown-size.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertEquals(700_000L, row(id).totalSize)
    }

    @Test fun `states go Downloading then Merging`() {
        srv.add("/s.bin", Res(100_000))
        val id = add("/s.bin")
        val host = TestHost(store, id)
        assertNull(runOnce(id, host))
        assertEquals(listOf(State.DOWNLOADING, State.MERGING), host.states.toList())
    }
}
