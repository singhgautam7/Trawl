package com.grs.trawl.streams

import com.grs.trawl.channel.DlType
import com.grs.trawl.channel.Rows
import com.grs.trawl.data.Segment
import com.grs.trawl.engine.HttpClients
import com.grs.trawl.engine.RequestContext
import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class StreamPartsTest : StreamRig() {
    @Test fun names() {
        fun name(given: String, url: String, chosen: Boolean = false, title: String? = null, height: Int? = null) =
            StreamNames.file(given, chosen, url.toHttpUrl(), title, height, "mp4")
        assertEquals("cats.mp4", name("index.m3u8", "https://h.example/v/cats/index.m3u8"))
        assertEquals("cats 720p.mp4", name("seg000.ts", "https://h.example/cats/hls/master.m3u8", height = 720))
        assertEquals("h.example.mp4", name("init.mpd", "https://h.example/dash/manifest.mpd"))
        assertEquals("stream.mp4", name("index.m3u8", "http://10.0.0.1/hls/index.m3u8"))
        assertEquals("Trip.mp4", name("index.m3u8", "https://h.example/a/index.m3u8", title = "Trip"))
        assertEquals("My film.mp4", name("My film", "https://h.example/a.m3u8", chosen = true, height = 480))
        assertEquals("Clip v1.2.mp4", name("Clip v1.2.ts", "https://h.example/a.m3u8", chosen = true))
        // A "chosen" name that only repeats the link is not a choice.
        assertEquals("a.mp4", name("index.m3u8", "https://h.example/a/index.m3u8", chosen = true))
    }

    @Test fun selection() {
        fun option(id: String, height: Int? = null, language: String? = null, default: Boolean = false) =
            Option(id, id, height, height?.let { it * 1000 }, language, isDefault = default) { emptyList() }
        val videos = listOf(option("v|720|720000", 720), option("v|240|240000", 240), option("v|480|480000", 480))
        fun quality(q: String, saved: String? = null) = settings.set("st.quality", q).let { Selection.video(videos, saved, settings).height }
        assertEquals(720, quality("ask"))
        assertEquals(720, quality("highest"))
        assertEquals(240, quality("lowest"))
        assertEquals(480, quality("480"))
        assertEquals(480, quality("600"))
        assertEquals(240, quality("144"))
        assertEquals("a saved pick beats the setting", 480, quality("highest", "v|480|999"))

        val audios = listOf(option("a|fr|French", language = "fr", default = true), option("a|en|English", language = "en"))
        assertEquals("en", Selection.audio(audios, null, settings, "en")?.language)
        assertEquals("fr", Selection.audio(audios, null, settings, "de")?.language)
        settings.set("st.audioLang", "original")
        assertEquals("fr", Selection.audio(audios, null, settings, "en")?.language)
        assertEquals("a saved language is found under another name", "en", Selection.audio(audios, "a|en|Old", settings, "de")?.language)

        assertEquals(2, Selection.subtitles(audios, null, settings, "en").size)
        assertEquals(0, Selection.subtitles(audios, emptyList(), settings, "en").size)
        settings.set("st.subtitles", "device")
        assertEquals(listOf("en"), Selection.subtitles(audios, null, settings, "en").map { it.language })
    }

    @Test fun inspectListsTheChoicesAndRefuses() = runBlocking {
        serve("/clip/v.m3u8", media(seg("a.ts"), seg("b.ts")))
        serve(
            "/clip/master.m3u8",
            "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720\nv.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=400000,RESOLUTION=426x240\nv.m3u8?low\n",
        )
        suspend fun inspect(path: String): com.grs.trawl.channel.StreamInfo {
            val url = srv.url(path).toHttpUrl()
            val fetch = PlaylistFetch(HttpClients(settings), settings, RequestContext(url.toString(), emptyList(), emptyList(), null, "t", null))
            return StreamInspector.inspect(url, settings) { fetch(it) }
        }
        val info = inspect("/clip/master.m3u8")
        assertEquals(DlType.HLS, info.type)
        assertEquals("clip", info.title)
        assertEquals(4000, info.durationMs)
        assertEquals(listOf("720p", "240p"), info.video.map { it.label })
        assertEquals(listOf(true, false), info.video.map { it.selected })
        assertEquals(listOf(1_000_000L, 200_000L), info.video.map { it.bytes })

        serve("/drm/index.m3u8", media("#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"k\"", seg("a.ts")))
        assertEquals("E-11", inspect("/drm/index.m3u8").errorId)
        assertEquals("E-25", inspect("/nothing.m3u8").errorId)
    }

    @Test fun piecesAsCells() {
        fun piece(track: String, seq: Int, status: String) =
            Segment(downloadId = 1, trackId = track, seq = seq, url = "u", status = status, size = 10, receivedBytes = 10)
        val rows = listOf(piece("audio", 0, "PENDING"), piece("video", -1, "DONE")) +
            (0 until 96).map { piece("video", it, if (it < 48) "DONE" else "PENDING") }
        val tracks = Rows.tracks(rows, null)
        assertEquals(listOf("video", "audio"), tracks.map { it.role })
        assertEquals(48, tracks[0].cells.size)
        assertArrayEquals(ByteArray(48) { if (it < 24) 100 else 0 }, tracks[0].cells)
        assertEquals(96L, tracks[0].piecesTotal)
        assertEquals(48L, tracks[0].piecesDone)
    }
}
