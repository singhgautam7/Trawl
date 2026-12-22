package com.grs.trawl.streams

import com.grs.trawl.channel.FixAction
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.State
import com.grs.trawl.engine.AddRequest
import com.grs.trawl.engine.Conditions
import com.grs.trawl.engine.DownloadEngine
import com.grs.trawl.engine.HttpClients
import com.grs.trawl.engine.testNamer
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The runner inside the real engine: the states it walks through must be ones the engine allows. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class StreamEngineTest : StreamRig() {
    private val crashes = mutableListOf<Throwable>()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default + CoroutineExceptionHandler { _, e -> crashes += e })

    @After fun stopEngine() {
        scope.cancel()
        assertEquals(emptyList<Throwable>(), crashes)
    }

    private val engine by lazy {
        DownloadEngine(
            store, files, settings, scope, MutableStateFlow(Conditions()), HttpClients(settings), testNamer,
            runnerFor = { if (it == DownloadType.HTTP) null else runner() },
        ).also { it.start() }
    }

    private suspend fun until(id: Long, state: State) {
        while (engine.row(id)?.state != state) delay(5)
    }

    private suspend fun add(path: String): Long {
        engine.awaitReady()
        return engine.add(AddRequest(srv.url(path), type = DownloadType.HLS, folderUri = folder.path))!!.id
    }

    @Test fun aMissingPieceWaitsForThePersonAndThenMerges() = runBlocking {
        serve("/m/s0.ts", fixture("ts/s0.ts"))
        serve("/m/index.m3u8", media(seg("s0.ts"), seg("s1.ts")))
        val id = add("/m/index.m3u8")
        until(id, State.NEEDS_ACTION)
        assertEquals("MISSING_SEGMENTS", engine.row(id)!!.subState)
        engine.fix(id, FixAction.MERGE_WHAT_WE_HAVE)
        until(id, State.COMPLETED)
        assertEquals("m.mp4", engine.row(id)!!.finalName)
        assertEquals("gaps", engine.row(id)!!.warnings)
        assertEquals(listOf("m.mp4"), saved())
    }

    @Test fun pauseInTheMiddleOfTheJoinThenResume() = runBlocking {
        serveFixtures("/show", "ts")
        var id = 0L
        var held = true
        onStep = { if (it == "work file" && held) { held = false; runBlocking { engine.pause(id) } } }
        engine.awaitReady()
        id = add("/show/index.m3u8")
        until(id, State.PAUSED)
        engine.start(id)
        until(id, State.COMPLETED)
        assertEquals(listOf("show.mp4"), saved())
        assertEquals(1, requested("/show/s0.ts"))
    }

    @Test fun soundThatDoesNotFitFailsAndSaveAsTsFinishes() = runBlocking {
        serveFixtures("/mp3", "mp3")
        settings.set("st.tsFallback", false)
        val id = add("/mp3/index.m3u8")
        until(id, State.FAILED)
        assertEquals("E-51", engine.row(id)!!.subState)
        engine.fix(id, FixAction.SAVE_AS_TS)
        until(id, State.COMPLETED)
        assertEquals(listOf("mp3.ts"), saved())
    }
}
