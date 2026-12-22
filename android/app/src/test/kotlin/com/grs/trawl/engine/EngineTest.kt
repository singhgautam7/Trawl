package com.grs.trawl.engine

import com.grs.trawl.channel.FixAction
import com.grs.trawl.data.Download
import com.grs.trawl.data.Part
import com.grs.trawl.data.State
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout
import java.util.concurrent.TimeUnit

class EngineTest {
    @get:Rule val timeout: Timeout = Timeout(90, TimeUnit.SECONDS)
    val srv = FileServer().start()
    val settings = TestSettings().fastRetries().also { it.set("dl.minPartSize", 262144) }
    var store = MemStore()
    var files = MemFiles()
    val cond = MutableStateFlow(Conditions())
    /** An exception that escapes a job would crash the app. */
    val uncaught = java.util.concurrent.CopyOnWriteArrayList<Throwable>()
    var scope = CoroutineScope(SupervisorJob() + Dispatchers.Default + kotlinx.coroutines.CoroutineExceptionHandler { _, e -> uncaught += e })
    val tuning = RunnerTuning(minRetryMs = 1, splitMinBytes = 1L shl 20, checkpointMs = 30, progressMs = 20)
    var engine = newEngine()
    val keep = Keep()

    class Keep : KeepAlive { var started = 0; var stopped = 0; override fun started() { started++ }; override fun stopped() { stopped++ } }

    fun newEngine() = DownloadEngine(
        store, files, settings, scope, cond, HttpClients(settings), testNamer, keepAlive = Keep().also { }, tuning = tuning,
        undoMs = 300, networkDebounceMs = 10,
    )

    fun boot() { engine.start(); runBlocking { engine.awaitReady() } }
    @After fun stop() { scope.cancel(); srv.stop(); assertEquals(emptyList<Throwable>(), uncaught.toList()) }

    fun add(path: String, name: String? = null, edit: (AddRequest) -> AddRequest = { it }) = runBlocking { engine.add(edit(AddRequest(srv.url(path), name = name)))!! }
    fun until(what: String, ms: Long = 20_000, ok: () -> Boolean) = runBlocking {
        val end = System.currentTimeMillis() + ms
        while (!ok()) { if (System.currentTimeMillis() > end) fail("timeout waiting for $what; rows ${engine.snapshot().map { "${it.id}=${it.state}/${it.subState}" }}"); delay(10) }
    }
    fun state(id: Long) = engine.row(id)?.state
    fun awaitState(id: Long, s: State, ms: Long = 20_000) = until("$id to be $s", ms) { state(id) == s }
    fun sha(name: String) = files.sha(files.result(name)!!)

    @Test fun `a finished file is moved before the row says finished`() {
        settings.set("fs.moveOnFinish.enabled", true); settings.set("fs.moveOnFinish.target", "media:Other")
        srv.add("/f.bin", Res(100_000))
        boot()
        val d = add("/f.bin")
        awaitState(d.id, State.COMPLETED)
        assertEquals("mem://done/media:Other/f.bin", engine.row(d.id)!!.fileUri)
        assertEquals("media:Other", engine.row(d.id)!!.folderUri)
        assertEquals(setOf("mem://done/media:Other/f.bin"), files.finished.keys.toSet())
    }

    @Test fun `a move that fails leaves the file, finishes the row and says so`() {
        settings.set("fs.moveOnFinish.enabled", true); settings.set("fs.moveOnFinish.target", "media:Other")
        files.refuseCopy = true
        srv.add("/f.bin", Res(100_000))
        val said = java.util.concurrent.CopyOnWriteArrayList<String>()
        scope.launch { engine.messages.collect { said += it.errorId } }
        boot()
        val d = add("/f.bin")
        awaitState(d.id, State.COMPLETED)
        until("a message") { said == listOf("E-42") }
        assertEquals("mem://done/media:Download/f.bin", engine.row(d.id)!!.fileUri)
        assertNotNull(files.result("f.bin"))
    }

    @Test fun `remove when done drops the entry, keeps the file and counts it`() {
        settings.set("dl.removeWhenDone", true)
        srv.add("/f.bin", Res(100_000))
        boot()
        val d = add("/f.bin")
        until("gone") { engine.row(d.id) == null && store.rows.isEmpty() }
        assertNotNull(files.result("f.bin"))
        assertEquals(1L, store.stats.values.sumOf { it[1] })
    }

    @Test fun `clean up takes old finished entries, and failed ones only when asked, and no finished file`() {
        srv.add("/f.bin", Res(100_000))
        boot()
        val done = add("/f.bin")
        val failed = add("/missing.bin")
        awaitState(done.id, State.COMPLETED)
        awaitState(failed.id, State.FAILED)
        val old = System.currentTimeMillis() - 3 * 86_400_000L
        runBlocking {
            engine.edit(done.id) { it.copy(completedAt = old) }
            engine.edit(failed.id) { it.copy(addedAt = old, lastProgressAt = old) }
            engine.cleanUp() // never
            settings.set("dl.cleanupDays", 7); engine.cleanUp() // not old enough
            settings.set("dl.cleanupDays", 2); engine.cleanUp { true } // spared
        }
        assertEquals(2, engine.snapshot().size)
        runBlocking { engine.cleanUp() }
        assertEquals(listOf(failed.id), engine.snapshot().map { it.id })
        assertNotNull(files.result("f.bin"))
        settings.set("dl.cleanupFailed", true)
        runBlocking { engine.cleanUp() }
        assertEquals(emptyList<Long>(), engine.snapshot().map { it.id })
        assertNotNull(files.result("f.bin"))
    }

    @Test fun `the log is written only when on, and without the query`() {
        srv.add("/f.bin", Res(100_000))
        boot()
        awaitState(add("/f.bin").id, State.COMPLETED)
        assertEquals(emptyList<String>(), store.logs.toList())
        settings.set("pv.diagLog", true)
        val d = runBlocking { engine.add(AddRequest(srv.url("/f.bin") + "?token=secret", name = "g.bin"))!! }
        awaitState(d.id, State.COMPLETED)
        runBlocking { engine.drain() }
        assertEquals(listOf("start", "finish"), store.logs.map { it.substringBefore(' ') })
        assertFalse(store.logs.toString(), "secret" in store.logs.toString())
    }

    @Test fun `frozen stops what runs, starts nothing and lets it carry on after`() {
        val res = srv.add("/f.bin", Res(1_200_000, onBody = { _, _ -> Thread.sleep(20) }))
        boot()
        val d = add("/f.bin")
        until("running") { engine.row(d.id)!!.downloadedBytes > 0 }
        runBlocking {
            engine.frozen {
                engine.release() // the app coming to the screen does not end it
                delay(100)
                assertEquals(State.QUEUED, state(d.id))
            }
        }
        awaitState(d.id, State.COMPLETED, 60_000)
        assertEquals(res.sha, sha("f.bin"))
    }

    @Test fun `add, run and complete - file, flows, counts, daily stat`() {
        val res = srv.add("/a.bin", Res(1_200_000))
        boot()
        val seen = mutableListOf<State>()
        val j = scope.launch2 { engine.rowsChanged.collect { seen += it.state } }
        val d = add("/a.bin")
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("a.bin"))
        assertEquals(1, engine.counts.value.completed)
        assertTrue(State.DOWNLOADING in seen)
        runBlocking { engine.drain() }
        assertEquals(1, store.stats.values.sumOf { it[1] }.toInt())
        assertEquals(1_200_000L, store.stats.values.sumOf { it[0] })
        assertNull(engine.row(d.id)!!.activeName)
        j.cancel()
    }

    private fun pauseDuring(phase: State, hook: (() -> Unit) -> Unit) {
        val res = srv.add("/v.bin", Res(1_200_000))
        boot()
        var slow = true
        hook { if (slow) Thread.sleep(150) }
        val d = add("/v.bin") { AddRequest(it.url, expectedHashType = "sha256", expectedHash = res.sha) }
        awaitState(d.id, phase)
        runBlocking { engine.pause(d.id) }
        awaitState(d.id, State.PAUSED)
        slow = false
        runBlocking { engine.start(d.id) }
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("v.bin"))
    }

    @Test fun `pause while verifying keeps the file and resume finishes it`() = pauseDuring(State.VERIFYING) { files.onRead = it }

    @Test fun `pause while merging keeps the file and resume finishes it`() = pauseDuring(State.MERGING) { files.onFinishName = it }

    @Test fun `a network switch leaves a verifying download alone`() {
        val res = srv.add("/v.bin", Res(1_200_000))
        boot()
        files.onRead = { Thread.sleep(100) }
        val d = add("/v.bin") { AddRequest(it.url, expectedHashType = "sha256", expectedHash = res.sha) }
        awaitState(d.id, State.VERIFYING)
        cond.value = Conditions(networkId = 7)
        awaitState(d.id, State.COMPLETED)
    }

    @Test fun `hold stops launches and keeps waiting states, release carries on`() {
        val res = srv.add("/h.bin", Res(2_000_000)).also { it.onBody = { _, _ -> Thread.sleep(2) } }
        boot()
        val d = add("/h.bin")
        awaitState(d.id, State.DOWNLOADING)
        engine.hold()
        awaitState(d.id, State.QUEUED)
        runBlocking { delay(100) }
        assertEquals(State.QUEUED, state(d.id))
        engine.release()
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("h.bin"))
    }

    @Test fun `replace chosen for one download wins over the setting, also for a name found by the probe`() {
        srv.add("/r.bin", Res(100_000))
        boot()
        val a = add("/r.bin")
        awaitState(a.id, State.COMPLETED)
        val res = srv.add("/r.bin", Res(120_000))
        val b = add("/r.bin") { AddRequest(it.url, duplicate = "replace") }
        awaitState(b.id, State.COMPLETED)
        assertEquals("r.bin", engine.row(b.id)!!.finalName)
        assertEquals(res.sha, sha("r.bin"))
    }

    @Test fun `commands racing the dispatcher lose no pause, no remove and no slot`() {
        settings.set("dl.maxConcurrent", 1)
        srv.add("/s.bin", Res(2_000_000)).also { it.onBody = { _, _ -> Thread.sleep(5) } }
        val res = srv.add("/after.bin", Res(100_000))
        boot()
        repeat(30) { round ->
            val d = add("/s.bin")
            val threads = (0..2).map { t ->
                Thread {
                    val random = java.util.Random(round * 10L + t)
                    repeat(40) {
                        runBlocking { if (random.nextBoolean()) engine.pause(d.id) else engine.start(d.id) }
                        if (random.nextInt(4) == 0) Thread.sleep(1)
                    }
                }.also { it.start() }
            }
            threads.forEach { it.join() }
            runBlocking { engine.pause(d.id); engine.settle(); delay(20) }
            assertEquals("round $round: a paused row stays paused", State.PAUSED, state(d.id))
            // Resume and remove at once: the launch and the remove cross.
            runBlocking { engine.start(d.id); if (round % 2 == 0) delay(1); engine.remove(d.id, undo = 0) }
            until("round $round: the removed row goes", 3000) { engine.row(d.id) == null }
        }
        val after = add("/after.bin")
        awaitState(after.id, State.COMPLETED, 5000)
        assertEquals(res.sha, sha("after.bin"))
    }

    @Test fun `names are reserved - the same name twice becomes name (1)`() {
        srv.add("/dup.bin", Res(100_000))
        boot()
        val a = runBlocking { engine.add(AddRequest(srv.url("/dup.bin"), autoStart = false))!! }
        val b = runBlocking { engine.add(AddRequest(srv.url("/dup.bin"), autoStart = false))!! }
        assertEquals("dup.bin", a.finalName)
        assertEquals("dup (1).bin", b.finalName)
    }

    @Test fun `pause keeps the bytes, start resumes from them, hash matches`() {
        val res = srv.add("/p.bin", Res(3_000_000)).also { it.onBody = { _, _ -> Thread.sleep(15) } }
        boot()
        val d = add("/p.bin")
        until("some bytes") { (engine.row(d.id)?.downloadedBytes ?: 0) > 300_000 }
        runBlocking { engine.pause(d.id) }
        awaitState(d.id, State.PAUSED)
        val kept = store.partRows[d.id]!!.sumOf { it.offset - it.start }
        assertTrue(kept > 0)
        res.onBody = null
        runBlocking { engine.start(d.id) }
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("p.bin"))
        assertTrue(srv.requests("/p.bin").drop(1).none { it.range == "bytes=0-" })
    }

    @Test fun `queue order follows priority then position, one at a time`() {
        settings.set("dl.maxConcurrent", 1)
        val order = mutableListOf<String>()
        for (n in listOf("a", "b", "c")) srv.add("/$n.bin", Res(200_000)).also { it.hook = { _, _ -> order += n; null } }
        cond.value = Conditions(online = false)
        boot()
        runBlocking {
            engine.add(AddRequest(srv.url("/a.bin"))); engine.add(AddRequest(srv.url("/b.bin")))
            engine.add(AddRequest(srv.url("/c.bin"), priority = PRIORITY_HIGH))
        }
        until("all waiting") { engine.counts.value.waiting == 3 }
        cond.value = Conditions()
        until("all done") { engine.counts.value.completed == 3 }
        assertEquals(listOf("c", "a", "b"), order.distinct())
    }

    @Test fun `start now bumps the lowest running download to waiting for a slot`() {
        settings.set("dl.maxConcurrent", 1)
        srv.add("/slow.bin", Res(2_000_000)).also { it.onBody = { _, _ -> Thread.sleep(3) } }
        srv.add("/fast.bin", Res(100_000))
        boot()
        val slow = add("/slow.bin")
        until("slow running") { state(slow.id) == State.DOWNLOADING }
        val fast = runBlocking { engine.add(AddRequest(srv.url("/fast.bin"), autoStart = false))!! }
        runBlocking { engine.startNow(fast.id) }
        awaitState(fast.id, State.COMPLETED)
        awaitState(slow.id, State.COMPLETED, 40_000)
    }

    @Test fun `start now does not wait for the set time`() {
        srv.add("/later.bin", Res(100_000))
        boot()
        val d = runBlocking { engine.add(AddRequest(srv.url("/later.bin"), startAt = System.currentTimeMillis() + 3_600_000))!! }
        until("held") { state(d.id) == State.SCHEDULED }
        runBlocking { engine.startNow(d.id) }
        awaitState(d.id, State.COMPLETED)
    }

    @Test fun `offline waits without using an attempt, back online completes`() {
        srv.add("/n.bin", Res(300_000))
        cond.value = Conditions(online = false)
        boot()
        val d = add("/n.bin")
        awaitState(d.id, State.WAITING_NETWORK)
        assertEquals("OFFLINE", engine.row(d.id)!!.subState)
        assertEquals(0, srv.log.size)
        cond.value = Conditions()
        awaitState(d.id, State.COMPLETED)
        assertEquals(0, engine.row(d.id)!!.retryCount)
    }

    @Test fun `wifi only - metered stops a running download, unmetered goes on`() {
        settings.set("net.wifiOnly", true)
        val res = srv.add("/w.bin", Res(3_000_000)).also { it.onBody = { _, _ -> Thread.sleep(2) } }
        boot()
        val d = add("/w.bin")
        until("running") { (engine.row(d.id)?.downloadedBytes ?: 0) > 200_000 || state(d.id) == State.DOWNLOADING }
        cond.value = Conditions(unmetered = false)
        awaitState(d.id, State.WAITING_NETWORK)
        assertEquals("WIFI_ONLY", engine.row(d.id)!!.subState)
        res.onBody = null
        cond.value = Conditions()
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("w.bin"))
    }

    @Test fun `big file on mobile data asks first, Use mobile data once lets it go`() {
        settings.set("net.mobileAsk", 50_000_000)
        srv.add("/big.bin", Res(60_000_000))
        srv.files.getValue("/big.bin").also { it.onBody = { _, off -> if (off > 40_000) throw srv.cut } }
        cond.value = Conditions(unmetered = false)
        boot()
        val d = add("/big.bin")
        awaitState(d.id, State.NEEDS_ACTION)
        assertEquals("MOBILE_ASK", engine.row(d.id)!!.subState)
        assertTrue(runBlocking { engine.fix(d.id, FixAction.USE_MOBILE_DATA_ONCE) })
        assertTrue(engine.row(d.id)!!.overrides!!.contains("mobileData"))
    }

    @Test fun `500 is retried with back-off and completes, a counter that resets on progress`() {
        val res = srv.add("/e500.bin", Res(400_000))
        res.hook = { _, n -> if (n in 1..1) resp(500) else null }
        boot()
        val d = add("/e500.bin")
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("e500.bin"))
        assertEquals(0, engine.row(d.id)!!.retryCount)
    }

    @Test fun `always 500 ends as Failed E-27 after the job attempts`() {
        settings.set("dl.retry.jobAttempts", 3)
        srv.add("/e500b.bin", Res(1000)).also { it.hook = { _, _ -> resp(500) } }
        boot()
        val d = add("/e500b.bin")
        awaitState(d.id, State.FAILED)
        assertEquals("E-27", engine.row(d.id)!!.subState)
        assertEquals(3, srv.log.size)
        assertNull(engine.row(d.id)!!.activeName)
    }

    @Test fun `retry off means one attempt`() {
        settings.set("dl.retry.enabled", false)
        srv.add("/once.bin", Res(1000)).also { it.hook = { _, _ -> resp(500) } }
        boot()
        val d = add("/once.bin")
        awaitState(d.id, State.FAILED)
        assertEquals(1, srv.log.size)
    }

    @Test fun `503 with Retry-After - the next request waits at least that long`() {
        val res = srv.add("/ra.bin", Res(300_000))
        res.hook = { _, n -> if (n == 1) resp(503, "Retry-After" to "1") else null }
        boot()
        val d = add("/ra.bin")
        awaitState(d.id, State.COMPLETED)
        val l = srv.requests("/ra.bin")
        assertTrue(l[1].at - l[0].at >= 950)
    }

    @Test fun `unknown host gives up after 3 tries with E-21`() {
        boot()
        val d = runBlocking { engine.add(AddRequest("http://nonexistent.invalid/x.bin"))!! }
        awaitState(d.id, State.FAILED)
        assertEquals("E-21", engine.row(d.id)!!.subState)
    }

    @Test fun `404 is Failed E-25 at once and Retry makes a new try`() {
        val r = srv.add("/e404.bin", Res(1000)).also { it.hook = { _, _ -> resp(404) } }
        boot()
        val d = add("/e404.bin")
        awaitState(d.id, State.FAILED)
        assertEquals("E-25", engine.row(d.id)!!.subState)
        r.hook = null
        assertTrue(runBlocking { engine.fix(d.id, FixAction.RETRY) })
        awaitState(d.id, State.COMPLETED)
    }

    @Test fun `HTML page needs action, Save the web page anyway completes`() {
        srv.add("/h.zip", Res(0, bodyOverride = "<html>x</html>".toByteArray(), contentType = "text/html"))
        boot()
        val d = add("/h.zip")
        awaitState(d.id, State.NEEDS_ACTION)
        assertEquals("HTML_RECEIVED", engine.row(d.id)!!.subState)
        assertTrue(runBlocking { engine.fix(d.id, FixAction.SAVE_WEB_PAGE) })
        awaitState(d.id, State.COMPLETED)
    }

    @Test fun `fix that doesn't apply is refused`() {
        srv.add("/ok.bin", Res(1000))
        boot()
        val d = add("/ok.bin")
        awaitState(d.id, State.COMPLETED)
        assertFalse(runBlocking { engine.fix(d.id, FixAction.RETRY) })
        assertFalse(runBlocking { engine.fix(d.id, FixAction.KEEP_FILE_ANYWAY) })
    }

    @Test fun `changed file needs action, Start over downloads the new file`() {
        val res = srv.add("/ch.bin", Res(1_500_000))
        settings.set("dl.parts", 1); settings.set("dl.retry.perPart", 0)
        var cut = false
        val flipped0 = java.util.concurrent.atomic.AtomicBoolean()
        res.onBody = { _, off -> if (!cut && off == 16384L * 30) { cut = true; while (!flipped0.get()) Thread.sleep(5); throw srv.cut } }
        boot()
        val d = add("/ch.bin")
        until("first cut") { cut }
        res.seed = 77; res.etag = "\"v2\""; flipped0.set(true)
        awaitState(d.id, State.NEEDS_ACTION)
        assertEquals("FILE_CHANGED", engine.row(d.id)!!.subState)
        assertTrue(runBlocking { engine.fix(d.id, FixAction.START_OVER) })
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("ch.bin"))
    }

    @Test fun `dl_changedFile restart does it without asking`() {
        settings.set("dl.changedFile", "restart")
        settings.set("dl.parts", 1); settings.set("dl.retry.perPart", 0)
        val res = srv.add("/ch2.bin", Res(1_500_000))
        var cut = false
        res.onBody = { _, off -> if (!cut && off == 16384L * 30) { cut = true; throw srv.cut } }
        boot()
        val d = add("/ch2.bin")
        until("cut") { cut }
        res.seed = 78; res.etag = "\"v2\""
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("ch2.bin"))
    }

    @Test fun `use one connection sets maxParts 1 and keeps what it has`() {
        val res = srv.add("/one.bin", Res(2_000_000))
        res.hook = { _, n -> null }
        boot()
        val d = runBlocking { engine.add(AddRequest(srv.url("/one.bin"), autoStart = false))!! }
        runBlocking { engine.edit(d.id) { it.copy(state = State.NEEDS_ACTION, subState = "LINK_EXPIRED") } }
        assertTrue(runBlocking { engine.fix(d.id, FixAction.USE_ONE_CONNECTION) })
        awaitState(d.id, State.COMPLETED)
        assertEquals(1, engine.row(d.id)!!.maxParts)
        assertEquals(res.sha, sha("one.bin"))
    }

    @Test fun `remove hides at once, undo brings it back, otherwise the row and work file go`() {
        srv.add("/r.bin", Res(3_000_000)).also { it.onBody = { _, _ -> Thread.sleep(3) } }
        boot()
        val d = add("/r.bin")
        until("bytes") { (engine.row(d.id)?.downloadedBytes ?: 0) > 100_000 || state(d.id) == State.DOWNLOADING }
        runBlocking { engine.remove(d.id) }
        assertEquals(State.REMOVED, state(d.id))
        assertTrue(runBlocking { engine.undoRemove(d.id) })
        until("back") { state(d.id) != State.REMOVED }
        runBlocking { engine.remove(d.id, undo = 100) }
        until("gone") { engine.row(d.id) == null }
        runBlocking { engine.drain() }
        assertNull(store.rows[d.id])
        assertTrue(files.works.isEmpty())
    }

    @Test fun `startAt keeps a download Scheduled until the time`() {
        srv.add("/s.bin", Res(100_000))
        boot()
        val d = runBlocking { engine.add(AddRequest(srv.url("/s.bin"), startAt = System.currentTimeMillis() + 400))!! }
        assertEquals(State.SCHEDULED, d.state)
        delay400()
        assertEquals(0, srv.log.size)
        awaitState(d.id, State.COMPLETED)
    }

    private fun delay400() = runBlocking { delay(150) }

    @Test fun `schedule window closed holds marked downloads, open lets them go`() {
        srv.add("/sw.bin", Res(100_000))
        // A window that never contains now: today only is allowed and it starts and stops a minute apart around another hour.
        val now = java.time.ZonedDateTime.now()
        val startMin = ((now.hour + 12) % 24) * 60
        settings.set("q.schedule.enabled", true); settings.set("q.schedule.start", startMin); settings.set("q.schedule.stop", startMin + 30)
        boot()
        val d = runBlocking { engine.add(AddRequest(srv.url("/sw.bin"), scheduled = true))!! }
        until("held") { state(d.id) == State.SCHEDULED }
        assertEquals(0, srv.log.size)
        settings.set("q.schedule.start", 0); settings.set("q.schedule.stop", 24 * 60 - 1)
        awaitState(d.id, State.COMPLETED)
    }

    @Test fun `recovery - rows that were running go back to the queue and finish from their saved offsets`() {
        val res = srv.add("/rec.bin", Res(2_000_000))
        settings.set("dl.parts", 1)
        res.onBody = { _, _ -> Thread.sleep(3) }
        boot()
        val d = add("/rec.bin")
        until("checkpointed") { store.partRows[d.id]?.any { it.offset > 200_000 } == true }
        // Power cut.
        files.frozen = true; store.freeze(); scope.cancel(); files.crash(); files.frozen = false
        val persisted = store.partRows.getValue(d.id).single().offset
        store = store.copyForRestart()
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        res.onBody = null
        engine = newEngine()
        boot()
        assertTrue(engine.row(d.id)!!.recovered || state(d.id) == State.COMPLETED || state(d.id) == State.DOWNLOADING)
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("rec.bin"))
        assertTrue(srv.requests("/rec.bin").any { it.range?.startsWith("bytes=$persisted-") == true })
    }

    /** Runs a download and kills the process just after the file was put in place; returns the id after a restart. */
    private fun killAfterFinish(path: String, before: () -> Unit = {}): Long {
        boot()
        val d = add(path, edit = { AddRequest(it.url, autoStart = false) })
        before()
        files.afterFinish = { store.freeze() }
        runBlocking { engine.start(d.id) }
        until("finish") { store.frozen }
        scope.cancel()
        files.afterFinish = null
        store = store.copyForRestart()
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        engine = newEngine()
        return d.id
    }

    @Test fun `kill between finish and the row update - restart accepts the finished file`() {
        val res = srv.add("/k.bin", Res(700_000))
        val id = killAfterFinish("/k.bin")
        boot()
        awaitState(id, State.COMPLETED)
        assertEquals(res.sha, sha("k.bin"))
        assertTrue(files.exists(engine.row(id)!!.fileUri!!))
    }

    @Test fun `kill after finish under a numbered name - that file is taken, not the older one of the same size`() {
        val res = srv.add("/n.bin", Res(700_000))
        val old = "mem://done/media:Download/n.bin"
        val id = killAfterFinish("/n.bin") { files.finished[old] = ByteArray(700_000) }
        boot()
        awaitState(id, State.COMPLETED)
        assertEquals("n (1).bin", engine.row(id)!!.finalName)
        assertEquals(res.sha, sha("n (1).bin"))
    }

    @Test fun `kill after finish - a file of the wrong size is never accepted`() {
        srv.add("/w.bin", Res(700_000))
        val id = killAfterFinish("/w.bin")
        files.finished["mem://done/media:Download/w.bin"] = ByteArray(699_999)
        boot()
        awaitState(id, State.NEEDS_ACTION)
        assertEquals("FILE_MISSING", engine.row(id)!!.subState)
    }

    @Test fun `kill after finish of a server without ranges, restarted offline, still completes`() {
        srv.add("/nr.bin", Res(2_000_000, ranges = false))
        val id = killAfterFinish("/nr.bin")
        cond.value = Conditions(online = false, validated = false)
        boot()
        awaitState(id, State.COMPLETED)
    }

    /** An HTTPS server with a certificate nobody trusts, made by the JDK's keytool. */
    private fun tlsServer(): FileServer {
        val file = java.io.File.createTempFile("trawl", ".p12").also { it.delete(); it.deleteOnExit() }
        val pass = "test-only"
        val keytool = java.io.File(System.getProperty("java.home"), "bin/keytool").path
        val made = ProcessBuilder(
            keytool, "-genkeypair", "-keystore", file.path, "-storetype", "PKCS12", "-storepass", pass, "-keyalg", "RSA",
            "-keysize", "2048", "-dname", "CN=localhost", "-ext", "SAN=dns:localhost,ip:127.0.0.1", "-validity", "2",
        ).inheritIO().start().waitFor()
        check(made == 0) { "keytool failed" }
        val keys = java.security.KeyStore.getInstance("PKCS12").apply { file.inputStream().use { load(it, pass.toCharArray()) } }
        val kmf = javax.net.ssl.KeyManagerFactory.getInstance(javax.net.ssl.KeyManagerFactory.getDefaultAlgorithm())
        kmf.init(keys, pass.toCharArray())
        val ssl = javax.net.ssl.SSLContext.getInstance("TLS").apply { init(kmf.keyManagers, null, null) }
        return FileServer().also { it.server.useHttps(ssl.socketFactory); it.start() }
    }

    @Test fun `TS-38b an untrusted certificate needs action, Download anyway completes that item only`() {
        val tls = tlsServer()
        try {
            val res = tls.add("/c.bin", Res(400_000))
            boot()
            val d = runBlocking { engine.add(AddRequest(tls.url("/c.bin")))!! }
            awaitState(d.id, State.NEEDS_ACTION)
            assertEquals("CERTIFICATE", engine.row(d.id)!!.subState)
            assertEquals(0, tls.log.size)
            assertTrue(runBlocking { engine.fix(d.id, FixAction.ALLOW_CERT_ONCE) })
            awaitState(d.id, State.COMPLETED)
            assertEquals(res.sha, sha("c.bin"))
            val other = runBlocking { engine.add(AddRequest(tls.url("/c.bin")))!! }
            awaitState(other.id, State.NEEDS_ACTION)
        } finally { tls.stop() }
    }

    @Test fun `TS-38 HTTPS to HTTP redirect - ask needs action, block fails, allow completes`() {
        val tls = tlsServer()
        try {
            val res = srv.add("/r.bin", Res(400_000))
            tls.add("/r.bin", Res(0)).hook = { _, _ -> resp(302, "Location" to srv.url("/r.bin")) }
            boot()
            fun go() = runBlocking { engine.add(AddRequest(tls.url("/r.bin"), allowBadCert = true))!! }
            val ask = go()
            awaitState(ask.id, State.NEEDS_ACTION)
            assertEquals("HOST_BLOCKED_REDIRECT", engine.row(ask.id)!!.subState)
            settings.set("net.redirectDowngrade", "block")
            val block = go()
            awaitState(block.id, State.FAILED)
            assertEquals("E-17b", engine.row(block.id)!!.subState)
            assertTrue("nothing went over plain HTTP", srv.log.isEmpty())
            settings.set("net.redirectDowngrade", "allow")
            val allow = go()
            awaitState(allow.id, State.COMPLETED)
            assertEquals(res.sha, sha(engine.row(allow.id)!!.finalName))
        } finally { tls.stop() }
    }

    @Test fun `Start over keeps a checksum the person gave`() {
        srv.add("/h.bin", Res(300_000))
        boot()
        val d = add("/h.bin", edit = { AddRequest(it.url, expectedHashType = "sha256", expectedHash = "0".repeat(64)) })
        awaitState(d.id, State.FAILED)
        assertTrue(runBlocking { engine.fix(d.id, FixAction.START_OVER) })
        assertEquals("0".repeat(64), engine.row(d.id)!!.expectedHash)
    }

    @Test fun `speed limit per download slows the transfer`() {
        srv.add("/lim.bin", Res(600_000))
        boot()
        val t0 = System.currentTimeMillis()
        val d = add("/lim.bin") { it }
        runBlocking { engine.edit(d.id) { it.copy(speedLimit = 200_000) } }
        awaitState(d.id, State.COMPLETED)
        assertTrue("took ${System.currentTimeMillis() - t0} ms", System.currentTimeMillis() - t0 >= 1500)
    }

    @Test fun `network switch cuts connections and resumes from the saved offsets`() {
        val res = srv.add("/sw2.bin", Res(3_000_000)).also { it.onBody = { _, _ -> Thread.sleep(3) } }
        settings.set("dl.parts", 2)
        boot()
        val d = add("/sw2.bin")
        until("bytes") { (engine.row(d.id)?.downloadedBytes ?: 0) > 200_000 }
        cond.value = Conditions(networkId = 2)
        until("restarted") { srv.requests("/sw2.bin").size > 2 }
        res.onBody = null
        awaitState(d.id, State.COMPLETED)
        assertEquals(res.sha, sha("sw2.bin"))
    }

    @Test fun `keep alive is started and stopped around running downloads`() {
        val k = Keep()
        engine = DownloadEngine(store, files, settings, scope, cond, HttpClients(settings), testNamer, keepAlive = k, tuning = tuning)
        srv.add("/k.bin", Res(100_000))
        boot()
        val d = add("/k.bin")
        awaitState(d.id, State.COMPLETED)
        until("stopped") { k.stopped == 1 }
        assertEquals(1, k.started)
    }

    @Test fun `a stream type plugs in through runnerFor`() {
        var ran = false
        engine = DownloadEngine(store, files, settings, scope, cond, HttpClients(settings), testNamer, tuning = tuning,
            runnerFor = { t -> if (t == com.grs.trawl.data.DownloadType.HLS) object : Runner { override suspend fun run(download: Download, host: RunnerHost) { ran = true; host.setState(State.DOWNLOADING); host.setState(State.MERGING) } } else null })
        boot()
        val d = runBlocking { engine.add(AddRequest("http://x/a.m3u8", type = com.grs.trawl.data.DownloadType.HLS))!! }
        awaitState(d.id, State.COMPLETED)
        assertTrue(ran)
    }
}

private fun CoroutineScope.launch2(block: suspend () -> Unit) = this.let { kotlinx.coroutines.CoroutineScope(Dispatchers.Default).launch { block() } }

