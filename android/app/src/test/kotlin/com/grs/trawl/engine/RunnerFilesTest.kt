package com.grs.trawl.engine

import org.junit.Assert.*
import org.junit.Test
import java.io.IOException

/** R-SUM-1, R-FILE-6 and 6b, folder loss (rows TS-02 hash, LC-09, LC-10 as far as a unit test can). */
class RunnerFilesTest : RunnerBase() {
    @Test fun `R-SUM-1 announced SHA-256 matches, file completes and the hash is kept`() {
        val res = srv.add("/sum.bin", Res(700_000))
        res.headers = mapOf("X-Expected-SHA256" to res.sha)
        val id = add("/sum.bin")
        assertNull(runOnce(id))
        assertEquals(res.sha, row(id).actualHash)
    }

    @Test fun `R-SUM-1 wrong hash is E-15, the file is kept, checksumIgnored lets it finish`() {
        val res = srv.add("/bad.bin", Res(700_000, headers = mapOf("X-Expected-SHA256" to "0".repeat(64))))
        val id = add("/bad.bin")
        assertEquals("E-15", runOnce(id)?.id)
        assertEquals(1, files.works.size)
        store.rows[id] = row(id).copy(warnings = "checksumIgnored")
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `R-SUM-1 dl_verifyChecksum off skips the check`() {
        settings.set("dl.verifyChecksum", false)
        srv.add("/off.bin", Res(300_000, headers = mapOf("X-Expected-MD5" to "0".repeat(32))))
        assertNull(runOnce(add("/off.bin")))
    }

    @Test fun `R-FILE-6b full storage is E-03 at once, no retry storm, progress kept`() {
        srv.add("/full.bin", Res(3_000_000))
        files.failWrite = { _, total -> if (total > 600_000) IOException("write failed: ENOSPC (No space left on device)") else null }
        val id = add("/full.bin")
        assertEquals("E-03", runOnce(id)?.id)
        assertTrue(srv.log.size <= 10)
        assertTrue(row(id).downloadedBytes in 1..700_000L * 2)
    }

    @Test fun `R-FILE-6 not enough room before the first byte is E-03`() {
        srv.add("/room.bin", Res(3_000_000))
        files.free = 1_000_000
        val e = runOnce(add("/room.bin"))
        assertEquals("E-03", e?.id)
        assertEquals(0, files.works.values.sumOf { it.len })
    }

    @Test fun `folder lost mid download is E-14 and the work file stays`() {
        srv.add("/lost.bin", Res(3_000_000))
        files.failWrite = { _, total -> if (total > 400_000) TrawlError("E-14") else null }
        val id = add("/lost.bin")
        assertEquals("E-14", runOnce(id)?.id)
        assertEquals(1, files.works.size)
    }

    @Test fun `keep partial finishes the file with the bytes before the first gap`() {
        srv.add("/part.bin", Res(2_000_000))
        settings.set("dl.parts", 1); settings.set("dl.retry.perPart", 0)
        val res = srv.files.getValue("/part.bin")
        res.onBody = { _, off -> if (off == 16384L * 40) throw srv.cut }
        val id = add("/part.bin")
        assertNotNull(runOnce(id))
        store.rows[id] = row(id).copy(overrides = "keepPartial")
        assertNull(runOnce(id))
        val got = files.result("part.bin")!!
        assertTrue(got.size in 1 until 2_000_000)
        assertArrayEquals(res.data.copyOf(got.size), got)
        assertTrue(row(id).warnings!!.contains("gaps"))
    }
}
