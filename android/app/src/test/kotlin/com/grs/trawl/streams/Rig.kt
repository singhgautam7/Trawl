package com.grs.trawl.streams

import com.grs.trawl.engine.FileStore
import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.Part
import com.grs.trawl.data.State
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.engine.FileServer
import com.grs.trawl.engine.HostGate
import com.grs.trawl.engine.HttpClients
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.Res
import com.grs.trawl.engine.RoomEngineStore
import com.grs.trawl.engine.RunnerHost
import com.grs.trawl.engine.TestSettings
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.engine.fastRetries
import com.grs.trawl.files.DiskFileStore
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import org.junit.rules.Timeout
import java.util.concurrent.TimeUnit

/** Small real media made with ffmpeg, shared with the instrumented test. */
fun fixture(path: String): ByteArray = File("src/androidTest/assets/streams/$path").readBytes()

fun media(vararg lines: String, sequence: Int = 0, end: Boolean = true) =
    "#EXTM3U\n#EXT-X-VERSION:6\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:$sequence\n" +
        lines.joinToString("\n") + if (end) "\n#EXT-X-ENDLIST\n" else "\n"

fun seg(uri: String) = "#EXTINF:2.0,\n$uri"

/** A runner over a real database, real files in a temporary folder and a local server. */
open class StreamRig {
    @get:Rule val tmp = TemporaryFolder()
    @get:Rule val timeout: Timeout = Timeout(60, TimeUnit.SECONDS)

    val srv = FileServer().start()
    val settings = TestSettings().fastRetries().apply {
        mapOf(
            "st.quality" to "ask", "st.audioLang" to "device", "st.subtitles" to "all", "st.subtitlesNextToVideo" to true,
            "st.container" to "mp4", "st.tsFallback" to true, "st.parallel" to 3, "st.missingSegment" to "ask",
            "st.keepSegments" to false, "fs.keepEmoji" to true, "fs.mediaLibrary" to "show", "fs.useTypeFolders" to false,
            "fs.defaultFolder" to "", "fs.typeFolder.subtitles" to "",
        ).forEach { (k, v) -> set(k, v) }
    }
    lateinit var db: TrawlDb
    lateinit var store: RoomEngineStore
    lateinit var files: DiskFileStore
    lateinit var folder: File
    lateinit var work: File
    val notes = CopyOnWriteArrayList<Live>()
    @Volatile var onStep: (String) -> Unit = {}
    @Volatile var onProgress: (Live) -> Unit = {}

    @Before fun open() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        db = Room.inMemoryDatabaseBuilder(ctx, TrawlDb::class.java).allowMainThreadQueries().build()
        store = RoomEngineStore(db)
        folder = tmp.newFolder("dl")
        work = tmp.newFolder("work")
        files = DiskFileStore(ctx, settings, workRoot = work, mounts = { "" })
    }

    @After fun close() {
        srv.stop()
        db.close()
    }

    fun dir(id: Long) = File(work, "$id")
    var wrap: (FileStore) -> FileStore = { it }
    fun runner() = StreamRunner(
        db, store, wrap(files), ::dir, settings, HttpClients(settings), HostGate(store, settings, System::currentTimeMillis),
        tuning = StreamTuning(minRetryMs = 1, progressMs = 0, checkpointMs = 20, receivedStep = 4096), step = { onStep(it) },
    )

    fun serve(path: String, body: ByteArray) = srv.add(path, Res(body.size).apply { bodyOverride = body })
    fun serve(path: String, body: String) = serve(path, body.toByteArray())
    /** Serves fixture files `dir/name0.ts` and so on under [at]. */
    fun serveFixtures(at: String, dir: String) = File("src/androidTest/assets/streams/$dir").listFiles()!!.forEach { serve("$at/${it.name}", it.readBytes()) }
    fun requested(path: String) = srv.requests(path).size

    fun add(path: String, name: String = path.substringAfterLast('/'), edit: (Download) -> Download = { it }): Long = runBlocking {
        store.insert(folder.path) {
            edit(
                Download(
                    type = DownloadType.HLS, url = srv.url(path), folderUri = folder.path, finalName = name, tempName = "$name.trawlpart",
                    state = State.QUEUED, queuedAt = 1, addedAt = 1,
                ),
            )
        }.id
    }

    fun row(id: Long) = runBlocking { db.downloads().get(id)!! }
    fun edit(id: Long, f: (Download) -> Download) = runBlocking { db.downloads().update(f(row(id))) }
    fun segments(id: Long) = runBlocking { db.segments().all(id) }

    private inner class Host(val id: Long) : RunnerHost {
        override suspend fun update(change: (Download) -> Download): Download {
            val old = db.downloads().get(id)!!
            val new = change(old)
            // As the engine does for a new name while there is no file.
            val named = if (new.finalName == old.finalName || new.fileUri != null) new else new.copy(tempName = "${new.finalName}.trawlpart")
            db.downloads().update(named)
            return named
        }
        override suspend fun setState(state: State, subState: String?) { update { it.copy(state = state, subState = subState) } }
        override fun progress(live: Live) { notes += live; onProgress(live) }
        override suspend fun throttle(downloadId: Long, bytes: Int) {}
        override suspend fun checkpoint(parts: List<Part>, downloadedBytes: Long) {
            update { it.copy(downloadedBytes = downloadedBytes) }
        }
    }

    suspend fun runSuspending(id: Long) {
        val d = db.downloads().get(id)!!
        // What the engine does when it launches a job.
        val first = if (d.state.holdsSlot) d.state else if (d.fileUri != null) State.DOWNLOADING else State.PROBING
        db.downloads().update(d.copy(state = first))
        runner().run(db.downloads().get(id)!!, Host(id))
    }

    /** Runs once and returns the problem it ended with, or null. */
    fun run(id: Long): TrawlError? = runBlocking {
        try { runSuspending(id); null } catch (e: TrawlError) { e }
    }

    fun done(id: Long) {
        val e = run(id)
        assertTrue("ended with ${e?.id} ${e?.cause}", e == null)
    }

    /** The names in the download folder, hidden ones too. */
    fun saved() = folder.listFiles()!!.map { it.name }.sorted()
    fun result(id: Long) = File(folder, row(id).finalName)

    /** Track kinds and length of a finished file. */
    fun tracks(file: File): List<String> =
        Merger.formats(listOf(Source(mapOf(0 to Group(0, listOf(file)))))).map { it.sampleMimeType!!.substringBefore('/') }.sorted()

    /** Seconds, from the `mvhd` box. */
    fun seconds(file: File): Double {
        val b = file.readBytes()
        val at = (0..b.size - 4).first { b[it] == 'm'.code.toByte() && b[it + 1] == 'v'.code.toByte() && b[it + 2] == 'h'.code.toByte() && b[it + 3] == 'd'.code.toByte() }
        val buf = java.nio.ByteBuffer.wrap(b, at + 4, b.size - at - 4)
        val version = buf.get().toInt()
        buf.position(buf.position() + 3 + if (version == 1) 16 else 8)
        val scale = buf.int
        val duration = if (version == 1) buf.long else buf.int.toLong()
        return duration.toDouble() / scale
    }
}
