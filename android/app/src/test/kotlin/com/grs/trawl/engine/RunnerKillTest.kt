package com.grs.trawl.engine

import com.grs.trawl.data.State
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import kotlin.random.Random

/** R-FILE-4 and R-REC-1: a process that dies at any moment leaves a file that resumes to the same bytes. */
class RunnerKillTest : RunnerBase() {
    @Volatile private var firstError: Exception? = null

    private fun killAndResume(seed: Int, parts: Int, size: Int): Boolean {
        settings.set("dl.parts", parts)
        val res = srv.add("/kill$seed.bin", Res(size, seed = seed + 10))
        res.onBody = { _, _ -> Thread.sleep(3) }
        val id = add("/kill$seed.bin")
        val scope = CoroutineScope(Dispatchers.Default)
        val job = scope.launch {
            try { runner().run(store.rows.getValue(id), TestHost(store, id)) } catch (e: Exception) { if (e !is kotlinx.coroutines.CancellationException) firstError = e }
        }
        runBlocking { delay(Random(seed).nextLong(80, 500)) }
        val finishedFirst = job.isCompleted
        // Power cut: nothing more reaches the store or the disk, then the unflushed bytes are lost.
        files.frozen = true
        store.freeze()
        runBlocking { job.cancelAndJoin() }
        files.crash()
        files.frozen = false
        if (finishedFirst) { firstError?.let { throw AssertionError("first run failed: $it", it) }; assertDone(id, res); return false }
        store = store.copyForRestart()
        gate = HostGate(store, settings, System::currentTimeMillis)
        res.onBody = null
        val persisted = runBlocking { store.parts(id) }
        val r = runOnce(id)
        // The cut can fall after the file was put in place and before the row said so: the file is there and complete.
        if (r?.id == "E-40" && files.result("kill$seed.bin") != null) { assertDone(id, res); return false }
        assertNull("resume must not fail", r)
        assertDone(id, res)
        return persisted.any { it.offset > it.start }
    }

    @Test fun `R-FILE-4 kill at random points with several parts, the result has the same SHA-256`() {
        var resumedMidway = 0
        for (seed in 0 until 8) {
            tearDownServerState()
            if (killAndResume(seed, parts = 4, size = 3_000_000)) resumedMidway++
        }
        assertTrue("some kills must land after a checkpoint", resumedMidway > 0)
    }

    @Test fun `R-FILE-4 kill at random points with one part`() {
        for (seed in 20 until 26) { tearDownServerState(); killAndResume(seed, parts = 1, size = 2_000_000) }
    }

    @Test fun `R-FILE-4 kill with dynamic split in flight`() {
        tuning = RunnerTuning(minRetryMs = 1, splitMinBytes = 262144, checkpointMs = 20, progressMs = 20)
        for (seed in 40 until 46) { tearDownServerState(); killAndResume(seed, parts = 2, size = 3_000_000) }
    }

    private fun tearDownServerState() {
        files = MemFiles()
        store = MemStore()
        gate = HostGate(store, settings, System::currentTimeMillis)
    }
}
