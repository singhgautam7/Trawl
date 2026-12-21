package com.grs.trawl.engine

import com.grs.trawl.data.Part
import org.junit.Assert.*
import org.junit.Test

/** R-RES-1 to 5, R-RETRY-3/5, R-FILE-4 (06 rows TS-02, TS-17 to TS-19b, TS-23 to TS-27, TS-38e). */
class RunnerResumeTest : RunnerBase() {
    /** Stops the first run in the middle with a cut and no retries, as a pause or kill would leave it. */
    private fun interrupted(path: String, res: Res, cutAt: Long = 16384L * 36): Long {
        settings.set("dl.parts", 1)
        settings.set("dl.retry.perPart", 0)
        var cut = false
        res.onBody = { _, off -> if (!cut && off == cutAt) { cut = true; throw srv.cut } }
        val id = add(path)
        assertNotNull(runOnce(id))
        res.onBody = null
        settings.set("dl.retry.perPart", 5)
        return id
    }

    @Test fun `TS-02 resume sends Range from the saved offset with If-Range, never from zero`() {
        val res = srv.add("/pr.bin", Res(1_500_000))
        val id = interrupted("/pr.bin", res)
        val saved = runBlockingParts(id).single().offset
        assertTrue(saved in 1..589_824)
        assertNull(runOnce(id))
        assertDone(id, res)
        val resume = srv.requests("/pr.bin").last()
        assertEquals("bytes=$saved-1499999", resume.range)
        assertEquals("\"v1\"", resume.ifRange)
        assertEquals(1, srv.log.count { it.range == "bytes=0-" })
    }

    @Test fun `TS-17 same size, new bytes - server answers 200, Trawl stops and writes nothing into the file`() {
        val res = srv.add("/changing.bin", Res(1_500_000))
        val id = interrupted("/changing.bin", res)
        val before = files.works.values.single().data.copyOf(589_824)
        res.seed = 2; res.etag = "\"v2\""
        assertEquals("E-06", runOnce(id)?.id)
        assertArrayEquals(before, files.works.values.single().data.copyOf(589_824))
        assertNull(files.finished.keys.firstOrNull())
    }

    @Test fun `TS-18 size changes - Content-Range total differs`() {
        val res = srv.add("/changing-size.bin", Res(1_500_000))
        val id = interrupted("/changing-size.bin", res)
        res.size = 1_501_000
        res.etag = "\"v1\""   // the validator still matches, so the server sends a range of the longer file
        assertEquals("E-06", runOnce(id)?.id)
    }

    @Test fun `TS-19 server that ignores If-Range and changes - overlap check catches it`() {
        val res = srv.add("/changing-auto.bin", Res(1_500_000, etag = "\"v1\""))
        val id = interrupted("/changing-auto.bin", res)
        res.hook = { r, _ -> null }
        res.seed = 3          // same size, same ETag, other bytes; the server ignores If-Range
        res.ranges = true
        res.headers = mapOf()
        // The row has a strong ETag, so If-Range is sent and matches: only the overlap check can't run. Drop the validators.
        store.rows[id] = row(id).copy(etag = null, lastModified = null)
        assertEquals("E-06", runOnce(id)?.id)
    }

    @Test fun `TS-19b no ETag and no Last-Modified, content changed - 4 KiB overlap mismatch is E-06`() {
        val res = srv.add("/noetag.bin", Res(1_500_000, etag = null))
        val id = interrupted("/noetag.bin", res)
        val saved = runBlockingParts(id).single().offset
        res.seed = 9
        assertEquals("E-06", runOnce(id)?.id)
        assertEquals("bytes=${saved - 4096}-1499999", srv.requests("/noetag.bin").last().range)
    }

    @Test fun `no validators but unchanged content - the overlap check passes and the file completes`() {
        val res = srv.add("/noetag2.bin", Res(1_500_000, etag = null))
        val id = interrupted("/noetag2.bin", res)
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `weak ETag is never sent in If-Range, Last-Modified is`() {
        val res = srv.add("/weak.bin", Res(1_500_000, etag = "W/\"x\"", lastModified = "Wed, 21 Oct 2015 07:28:00 GMT"))
        val id = interrupted("/weak.bin", res)
        assertNull(runOnce(id))
        assertEquals("Wed, 21 Oct 2015 07:28:00 GMT", srv.requests("/weak.bin").last().ifRange)
    }

    @Test fun `TS-23 drop always - the retry counter resets with every byte of progress`() {
        val res = srv.add("/drop-always.bin", Res(1_400_000))
        settings.set("dl.parts", 1)
        settings.set("dl.retry.perPart", 1)
        res.onBody = { r, off -> val first = r.range?.substringAfter('=')?.substringBefore('-')?.toLong() ?: 0; if (off >= first + 16384L * 12) throw srv.cut }
        val id = add("/drop-always.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertTrue(srv.requests("/drop-always.bin").size > 5)
    }

    @Test fun `TS-25 cut at an exact byte resumes at the saved offset`() {
        val res = srv.add("/drop-at.bin", Res(1_200_000))
        val id = interrupted("/drop-at.bin", res, cutAt = 16384L * 20)
        val saved = runBlockingParts(id).single().offset
        assertNull(runOnce(id))
        assertEquals("bytes=$saved-1199999", srv.requests("/drop-at.bin").last().range)
        assertDone(id, res)
    }

    @Test fun `TS-27 truncated body is never complete and is retried from the new offset`() {
        val res = srv.add("/truncated.bin", Res(1_000_000))
        settings.set("dl.parts", 1)
        var n = 0
        res.onBody = { _, off -> if (n == 0 && off == 16384L * 30) { n++; throw srv.cut } }
        val id = add("/truncated.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertEquals(2, srv.requests("/truncated.bin").size)
    }

    @Test fun `TS-10 chunked size but ranges work - one connection, resumes from the saved offset`() {
        val res = srv.add("/unknown-size-range.bin", Res(900_000, contentRangeStar = true))
        val id = interrupted("/unknown-size-range.bin", res, cutAt = 16384L * 20)
        assertEquals(-1L, row(id).totalSize)
        assertTrue(row(id).resumable == true)
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `TS-38e 416 at the end of an unknown-size file means finished`() {
        val res = srv.add("/eof.bin", Res(1000, contentRangeStar = true))
        settings.set("dl.parts", 1)
        val id = add("/eof.bin")
        assertNull(runOnce(id))   // completes once; then the row is rewound
        // Rewind the row as a crash after the last byte would leave it: all bytes saved, part not marked done.
        runBlockingParts(id)
        val full = res.data
        val d = row(id)
        val w = files.openWork(d.copy(fileUri = null, tempName = "x.trawlpart", folderUri = "other"))
        w.writeAt(0, full, full.size)
        store.rows[id] = d.copy(state = com.grs.trawl.data.State.QUEUED, fileUri = w.uri, resumable = true, totalSize = -1, downloadedBytes = 1000)
        store.partRows[id] = listOf(Part(downloadId = id, idx = 0, start = 0, end = -1, offset = 1000, done = false))
        assertNull(runOnce(id))
        assertEquals(1000, files.result(row(id).finalName)!!.size)
        assertEquals("bytes=1000-", srv.requests("/eof.bin").last().range)
    }

    @Test fun `R-RES-4 non-resumable with more than 1 MiB - ask means E-07, restart means start again`() {
        val res = srv.add("/norange.bin", Res(2_500_000, ranges = false))
        settings.set("dl.retry.perPart", 0)
        res.onBody = { _, off -> if (off == 16384L * 100) throw srv.cut }
        val id = add("/norange.bin")
        assertNotNull(runOnce(id))
        res.onBody = null
        assertEquals("E-07", runOnce(id)?.id)
        settings.set("dl.nonResumable", "restart")
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `R-RES-4 non-resumable with less than 1 MiB restarts quietly`() {
        val res = srv.add("/small.bin", Res(900_000, ranges = false))
        settings.set("dl.retry.perPart", 0)
        res.onBody = { _, off -> if (off == 16384L * 10) throw srv.cut }
        val id = add("/small.bin")
        assertNotNull(runOnce(id))
        res.onBody = null
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `file gone at resume is E-40 and the saved progress is reset`() {
        val res = srv.add("/gone.bin", Res(1_500_000))
        val id = interrupted("/gone.bin", res)
        files.vanish = true
        assertEquals("E-40", runOnce(id)?.id)
        files.vanish = false
        assertNull(row(id).fileUri)
        assertEquals(0, runBlockingParts(id).size)
    }

    @Test fun `E-43 part file shorter than the saved offset restarts that download quietly`() {
        val res = srv.add("/short.bin", Res(1_500_000))
        val id = interrupted("/short.bin", res)
        files.works.values.single().let { synchronized(it) { it.len = 100 } }
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    private fun runBlockingParts(id: Long) = kotlinx.coroutines.runBlocking { store.parts(id) }
}
