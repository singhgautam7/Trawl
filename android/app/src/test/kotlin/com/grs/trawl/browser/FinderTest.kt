package com.grs.trawl.browser

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class FinderTest {
    private val master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="en",URI="audio/en.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,AUDIO="a"
        low/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,AUDIO="a"
        high/index.m3u8
    """.trimIndent()

    @Test fun aMasterPlaylistTakesItsVariantsSeenBeforeAndAfter() {
        val f = Finder()
        f.offer("https://v.test/s/low/index.m3u8")
        f.offer("https://v.test/s/master.m3u8", title = "Film")
        f.playlist("https://v.test/s/master.m3u8", master)
        assertNull(f.offer("https://v.test/s/high/index.m3u8"))
        assertNull(f.offer("https://v.test/s/audio/en.m3u8"))
        val only = f.list().single()
        assertEquals("1080p", only.quality)
        assertEquals("hls", only.stream)
        assertEquals("Film", only.title)
        assertFalse(only.isProtected)
    }

    @Test fun protectedMediaIsMarked() {
        val f = Finder()
        f.offer("https://v.test/s/master.m3u8")
        f.playlist("https://v.test/s/master.m3u8", master)
        // A variant's own playlist shows the key.
        f.playlist("https://v.test/s/low/index.m3u8", "#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\"\n")
        assertTrue(f.list().single().isProtected)

        val d = Finder()
        d.offer("https://v.test/m.mpd")
        d.playlist("https://v.test/m.mpd", "<MPD><Period><AdaptationSet><ContentProtection schemeIdUri=\"x\"/><Representation height=\"720\"/></AdaptationSet></Period></MPD>")
        assertTrue(d.list().single().isProtected)
        assertEquals("720p", d.list().single().quality)

        val e = Finder()
        e.offer("https://v.test/a.mp4")
        e.protect()
        e.offer("https://v.test/b.mp4")
        assertTrue(e.list().all { it.isProtected })
    }

    @Test fun whatCountsAsAFile() {
        val f = Finder(extraTypes = setOf("xyz"))
        assertEquals("music", f.offer("https://a.test/s.mp3")!!.kind)
        assertEquals("video", f.offer("https://a.test/stream?id=1", tag = "video")!!.kind)
        assertEquals("compressed", f.offer("https://a.test/pack.zip", tag = "link")!!.kind)
        assertEquals("other", f.offer("https://a.test/data.xyz")!!.kind)
        for (url in listOf("https://a.test/logo.png", "https://a.test/page.html", "https://a.test/app.js", "https://a.test/seg1.ts", "https://a.test/s.mp3", "blob:https://a.test/1", "file:///a.mp4")) {
            assertNull(url, f.offer(url))
        }
        assertTrue(f.offer("https://a.test/ads/clip.mp4")!!.likelyAd)
        assertFalse(f.offer("https://a.test/uploads/clip.mp4")!!.likelyAd)
    }

    @Test fun smallFilesAreLeftOutButUnknownSizesStay() {
        val f = Finder()
        f.offer("https://a.test/a.mp4")
        f.offer("https://a.test/b.mp4")
        f.sized("https://a.test/a.mp4", 1000, "video/mp4")
        assertEquals(listOf("https://a.test/b.mp4"), f.list(minSize = 102_400).map { it.url })
    }

    @Test fun whatThePageSaysIsNotTrusted() {
        val f = Finder()
        for (bad in listOf("", "nonsense", "{}", "[1,null,\"x\"]", """[{"t":"video","u":5}]""", """[{"t":"video","u":"file:///a.mp4"}]""", """[{"t":"boss","u":"https://a.test/a.mp4"}]""", "[" + " ".repeat(70_000) + "]")) {
            assertTrue(bad.take(40), f.fromScript(bad).isEmpty())
        }
        assertEquals(1, f.fromScript("""[{"t":"audio","u":"https://a.test/get?x=1"}]""").size)
        f.fromScript("""[{"t":"encrypted"}]""")
        assertTrue(f.list().single().isProtected)
    }

    @Test fun youTubeIsNotSupported() {
        val f = Finder()
        assertNull(f.offer("https://rr1.googlevideo.com/videoplayback.mp4"))
        assertNull(f.offer("https://www.youtube.com/a.mp4", tag = "video"))
        assertTrue(Finder.unsupported("youtu.be"))
        assertFalse(Finder.unsupported("notyoutube.com"))
    }
}
