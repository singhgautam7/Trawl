package com.grs.trawl.files

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KindsTest {
    @Test fun byExtension() {
        assertEquals("video", Kinds.of("a.MP4"))
        assertEquals("music", Kinds.of("a.flac"))
        assertEquals("photo", Kinds.of("a.jpeg"))
        assertEquals("document", Kinds.of("a.pdf"))
        assertEquals("compressed", Kinds.of("a.tar.gz"))
        assertEquals("program", Kinds.of("a.apk"))
        assertEquals("subtitle", Kinds.of("a.srt"))
        assertEquals("torrent", Kinds.of("a.torrent"))
        assertEquals("stream", Kinds.of("master.m3u8"))
        assertEquals("program", Kinds.of("video.mp4.exe")) // NM-15: the last extension counts
        assertEquals("other", Kinds.of("a.zzz"))
        assertEquals("other", Kinds.of("README"))
    }

    @Test fun mimeOnlyWhenTheNameHasNoKnownExtension() {
        assertEquals("compressed", Kinds.of("wrongtype.zip", "video/mp4"))
        assertEquals("video", Kinds.of("clip", "video/mp4"))
        assertEquals("music", Kinds.of("clip", "audio/x-unknown"))
        assertEquals("photo", Kinds.of("clip", "image/png; charset=binary"))
        assertEquals("other", Kinds.of("clip", "application/octet-stream"))
        assertEquals("video", Kinds.of("download.zzz", "video/webm"))
    }

    @Test fun personalOverridesWin() {
        assertEquals("video", Kinds.of("a.zzz", null, mapOf("zzz" to "video")))
        assertEquals("document", Kinds.of("a.mp4", null, mapOf("mp4" to "document")))
        assertEquals("video", Kinds.of("a.mp4", null, mapOf("mp4" to "no-such-kind")))
    }

    @Test fun folders() {
        assertEquals(9, Kinds.TYPE_KEYS.size)
        assertTrue(Kinds.ALL.all { Kinds.typeKey(it) in Kinds.TYPE_KEYS })
        assertEquals("Videos", Kinds.folderName("stream"))
        assertEquals("Programs", Kinds.folderName("program"))
        assertEquals("Others", Kinds.folderName("other"))
    }

    @Test fun mimeTable() {
        assertEquals("mp4", Kinds.extensionForMime("video/mp4; x=1"))
        assertNull(Kinds.extensionForMime("application/octet-stream"))
        assertNull(Kinds.extensionForMime(null))
        assertEquals("image/png", Kinds.mimeForExtension("PNG"))
        assertEquals("application/octet-stream", Kinds.mimeForExtension("zzz"))
    }
}
