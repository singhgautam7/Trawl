package com.grs.trawl.engine

import com.grs.trawl.channel.FixAction
import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.files.Names
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.AfterClass
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.BeforeClass
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout
import java.io.ByteArrayInputStream
import java.io.File
import java.net.ServerSocket
import java.net.URL
import java.util.concurrent.TimeUnit
import java.util.zip.GZIPInputStream

/**
 * The cases of tool/test-server/README.md against the real engine. A download is checked as verify.py does it:
 * SHA-256 of the saved bytes against `X-Expected-SHA256`. Presets are shrunk with query overrides.
 * Skipped without python3. Left out: the multi-gigabyte files, HLS and DASH (not the engine's), HTTPS (EngineTest).
 */
class ServerSuiteTest {
    companion object {
        private var server: Process? = null
        private lateinit var base: String

        @BeforeClass @JvmStatic fun startServer() {
            val script = File("../../tool/test-server/server.py")
            val python = runCatching { ProcessBuilder("python3", "--version").start().waitFor() == 0 }.getOrDefault(false)
            assumeTrue("python3 and the test server are needed", python && script.isFile)
            // The port is free when asked for, but another test running beside this one may take it first.
            repeat(5) { if (server?.isAlive != true) start(script) }
            check(server?.isAlive == true) { "the test server did not start" }
        }

        private fun start(script: File) {
            val port = ServerSocket(0).use { it.localPort }
            val log = File.createTempFile("requests", ".jsonl").also { it.deleteOnExit() }
            val own = ProcessBuilder("python3", script.path, "--port", "$port", "--bind", "127.0.0.1", "--log", log.path)
                .redirectOutput(File("/dev/null")).redirectError(File("/dev/null")).start()
            server = own
            base = "http://127.0.0.1:$port"
            val end = System.currentTimeMillis() + 10_000
            // Whoever answers says whether it is this server: a clash ends the process.
            while (own.isAlive && System.currentTimeMillis() < end) {
                val up = runCatching { URL("$base/").readText().contains("/normal.bin") }.getOrDefault(false)
                if (up) return
                Thread.sleep(50)
            }
            own.destroy()
        }

        @AfterClass @JvmStatic fun stopServer() { server?.destroy() }
    }

    @get:Rule val timeout: Timeout = Timeout(60, TimeUnit.SECONDS)

    private val settings = TestSettings().fastRetries().also {
        it.set("dl.minPartSize", 262144); it.set("net.readTimeout", 1500); it.set("net.connectTimeout", 3000)
    }
    private val store = MemStore()
    private val files = MemFiles()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val picker: NamePicker = { n ->
        val cd = n.headers.firstOrNull { it.first.equals("Content-Disposition", true) }?.second
        Names.resolve(cd, n.finalUrl, n.originalUrl, n.contentType).value
    }
    private val engine = DownloadEngine(
        store, files, settings, scope, MutableStateFlow(Conditions()), HttpClients(settings), picker,
        tuning = RunnerTuning(minRetryMs = 1, splitMinBytes = 1L shl 20, checkpointMs = 30, progressMs = 20),
    ).also { it.start(); runBlocking { it.awaitReady() } }

    @After fun stop() = scope.cancel()

    private fun add(path: String, edit: (String) -> AddRequest = { AddRequest(it) }): Long = runBlocking { engine.add(edit(base + path))!!.id }
    private fun row(id: Long): Download = engine.row(id)!!

    private fun await(id: Long, ok: (Download) -> Boolean) {
        val end = System.currentTimeMillis() + 45_000
        while (!ok(row(id))) {
            if (System.currentTimeMillis() > end) fail("stuck at ${row(id)}")
            Thread.sleep(10)
        }
    }

    /** Waits for the download to settle: finished, failed or asking. */
    private fun end(id: Long): Download {
        await(id) { it.state in setOf(State.COMPLETED, State.FAILED, State.NEEDS_ACTION) }
        return row(id)
    }

    private fun saved(d: Download): ByteArray = files.finished.getValue(d.fileUri!!)

    private fun verified(id: Long): Download {
        val d = end(id)
        assertEquals("$d", State.COMPLETED, d.state)
        assertNotNull("the server announces a hash", d.expectedHash)
        assertEquals(d.expectedHash, files.sha(saved(d)))
        return d
    }

    private fun ok(path: String) = verified(add(path))

    private fun ends(path: String, state: State, sub: String): Long {
        val id = add(path)
        val d = end(id)
        assertEquals("$d", state to sub, d.state to d.subState)
        return id
    }

    private fun admin(path: String) = URL("$base/admin/$path").readText()

    // ── plain, no resume, unknown size ──

    @Test fun normal() { assertEquals(3L shl 20, ok("/normal.bin?size=3M").totalSize) }
    @Test fun zeroBytes() { assertEquals(0L, ok("/zero.bin").totalSize) }
    @Test fun noRange() { assertEquals(false, ok("/norange.bin?size=2M&rate=20M").resumable) }
    @Test fun noRangeSaidAloud() { assertEquals(false, ok("/norange-none.bin?size=2M&rate=20M").resumable) }
    @Test fun unknownSize() { assertEquals(2L shl 20, ok("/unknown-size.bin?size=2M&rate=20M").totalSize) }
    @Test fun unknownSizeWithRanges() { ok("/unknown-size-range.bin?size=2M&rate=20M") }
    @Test fun unknownSizeWithRangesResumesAfterACut() { ok("/f/urd.bin?size=2M&chunked=range&drop_at=1M&drop_times=1") }

    // ── part limits ──

    @Test fun oneConnectionOnly() { ok("/maxconn1.bin?size=3M&rate=4M") }
    @Test fun twoConnections() { ok("/maxconn2.bin?size=4M&rate=4M") }
    @Test fun fourConnections() { ok("/maxconn4.bin?size=4M&rate=4M") }
    @Test fun connectionLimitWith503AndRetryAfter() { ok("/maxconn2-503.bin?size=4M&rate=4M&retry_after=1") }

    // ── expired and changed ──

    @Test fun expiredByBytes() { ends("/expire-bytes.bin?size=4M&rate=2M&expire_after_bytes=1M", State.NEEDS_ACTION, "LINK_EXPIRED") }
    @Test fun expiredByTime() { ends("/expire-time.bin?size=8M&rate=512K&expire_after_s=1", State.NEEDS_ACTION, "LINK_EXPIRED") }
    @Test fun expiredWith410() { ends("/expire-410.bin?size=4M&rate=2M&expire_after_bytes=1M", State.NEEDS_ACTION, "LINK_EXPIRED") }

    private fun changedWhilePaused(path: String, key: String) {
        val id = add(path)
        await(id) { it.downloadedBytes > 0 }
        runBlocking { engine.pause(id) }
        await(id) { it.state == State.PAUSED }
        admin("bump/$key")
        runBlocking { engine.start(id) }
        val d = end(id)
        assertEquals("$d", "FILE_CHANGED", d.subState)
        assertTrue(runBlocking { engine.fix(id, FixAction.START_OVER) })
        await(id) { it.state != State.NEEDS_ACTION }
        verified(id)
    }

    @Test fun changedFile() = changedWhilePaused("/changing.bin?size=3M&rate=256K", "changing.bin")
    @Test fun changedSize() = changedWhilePaused("/changing-size.bin?size=3M&rate=256K", "changing-size.bin")
    @Test fun changedByItself() { ends("/changing-auto.bin?size=4M&rate=1M", State.NEEDS_ACTION, "FILE_CHANGED") }

    // ── slow, stalled, dropped, truncated ──

    @Test fun slow() { ok("/slow.bin?size=200K&rate=100K") }
    @Test fun stallMidway() { ok("/stall.bin?size=2M&stall_after=1M") }
    @Test fun headersNeverCome() {
        settings.set("dl.retry.jobAttempts", 2)
        settings.set("net.connectTimeout", 300)
        ends("/stall-headers.bin", State.FAILED, "E-16a")
    }
    @Test fun dropsSometimes() { ok("/drop.bin?size=4M&rate=20M") }
    @Test fun dropsAlways() { ok("/drop-always.bin?size=2M&rate=20M") }
    @Test fun dropsAtOnePlace() { ok("/drop-at.bin?size=4M&drop_at=1M&rate=20M") }
    @Test fun dropsOnce() { ok("/drop-at-once.bin?size=4M&drop_at=1M&rate=20M") }
    @Test fun dropsWithReset() { ok("/f/rst.bin?size=2M&drop=0.5&drop_mode=rst&seed=1") }
    @Test fun halfSentThenClosed() { ok("/truncated.bin?size=2M") }
    @Test fun truncatedAtOnePlace() { ok("/f/cutat.bin?size=4M&truncate_at=3M") }

    // ── redirects ──

    @Test fun redirects() {
        for (p in listOf("chain/3", "chain/10", "301", "307", "308", "relative")) ok("/redir/$p?size=600K")
        ok("/redir/chain/3?size=600K&redir_status=303")
    }
    @Test fun elevenHopsAreTooMany() { ends("/redir/chain/11", State.FAILED, "E-17a") }
    @Test fun redirectLoop() { ends("/redir/loop", State.FAILED, "E-17a") }

    // ── sign-ins ──

    private fun needsThenPasses(path: String, with: (String) -> AddRequest) {
        ends(path, State.NEEDS_ACTION, "AUTH_NEEDED")
        verified(add(path.replace("?", "/second.bin?"), with))
    }

    @Test fun basicSignIn() = needsThenPasses("/auth/basic?size=600K") { AddRequest(it, username = "trawl", password = "trawl") }
    @Test fun cookie() = needsThenPasses("/auth/cookie?size=600K") { AddRequest(it, cookies = listOf("127.0.0.1" to "session=ok")) }
    @Test fun referer() = needsThenPasses("/auth/referer?size=600K") { AddRequest(it, pageUrl = "$base/auth/page") }
    @Test fun userAgent() = needsThenPasses("/auth/ua?ua=Special&size=600K") { AddRequest(it, userAgent = "Special") }

    // ── names and types ──

    @Test fun contentDispositionNames() {
        val variants = listOf(
            "none", "none-slash", "long", "emoji", "both", "unsafe", "unsafe_backslash", "unsafe_chars", "unsafe_reserved",
            "unsafe_dot", "unsafe_trail", "unsafe_ctrl", "noext", "doubleext", "percent", "semicolon",
        )
        val names = variants.associateWith { ok("/cd/$it?size=64K").finalName }
        for ((v, n) in names) {
            assertTrue("$v gave $n", n.isNotBlank() && !n.startsWith(".") && n.toByteArray().size <= Names.MAX_BYTES)
            assertTrue("$v gave $n", n.none { it in "/\\:*?\"<>|" || it.isISOControl() })
        }
        assertEquals("utf8_\u2713_name.bin", names["both"])
        assertEquals("a;b; c.bin", names["semicolon"])
        assertEquals("video.mp4.exe", names["doubleext"])
    }

    @Test fun sameNameAtOnce() {
        val a = add("/cd/dup?size=600K")
        val b = add("/cd/dup?size=600K&x=2")
        assertEquals(setOf("duplicate.bin", "duplicate (1).bin"), setOf(verified(a).finalName, verified(b).finalName))
    }

    @Test fun typeThatLies() { assertEquals("wrongtype.zip", ok("/wrongtype.zip").finalName) }
    @Test fun webPageForAFile() { ends("/htmlerror.zip", State.NEEDS_ACTION, "HTML_RECEIVED") }
    @Test fun redirectToAWebPage() { ends("/htmlerror-redirect.zip", State.NEEDS_ACTION, "HTML_RECEIVED") }
    @Test fun webPageBytesUnderAZipType() { ends("/f/x.zip?size=1M&magic=html&ctype=application/zip", State.NEEDS_ACTION, "HTML_RECEIVED") }
    @Test fun gzipOnTheWayIsUndone() { assertEquals(2L shl 20, ok("/gzip.bin").totalSize) }

    @Test fun gzipOnAGzFileIsKept() {
        // This server's hash is of the decoded bytes, so the engine's own check would be of the wrong thing.
        settings.set("dl.verifyChecksum", false)
        val d = end(add("/f/x.gz?size=1M&gzip=1"))
        assertEquals(State.COMPLETED, d.state)
        assertEquals(d.expectedHash, files.sha(GZIPInputStream(ByteArrayInputStream(saved(d))).readBytes()))
    }

    // ── status codes and the rest ──

    @Test fun notFound() { ends("/e404.bin", State.FAILED, "E-25") }
    @Test fun gone() { ends("/f/g.bin?status=410", State.NEEDS_ACTION, "LINK_EXPIRED") }
    @Test fun serverError() { ends("/e500.bin", State.FAILED, "E-27") }
    @Test fun busyWithRetryAfter() {
        settings.set("dl.retry.jobAttempts", 2)
        val start = System.currentTimeMillis()
        ends("/e503.bin?retry_after=1", State.FAILED, "E-10")
        assertTrue(System.currentTimeMillis() - start >= 900)
    }
    @Test fun headRefused() { ok("/nohead.bin?size=1M") }
    @Test fun wrongContentRange() { ends("/badrange.bin?size=1M", State.FAILED, "E-30") }

    // ── modifiers ──

    @Test fun fractionalSize() { assertEquals(1_572_864L, ok("/f/a.bin?size=1.5M").totalSize) }
    @Test fun seedDecidesTheBytes() {
        val one = ok("/f/s.bin?size=600K&seed=1").expectedHash
        assertNotEquals(one, ok("/f/s.bin?size=600K&seed=2").expectedHash)
    }
    @Test fun noValidators() { ok("/f/n.bin?size=3M&etag=none&drop_at=1M&drop_times=1") }
}
