package com.grs.trawl.torrent

import android.content.Intent
import android.net.Uri
import android.os.Process
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.grs.trawl.engine.LiveParts
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.MainActivity
import com.grs.trawl.channel.TorrentSpec
import com.grs.trawl.channel.TorrentsApiImpl
import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.Collections
import kotlin.random.Random
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.libtorrent4j.SessionManager
import org.libtorrent4j.SessionParams
import org.libtorrent4j.SettingsPack
import org.libtorrent4j.TorrentInfo
import org.libtorrent4j.swig.settings_pack.bool_types

/**
 * A swarm on loopback: another libtorrent session in this process seeds generated files and Trawl downloads them.
 * No tracker, DHT or other host is ever contacted.
 *
 * `-e phase 1` then `-e phase 2`, as two runs, show that a new process goes on from the resume data.
 */
@RunWith(AndroidJUnit4::class)
class SwarmTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext
    private val phase = InstrumentationRegistry.getArguments().getString("phase")
    private val work = File(app.filesDir, "swarm-test")
    private val peers = ArrayList<SessionManager>()
    private lateinit var core: Core
    private val api = TorrentsApiImpl(app) { torrents(app) }

    @Before fun setUp() = runBlocking {
        torrentTimes = TorrentTimes(metadataMs = 8_000, saveMs = 1_000, tickMs = 100, shareMs = 200)
        core = Graph.core()
        core.settings.set("tr.discovery", emptyList<String>()) // loopback only
        core.settings.set("tr.seed", false)
        core.settings.set("tr.seedWifiOnly", false)
        core.settings.set("dl.speedLimit", 0)
        // On screen, so Android lets the downloads run.
        instrumentation.startActivitySync(Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        if (phase != "2") {
            core.engine.snapshot().forEach { core.engine.remove(it.id, deleteFile = true, undo = 0) }
            await("an empty list") { core.engine.snapshot().isEmpty() }
            work.deleteRecursively()
        }
        work.mkdirs()
        Unit
    }

    @After fun tearDown() = runBlocking {
        peers.forEach { it.stop() }
        core.engine.snapshot().forEach { core.engine.remove(it.id, deleteFile = true, undo = 0) }
        await("an empty list") { core.engine.snapshot().isEmpty() }
    }

    // ── the other side ───────────────────────────────────────────────────

    private fun bytes(name: String, size: Int) = Random(name.hashCode()).nextBytes(size)

    private class Made(val info: TorrentInfo, val file: ByteArray, val dir: File, val data: Map<String, ByteArray>) {
        val hash: String = info.infoHash().toHex()
    }

    /** Files under `work/<seed>/<name>` and the torrent for them. */
    private fun make(name: String, files: Map<String, Int>): Made {
        val parent = File(work, "seed").apply { mkdirs() }
        val data = files.mapValues { (path, size) -> bytes(path, size) }
        data.forEach { (path, b) -> File(parent, path).apply { parentFile!!.mkdirs() }.writeBytes(b) }
        val file = torrentBytes(name, data)
        return Made(TorrentInfo(file), file, parent, data)
    }

    /** Written by hand: a plain version 1 torrent. libtorrent4j's TorrentBuilder corrupts the heap now and then. */
    private fun torrentBytes(name: String, files: Map<String, ByteArray>): ByteArray {
        val out = ByteArrayOutputStream()
        fun raw(s: String) = out.write(s.toByteArray())
        fun text(s: String) = raw("${s.toByteArray().size}:$s")
        val all = ByteArrayOutputStream().apply { files.values.forEach { write(it) } }.toByteArray()
        val sha = MessageDigest.getInstance("SHA-1")
        raw("d4:infod")
        if (files.keys.singleOrNull() == name) {
            raw("6:lengthi${all.size}e")
        } else {
            raw("5:filesl")
            for ((path, b) in files) {
                raw("d6:lengthi${b.size}e4:pathl")
                path.removePrefix("$name/").split('/').forEach(::text)
                raw("ee")
            }
            raw("e")
        }
        raw("4:name")
        text(name)
        raw("12:piece lengthi${PIECE}e6:pieces${(all.size + PIECE - 1) / PIECE * 20}:")
        for (at in all.indices step PIECE) {
            sha.update(all, at, minOf(PIECE, all.size - at))
            out.write(sha.digest())
        }
        raw("ee")
        return out.toByteArray()
    }

    private fun peer(port: Int = 0): SessionManager {
        val pack = SettingsPack()
        for (off in listOf(bool_types.enable_dht, bool_types.enable_lsd, bool_types.enable_upnp, bool_types.enable_natpmp)) {
            pack.setBoolean(off.swigValue(), false)
        }
        pack.listenInterfaces("127.0.0.1:$port")
        val session = SessionManager(false)
        session.start(SessionParams(pack))
        peers += session
        return session
    }

    private fun seed(made: Made, port: Int = 0, uploadLimit: Int = 0): String {
        val session = peer(port)
        session.download(made.info, made.dir)
        runBlocking { await("the seeder") { session.find(made.info.infoHash())?.status()?.isSeeding == true && session.swig().listen_port() > 0 } }
        // The torrent's own limit: the session's does not apply to peers on the local network.
        if (uploadLimit > 0) session.find(made.info.infoHash()).uploadLimit = uploadLimit
        return "magnet:?xt=urn:btih:${made.hash}&dn=${made.info.name()}&x.pe=127.0.0.1:${session.swig().listen_port()}"
    }

    // ── helpers ──────────────────────────────────────────────────────────

    private suspend fun await(what: String, ms: Long = 30_000, done: suspend () -> Boolean) {
        try {
            withTimeout(ms) { while (!done()) delay(100) }
        } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
            throw AssertionError("Timed out waiting for $what. Rows: " + core.engine.snapshot().map { "${it.state} ${it.subState} ${it.downloadedBytes}/${it.totalSize}" })
        }
    }

    private fun row(id: Long): Download = core.engine.row(id)!!
    private suspend fun done(id: Long) = await("row $id to finish") { row(id).state == State.COMPLETED }

    private suspend fun add(source: String, files: List<Long>? = null): Long {
        val result = api.add(TorrentSpec(source, startNow = true, scheduled = false, fileIndexes = files))
        assertTrue("add: ${result.errorId}", result.ok)
        return result.id!!
    }

    private fun read(uri: String) = app.contentResolver.openInputStream(Uri.parse(uri))!!.use { it.readBytes() }

    // ── tests ────────────────────────────────────────────────────────────

    @Test fun oneOfThreeFilesArrivesAloneAndRemoveDeletesOnlyIt() = runBlocking {
        assumeTrue(phase == null)
        val made = make("Set", mapOf("Set/a.bin" to 900_000, "Set/sub/b.bin" to 700_000, "Set/c.bin" to 300_000))
        val meta = api.open(seed(made))
        assertEquals(null, meta.errorId)
        assertEquals("Set", meta.name)
        assertEquals(3, meta.files.size)
        val b = meta.files.first { it.path.endsWith("b.bin") }

        // A file of the person's in the folder the torrent would use: the torrent takes another one.
        val folder = core.files.child(core.files.folderFor("torrent"), "Set")
        val own = core.files.openWork(row0(folder, "mine.txt")).use { it.writeAt(0, byteArrayOf(1, 2), 2); it.uri }
        val mine = core.files.finish(row0(folder, "mine.txt").copy(fileUri = own), false).uri

        val id = add(meta.source, listOf(b.index))
        done(id)
        val row = row(id)
        assertEquals("Set (1)", row.finalName)
        assertEquals(700_000L, row.totalSize)
        assertArrayEquals(made.data.getValue("Set/sub/b.bin"), read(row.fileUri!!))
        val hash = made.hash
        assertFalse(torrents(app).privateDir(hash).exists())
        assertFalse("no sharing unless asked", torrents(app).core.db.torrents().get(id)!!.sharing)
        await("the session to stop") { !torrents(app).session.isRunning }

        core.engine.remove(id, deleteFile = true, undo = 0)
        await("the file to go") { !core.files.exists(row.fileUri!!) }
        assertTrue(core.files.exists(mine))
        core.files.delete(mine)
        Unit
    }

    private fun row0(folder: String, name: String) =
        Download(url = "https://h/x", folderUri = folder, finalName = name, tempName = "$name.trawlpart", queuedAt = 0, addedAt = 0)

    @Test fun pauseKeepsBytesAndResumeDoesNotRecheck() = runBlocking {
        assumeTrue(phase == null)
        val made = make("big.bin", mapOf("big.bin" to 4_000_000))
        val id = add(seed(made, uploadLimit = 700_000))
        var shown = 0L
        val seen = launch(start = CoroutineStart.UNDISPATCHED) { core.engine.live.collect { if (it.id == id) shown = it.doneBytes } }
        await("some bytes") { row(id).downloadedBytes > 500_000 }
        core.engine.pause(id)
        core.engine.settle()
        seen.cancel()
        assertEquals(State.PAUSED, row(id).state)
        val kept = row(id).downloadedBytes
        assertTrue("paused at $kept, showed $shown", kept >= shown)
        assertTrue(kept in 500_000 until 4_000_000)
        assertTrue(torrents(app).core.db.torrents().get(id)!!.resume != null)
        val tint = LiveParts.fill(id)!!
        assertTrue(tint.toList().toString(), tint.size == 48 && tint.any { it == 100 } && tint.any { it == 0 })

        val states = Collections.synchronizedList(ArrayList<State>())
        val watch = launch(start = CoroutineStart.UNDISPATCHED) { core.engine.rowsChanged.collect { if (it.id == id) states += it.state } }
        var lowest = Long.MAX_VALUE
        val live = launch(start = CoroutineStart.UNDISPATCHED) { core.engine.live.collect { if (it.id == id && it.doneBytes > 0) lowest = minOf(lowest, it.doneBytes) } }
        core.engine.start(id)
        done(id)
        watch.cancel()
        live.cancel()
        assertFalse(states.toString(), State.VERIFYING in states)
        assertTrue("$lowest < $kept", lowest >= kept - 64 * 1024)
        assertNull(LiveParts.fill(id))
        assertArrayEquals(made.data.getValue("big.bin"), read(row(id).fileUri!!))
    }

    @Test fun sharesUpToTheRatioThenStopsAndDeletesThePrivateCopy() = runBlocking {
        assumeTrue(phase == null)
        core.settings.set("tr.seed", true)
        core.settings.set("tr.seedRatio", 1)
        val made = make("share.bin", mapOf("share.bin" to 1_500_000))
        val id = add(seed(made))
        done(id)
        val t = torrents(app)
        val hash = made.hash
        assertTrue(t.core.db.torrents().get(id)!!.sharing)
        assertTrue(t.privateDir(hash).exists())
        assertTrue(TorrentStates.sharing.containsKey(id))
        peers.removeAt(0).stop() // only Trawl has it now
        await("sharing to listen") { t.session.listenPort > 0 }

        val leech = peer()
        val out = File(work, "leech").apply { mkdirs() }
        leech.download("magnet:?xt=urn:btih:$hash&x.pe=127.0.0.1:${t.session.listenPort}", out, org.libtorrent4j.swig.torrent_flags_t())
        await("sharing to reach ratio 1", 60_000) { !t.core.db.torrents().get(id)!!.sharing }
        assertTrue(t.core.db.torrents().get(id)!!.uploaded >= 1_500_000)
        assertArrayEquals(made.data.getValue("share.bin"), File(out, "share.bin").readBytes())
        assertFalse(t.privateDir(hash).exists())
        assertFalse(TorrentStates.sharing.containsKey(id))
        assertEquals(State.COMPLETED, row(id).state)
    }

    @Test fun aTorrentFileOpensAndAMagnetNobodyHasEndsWithE55() = runBlocking {
        assumeTrue(phase == null)
        val made = make("f.bin", mapOf("f.bin" to 100_000))
        val folder = core.files.folderFor("torrent")
        val name = "swarm-test.torrent"
        val partial = core.files.openWork(row0(folder, name)).use { it.writeAt(0, made.file, made.file.size); it.uri }
        val saved = core.files.finish(row0(folder, name).copy(fileUri = partial), false)
        val meta = api.open(saved.uri)
        core.files.delete(saved.uri)
        assertEquals(null, meta.errorId)
        assertEquals(made.hash, meta.infoHash)
        assertEquals("E-58", api.open("magnet:?dn=nothing").errorId)
        assertEquals("E-55", api.open("magnet:?xt=urn:btih:" + "ab".repeat(20)).errorId)
        await("the session to stop") { !torrents(app).session.isRunning }
    }

    /** Ends by killing the process in the middle of a download. */
    @Test fun phaseOneDownloadsPartAndDies() = runBlocking {
        assumeTrue(phase == "1")
        val made = make("kill.bin", mapOf("kill.bin" to 6_000_000))
        val id = add(seed(made, port = PHASE_PORT, uploadLimit = 500_000))
        await("some bytes to be saved") { row(id).downloadedBytes > 1_500_000 }
        File(work, "kept").writeText("$id ${row(id).downloadedBytes}")
        Process.killProcess(Process.myPid())
    }

    @Test fun phaseTwoGoesOnWithoutARecheck() = runBlocking {
        assumeTrue(phase == "2")
        val (id, kept) = File(work, "kept").readText().split(' ').map { it.toLong() }
        val states = Collections.synchronizedList(ArrayList<State>())
        val watch = launch(start = CoroutineStart.UNDISPATCHED) { core.engine.rowsChanged.collect { if (it.id == id) states += it.state } }
        var lowest = Long.MAX_VALUE
        val live = launch(start = CoroutineStart.UNDISPATCHED) { core.engine.live.collect { if (it.id == id && it.doneBytes > 0) lowest = minOf(lowest, it.doneBytes) } }
        val made = make("kill.bin", mapOf("kill.bin" to 6_000_000))
        seed(made, port = PHASE_PORT, uploadLimit = 1_500_000)
        // The row went on before anyone was listening, and libtorrent waits a long while before it tries a peer
        // again. A pause and a start try at once; neither rechecks.
        core.engine.pause(id)
        core.engine.settle()
        core.engine.start(id)
        done(id)
        watch.cancel()
        live.cancel()
        assertFalse(states.toString(), State.VERIFYING in states)
        assertTrue("$lowest < $kept", lowest >= kept - 64 * 1024)
        assertArrayEquals(made.data.getValue("kill.bin"), read(row(id).fileUri!!))
    }

    private companion object {
        const val PHASE_PORT = 38_111
        const val PIECE = 64 * 1024
    }
}
