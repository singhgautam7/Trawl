package com.grs.trawl.engine

import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Rule
import org.junit.rules.Timeout
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals

val testNamer: NamePicker = { it.finalUrl.substringAfterLast('/').substringBefore('?').ifEmpty { "download" } }

/** A runner with in-memory storage and a local server. */
open class RunnerBase {
    val srv = FileServer().start()
    val settings = TestSettings().fastRetries().also { it.set("dl.minPartSize", 262144) }
    var store = MemStore()
    var files = MemFiles()
    var tuning = RunnerTuning(minRetryMs = 1, splitMinBytes = 1L shl 20, checkpointMs = 30, progressMs = 20)
    val clients by lazy { HttpClients(settings) }
    var gate = HostGate(store, settings, System::currentTimeMillis)
    fun runner() = HttpRunner(store, files, settings, clients, gate, Prober(testNamer, System::currentTimeMillis), tuning = tuning)

    @get:Rule val timeout: Timeout = Timeout(60, TimeUnit.SECONDS)

    @After fun stop() = srv.stop()

    fun add(path: String, name: String = path.substringAfterLast('/'), edit: (Download) -> Download = { it }): Long = runBlocking {
        store.insert("media:Download") { edit(newDownload(srv.url(path), name)) }.id
    }

    /** Runs the runner once and returns the error it ended with, or null. */
    fun runOnce(id: Long, host: TestHost = TestHost(store, id)): TrawlError? = runBlocking {
        try { runner().run(store.rows.getValue(id).copy(state = State.PROBING), host); null } catch (e: TrawlError) { e }
    }

    fun row(id: Long) = store.rows.getValue(id)
    fun assertDone(id: Long, res: Res, name: String = row(id).finalName) {
        val got = files.result(name) ?: error("no finished file $name; row ${row(id)}")
        assertEquals(res.sha, files.sha(got))
    }
}
