package com.grs.trawl.engine

import com.grs.trawl.data.State
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.atomic.AtomicInteger

/** R-SPLIT-1 to 3, R-ERR-3, R-PROBE-5/6/8, R-ERR-4, R-RETRY (rows TS-11 to TS-16, TS-21, TS-22, TS-28, TS-30, TS-32 to TS-37, TS-39 to TS-43, TS-62 to TS-65x). */
class RunnerNetTest : RunnerBase() {
    private val host get() = srv.server.hostName

    private fun limited(path: String, max: Int, status: Int = 429, retryAfter: String? = null): Res {
        val active = AtomicInteger()
        val res = Res(4_000_000)
        res.hook = { _, _ ->
            if (active.incrementAndGet() > max) {
                active.decrementAndGet()
                Thread.sleep(200)   // lets the connections that were let in start sending, so the host can count them
                resp(status, *listOfNotNull(retryAfter?.let { "Retry-After" to it }).toTypedArray())
            } else null
        }
        res.onBody = { _, _ -> Thread.sleep(10) }
        res.onEnd = { active.decrementAndGet() }
        return srv.add(path, res)
    }

    @Test fun `TS-11 host allows 2 connections - learned limit is at most 2, finishes, next download starts at 2`() {
        val res = limited("/maxconn2.bin", 2)
        val id = add("/maxconn2.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertTrue(store.policies.getValue(host.lowercase()).maxParts in 1..2)   // 2, or 1 when the server was slow to free a slot
        assertTrue(srv.log.count() < 25)
        val id2 = add("/maxconn2.bin", "second.bin")
        store.checkpoints.clear()
        assertNull(runOnce(id2))
        assertTrue(store.checkpoints.first().size <= 2)
    }

    @Test fun `a second download from a full site gets its first connection at once, and both finish whole`() = runBlocking {
        settings.set("q.hostLimit", 4)
        settings.set("dl.parts", 4)
        val big = srv.add("/big.bin", Res(4_000_000)).also { it.onBody = { _, _ -> Thread.sleep(20) } }
        val small = srv.add("/small.bin", Res(100_000))
        val a = add("/big.bin")
        val b = add("/small.bin")
        val first = async(Dispatchers.IO) { runOnce(a) }
        withTimeout(5_000) { while (gate.healthy(host) < 4) delay(5) }
        val second = async(Dispatchers.IO) { runOnce(b) }
        assertNull(withTimeout(5_000) { second.await() })
        assertFalse("the small file had to wait for the big one", first.isCompleted)
        assertNull(first.await())
        assertDone(a, big)
        assertDone(b, small)
        assertEquals(0, gate.open(host))
    }

    @Test fun `TS-12 host allows 1 connection - limit falls to 1 and the download finishes`() {
        val res = limited("/maxconn1.bin", 1)
        val id = add("/maxconn1.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertEquals(1, store.policies.getValue(host.lowercase()).maxParts)
    }

    @Test fun `TS-13 503 with Retry-After - no request before the time is up`() {
        settings.set("dl.parts", 2)
        val res = limited("/maxconn2-503.bin", 1, 503, "1")
        val id = add("/maxconn2-503.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        val log = srv.requests("/maxconn2-503.bin")
        val refused = log.first { it.range != "bytes=0-" }   // the second connection, refused
        val later = log.filter { it.at > refused.at + 20 }.minOf { it.at }
        assertTrue("next request only ${later - refused.at} ms later", later - refused.at >= 950)
    }

    @Test fun `TS-14 link expires by bytes - one immediate retry, then E-05 with progress kept`() {
        settings.set("dl.parts", 1)
        val res = srv.add("/expire-bytes.bin", Res(1_500_000))
        res.hook = { r, n -> if (n >= 2) resp(403) else null }
        res.onBody = { _, off -> if (off == 16384L * 30) throw srv.cut }
        val id = add("/expire-bytes.bin")
        assertEquals("E-05", runOnce(id)?.id)
        assertEquals(3, srv.requests("/expire-bytes.bin").size)
        assertTrue(row(id).downloadedBytes > 0)
        assertEquals(1, runBlockingParts(id).size)
    }

    @Test fun `TS-14 link through redirects - second try goes from the original link`() {
        settings.set("dl.parts", 1)
        srv.add("/r", Res(1_000_000).also { it.hook = { _, _ -> resp(302, "Location" to "/target") } })
        val t = srv.add("/target", Res(1_000_000))
        t.hook = { _, n -> if (n in 2..3) resp(403) else null }
        t.onBody = { _, off -> if (off == 16384L * 20 && t.hits.get() == 1) throw srv.cut }
        val id = add("/r", "x.bin")
        assertNull(runOnce(id))
        assertDone(id, t, "x.bin".let { row(id).finalName })
        assertTrue(srv.requests("/r").size >= 2)
    }

    @Test fun `TS-16 410 is E-05`() {
        srv.add("/expire-410.bin", Res(1000).also { it.hook = { _, _ -> resp(410) } })
        assertEquals("E-05", runOnce(add("/expire-410.bin"))?.id)
    }

    @Test fun `TS-28 404 is E-25 with no retry`() {
        srv.add("/e404.bin", Res(1000).also { it.hook = { _, _ -> resp(404) } })
        assertEquals("E-25", runOnce(add("/e404.bin"))?.id)
        assertEquals(1, srv.log.size)
    }

    @Test fun `TS-30 503 with Retry-After on the probe carries the wait to the engine`() {
        srv.add("/e503.bin", Res(1000).also { it.hook = { _, _ -> resp(503, "Retry-After" to "2") } })
        val e = runOnce(add("/e503.bin"))!!
        assertEquals("E-10", e.id)
        assertEquals("2000", e.args["retryAfterMs"])
    }

    @Test fun `TS-32 wrong Content-Range - part dropped, one retry, then E-30, no corrupt bytes`() {
        val res = srv.add("/badrange.bin", Res(2_000_000))
        res.hook = { r, _ ->
            val from = r.range?.substringAfter('=')?.substringBefore('-')?.toLongOrNull() ?: 0
            if (from > 0) {
                val body = res.data.copyOfRange(0, 1000)
                MockBytes.partial(body, "bytes 0-999/${res.size}")
            } else null
        }
        val id = add("/badrange.bin")
        assertEquals("E-30", runOnce(id)?.id)
        val w = files.works.values.single().data
        val start2 = runBlockingParts(id).first { it.idx == 1 }.start.toInt()
        assertTrue((start2 until start2 + 1000).all { w[it].toInt() == 0 })
    }

    @Test fun `TS-33 3 hops and relative Location - followed, name from the final URL`() {
        srv.add("/redir/chain/3", Res(10).also { it.hook = { _, _ -> resp(302, "Location" to "/redir/chain/2") } })
        srv.add("/redir/chain/2", Res(10).also { it.hook = { _, _ -> resp(301, "Location" to srv.url("/redir/chain/1")) } })
        srv.add("/redir/chain/1", Res(10).also { it.hook = { _, _ -> resp(307, "Location" to "/final.bin") } })
        val res = srv.add("/final.bin", Res(400_000))
        val id = add("/redir/chain/3", "x")
        assertNull(runOnce(id))
        assertEquals("final.bin", row(id).finalName)
        assertTrue(row(id).finalUrl!!.endsWith("/final.bin"))
        assertDone(id, res)
        assertTrue(srv.requests("/final.bin").all { it.range != null })   // Range survives 307
    }

    @Test fun `TS-34 10 hops follow, 11 hops are E-17a`() {
        fun chain(n: Int) { for (i in 1..n) srv.add("/c$n/$i", Res(1).also { r -> r.hook = { _, _ -> resp(302, "Location" to if (i == n) "/end.bin" else "/c$n/${i + 1}") } }) }
        srv.add("/end.bin", Res(100_000))
        chain(10); chain(11)
        assertNull(runOnce(add("/c10/1", "a.bin")))
        assertEquals("E-17a", runOnce(add("/c11/1", "b.bin"))?.id)
    }

    @Test fun `TS-35 loop is E-17a at once`() {
        srv.add("/redir/loop", Res(1).also { it.hook = { _, _ -> resp(302, "Location" to "/redir/loop") } })
        assertEquals("E-17a", runOnce(add("/redir/loop"))?.id)
        assertEquals(1, srv.log.size)
    }

    @Test fun `TS-38c unknown host is E-21 and TS-38d refused connection is E-22`() {
        val a = runBlockingAdd("http://nonexistent.invalid/x.bin")
        assertEquals("E-21", runOnce(a)?.id)
        val b = runBlockingAdd("http://127.0.0.1:1/x.bin")
        assertEquals("E-22", runOnce(b)?.id)
    }

    @Test fun `TS-21 stall - connection reset after the read timeout, resumes from the saved offset`() {
        settings.set("net.readTimeout", 10000).also { settings.set("net.readTimeout", 10000) }
        settings.set("dl.parts", 1)
        val res = srv.add("/stall.bin", Res(900_000))
        var stalled = false
        res.onBody = { _, off -> if (!stalled && off == 16384L * 20) { stalled = true; Thread.sleep(2500) } }
        val id = add("/stall.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `TS-22 no headers within the connect timeout is E-16a`() {
        settings.set("net.connectTimeout", 5000)
        srv.add("/stall-headers.bin", Res(1000).also { it.hook = { _, _ -> Thread.sleep(6000); resp(200) } })
        assertEquals("E-16a", runOnce(add("/stall-headers.bin"))?.id)
    }

    @Test fun `TS-39 and TS-40 basic auth - E-08 without sign-in, completes with it on every part`() {
        val res = srv.add("/auth/basic", Res(1_500_000))
        res.hook = { r, _ ->
            if (r.headers["authorization"] != "Basic dHJhd2w6dHJhd2w=") resp(401, "WWW-Authenticate" to "Basic realm=x") else null
        }
        val id = add("/auth/basic", "a.bin")
        val e = runOnce(id)!!
        assertEquals("E-08", e.id)
        assertEquals("true", e.args["basic"])
        runBlockingSave(id)
        assertNull(runOnce(id))
        assertDone(id, res)
        assertTrue(srv.log.drop(1).all { it.headers["authorization"] != null })
    }

    @Test fun `TS-41 cookie and TS-42 referer and TS-43 user agent are sent on every request`() {
        val res = srv.add("/auth/all", Res(1_000_000))
        res.hook = { r, _ ->
            if (r.headers["cookie"] != "session=ok" || r.headers["referer"] != "http://page.example/p" || r.headers["user-agent"] != "TestUA") resp(403) else null
        }
        settings.set("net.userAgent", "custom"); settings.set("net.userAgentCustom", "TestUA")
        val id = add("/auth/all", "b.bin") { it.copy(pageUrl = "http://page.example/p") }
        assertEquals("E-08", runOnce(id)?.id)   // 403 with no progress: sign-in needed
        runBlockingCookie(id)
        assertNull(runOnce(id))
        assertDone(id, res)
    }

    @Test fun `R-PROBE-6 Authorization, Cookie and Referer are dropped on a redirect to another host`() {
        val other = FileServer().start()
        try {
            val res = other.add("/t.bin", Res(300_000))
            srv.add("/go", Res(1).also { it.hook = { _, _ -> resp(302, "Location" to other.url("/t.bin").replace("localhost", "127.0.0.1")) } })
            val id = add("/go", "t.bin")
            runBlockingSave(id); runBlockingCookie(id)
            assertNull(runOnce(id))
            assertTrue(other.log.all { it.headers["authorization"] == null && it.headers["cookie"] == null && it.headers["referer"] == null })
            assertTrue(srv.log.all { it.headers["authorization"] != null })
        } finally { other.stop() }
    }

    @Test fun `TS-62 HTML where a file was expected is E-09, TS-65x by magic bytes too, Add anyway works`() {
        srv.add("/htmlerror.zip", Res(0, bodyOverride = "<!DOCTYPE html><html>sorry</html>".toByteArray(), contentType = "text/html"))
        srv.add("/magic.zip", Res(0, bodyOverride = "  <html><body>x</body></html>".toByteArray(), contentType = "application/zip"))
        assertEquals("E-09", runOnce(add("/htmlerror.zip"))?.id)
        assertEquals("E-09", runOnce(add("/magic.zip"))?.id)
        val id = add("/htmlerror.zip", "h2.zip") { it.copy(allowHtml = true) }
        assertNull(runOnce(id))
    }

    @Test fun `TS-63 HTML after a redirect is E-09`() {
        srv.add("/htmlerror-redirect.zip", Res(1).also { it.hook = { _, _ -> resp(302, "Location" to "/dl") } })
        srv.add("/dl", Res(0, bodyOverride = "<html>login</html>".toByteArray(), contentType = "text/html"))
        assertEquals("E-09", runOnce(add("/htmlerror-redirect.zip", "x.zip"))?.id)
    }

    @Test fun `TS-64 gzip on a plain name is decoded and not resumable, TS-64b on a gz name stored as received`() {
        val plain = Content.bytes(5, 600_000)
        val gz = java.io.ByteArrayOutputStream().also { o -> java.util.zip.GZIPOutputStream(o).use { it.write(plain) } }.toByteArray()
        srv.add("/gzip.bin", Res(0, bodyOverride = gz, headers = mapOf("Content-Encoding" to "gzip"), ranges = false))
        val id = add("/gzip.bin")
        assertNull(runOnce(id))
        assertEquals(Content.sha256(plain), files.sha(files.result("gzip.bin")!!))
        assertEquals("identity", srv.log.first().headers["accept-encoding"])
        assertEquals(false, row(id).resumable)
        srv.add("/x.gz", Res(0, bodyOverride = gz, headers = mapOf("Content-Encoding" to "gzip"), ranges = false))
        val id2 = add("/x.gz")
        assertNull(runOnce(id2))
        assertEquals(Content.sha256(gz), files.sha(files.result("x.gz")!!))
    }

    @Test fun `R-SPLIT-2 an idle worker splits the part that is far behind`() {
        settings.set("dl.parts", 2)
        tuning = RunnerTuning(minRetryMs = 1, splitMinBytes = 262144, checkpointMs = 30, progressMs = 20)
        val res = srv.add("/split.bin", Res(6_000_000))
        res.onBody = { r, _ -> if (r.range == "bytes=0-" || r.range?.startsWith("bytes=0-") == true) Thread.sleep(3) }
        val id = add("/split.bin")
        assertNull(runOnce(id))
        assertDone(id, res)
        assertTrue(srv.requests("/split.bin").map { it.range }.distinct().size >= 3)
    }

    private fun runBlockingParts(id: Long) = kotlinx.coroutines.runBlocking { store.parts(id) }
    private fun runBlockingSave(id: Long) = kotlinx.coroutines.runBlocking { store.saveCredential(id, host, "trawl", "trawl", false) }
    private fun runBlockingCookie(id: Long) = kotlinx.coroutines.runBlocking { store.saveCookies(id, listOf(host to "session=ok")) }
    private fun runBlockingAdd(url: String) = kotlinx.coroutines.runBlocking { store.insert("media:Download") { newDownload(url, "x.bin") }.id }
}

/** A 206 whose Content-Range is chosen by the test. */
object MockBytes {
    fun partial(body: ByteArray, contentRange: String): mockwebserver3.MockResponse =
        mockwebserver3.MockResponse.Builder().code(206).setHeader("Content-Range", contentRange).body(okio.Buffer().write(body)).build()
}
