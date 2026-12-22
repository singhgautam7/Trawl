package com.grs.trawl.streams

import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.grs.trawl.Graph
import com.grs.trawl.data.Download
import java.io.File
import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** Playlists read and joined on the phone, saved through MediaStore, and checked with the phone's own reader. */
@RunWith(AndroidJUnit4::class)
class MergeTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext
    private val dir = File(app.cacheDir, "merge-test").apply { deleteRecursively(); mkdirs() }
    private val made = ArrayList<String>()

    @After fun clean() {
        runBlocking { val files = Graph.core().files; made.forEach { files.delete(it) } }
        dir.deleteRecursively()
    }

    private fun asset(path: String) = instrumentation.context.assets.open("streams/$path").use { it.readBytes() }

    /** The playlist's pieces from the assets, laid out as the runner keeps them. */
    private fun source(option: Option, folder: String): Source = runBlocking {
        val pieces = option.pieces()
        fun local(chunk: Chunk): File {
            val name = chunk.url.substringAfterLast('/')
            return File(dir, "$folder-$name").apply { writeBytes(asset("$folder/$name")) }
        }
        Source(pieces.groupBy { it.group }.mapValues { (_, list) ->
            Group(list.sumOf { it.durationMs } * 1000, listOfNotNull(list.first().init?.let(::local)) + list.map { local(it.chunk) })
        })
    }

    private fun manifest(path: String) = runBlocking {
        readManifest("https://test.example/$path".toHttpUrl()) { Text(it, asset(path)) }
    }

    /** Merges into MediaStore and returns the track kinds and the length in seconds. */
    private fun merged(name: String, sources: List<Source>): Pair<List<String>, Double> = runBlocking {
        val files = Graph.core().files
        val row = Download(url = "https://test.example/x", folderUri = "media:Download/TrawlTest", finalName = name, tempName = "$name.trawlpart", queuedAt = 0, addedAt = 0)
        val saved = Placing(files, File(dir, name).apply { mkdirs() }).place("main", row) { Merger.mp4(it, sources) {} }.file
        made += saved.uri
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(app, Uri.parse(saved.uri), null)
            val formats = (0 until extractor.trackCount).map(extractor::getTrackFormat)
            val seconds = formats.maxOf { it.getLong(MediaFormat.KEY_DURATION) } / 1e6
            // Every track can be read through to its end.
            (0 until extractor.trackCount).forEach(extractor::selectTrack)
            var samples = 0
            while (extractor.sampleTime >= 0) { samples++; extractor.advance() }
            assert(samples > 200) { "only $samples samples" }
            formats.map { it.getString(MediaFormat.KEY_MIME)!! }.sorted() to seconds
        } finally {
            extractor.release()
        }
    }

    @Test fun tsPlaylistBecomesMp4() {
        val m = manifest("ts/index.m3u8")
        val (tracks, seconds) = merged("ts.mp4", listOf(source(m.videos.single(), "ts")))
        assertEquals(listOf("audio/mp4a-latm", "video/avc"), tracks)
        assertEquals(6.0, seconds, 0.2)
    }

    @Test fun splitDashPairBecomesOneMp4() {
        val m = manifest("dash/manifest.mpd")
        val video = m.videos.single()
        val (tracks, seconds) = merged("dash.mp4", listOf(source(video, "dash"), source(m.audiosFor(video).single(), "dash")))
        assertEquals(listOf("audio/mp4a-latm", "video/avc"), tracks)
        assertEquals(6.0, seconds, 0.2)
    }
}
