package com.grs.trawl.streams

import com.grs.trawl.engine.TrawlError
import org.junit.Assert.fail
import com.grs.trawl.engine.WorkFile
import com.grs.trawl.engine.FileStore
import com.grs.trawl.data.Download
import java.io.File
import com.grs.trawl.engine.Constraints
import com.grs.trawl.data.State
import com.grs.trawl.engine.resp
import java.io.ByteArrayOutputStream
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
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
class StreamRunnerTest : StreamRig() {
    private val ts = (0..2).map { fixture("ts/s$it.ts") }
    private val joinedTs get() = ts.reduce { a, b -> a + b }

    private fun serveTs(at: String = "/show", list: String = media(seg("s0.ts"), seg("s1.ts"), seg("s2.ts"))) {
        serveFixtures(at, "ts")
        serve("$at/index.m3u8", list)
    }

    @Test fun tsPlaylistBecomesOneMp4() {
        serveTs(list = media(seg("s0.ts?token=a"), seg("/show/s1.ts?token=b"), seg("s2.ts")))
        val id = add("/show/index.m3u8") { it.copy(pageUrl = "https://page.example/watch") }
        runBlocking { db.downloads().addCookies(listOf(com.grs.trawl.data.DownloadCookie(downloadId = id, host = "localhost", value = "s=1"))) }
        done(id)

        assertEquals(listOf("show.mp4"), saved())
        assertEquals(listOf("audio", "video"), tracks(result(id)))
        assertEquals(6.0, seconds(result(id)), 0.2)
        val d = row(id)
        assertEquals("video/mp4", d.mimeType)
        assertEquals(result(id).length(), d.totalSize)
        assertEquals("file://" + result(id).path, d.fileUri)
        assertNull(d.warnings)
        assertFalse("pieces are deleted after the merge", dir(id).exists())
        // ST-24: every piece is asked for as the playlist was.
        val headers = srv.log.map { listOf(it.headers["user-agent"], it.headers["referer"], it.headers["cookie"]) }.distinct()
        assertEquals(1, headers.size)
        assertEquals("https://page.example/watch", headers.single()[1])
    }

    @Test fun cookiesAndRefererStayWithTheirHost() {
        serveFixtures("/cdn", "ts")
        val other = srv.url("/cdn/s0.ts").replace("localhost", "127.0.0.1")
        serve("/show/index.m3u8", media(seg(other), seg("/cdn/s1.ts"), seg("/cdn/s2.ts")))
        val id = add("/show/index.m3u8")
        runBlocking { db.downloads().addCookies(listOf(com.grs.trawl.data.DownloadCookie(downloadId = id, host = "localhost", value = "s=1"))) }
        done(id)
        val away = srv.requests("/cdn/s0.ts").single()
        assertNull(away.headers["cookie"])
        assertNull(away.headers["referer"])
        assertEquals("s=1", srv.requests("/cdn/s1.ts").single().headers["cookie"])
    }

    @Test fun masterPlaylistPicksTheQualityAndNamesIt() {
        serveTs("/clip/low")
        serveTs("/clip/high")
        serve(
            "/clip/master.m3u8",
            "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=1280x720\nhigh/index.m3u8\n" +
                "#EXT-X-STREAM-INF:BANDWIDTH=300000,RESOLUTION=426x240\nlow/index.m3u8\n",
        )
        settings.set("st.quality", "480")
        val id = add("/clip/master.m3u8")
        done(id)
        assertEquals("clip 240p.mp4", row(id).finalName)
        assertEquals(0, requested("/clip/high/s0.ts"))
        val plan = runBlocking { db.segments().plan(id)!! }
        assertEquals("240p", plan.qualityLabel)
        assertEquals("v|240|300000", plan.videoId)
    }

    @Test fun separateSoundIsPutIntoTheSameFileAndSubtitlesGoBeside() {
        serveFixtures("/film/v", "vonly")
        serveFixtures("/film/a", "aonly")
        serve("/film/s/0.vtt", "WEBVTT\n\n00:00.000 --> 00:02.000\nOne\n")
        serve("/film/s/1.vtt", "WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0\n\n00:02.000 --> 00:04.000\nTwo\n")
        serve("/film/s/index.m3u8", media(seg("0.vtt"), seg("1.vtt")))
        serve(
            "/film/master.m3u8",
            "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"English\",LANGUAGE=\"en\",DEFAULT=YES,URI=\"a/index.m3u8\"\n" +
                "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"s\",NAME=\"English\",LANGUAGE=\"en\",URI=\"s/index.m3u8\"\n" +
                "#EXT-X-STREAM-INF:BANDWIDTH=100000,RESOLUTION=160x90,AUDIO=\"a\",SUBTITLES=\"s\"\nv/index.m3u8\n",
        )
        val id = add("/film/master.m3u8")
        done(id)
        assertEquals(listOf("film.en.vtt", "film.mp4"), saved())
        assertEquals(listOf("audio", "video"), tracks(result(id)))
        assertEquals(6.0, seconds(result(id)), 0.2)
        val vtt = java.io.File(folder, "film.en.vtt").readText()
        assertEquals("WEBVTT\n\n00:00.000 --> 00:02.000\nOne\n\n00:02.000 --> 00:04.000\nTwo\n\n", vtt)
    }

    @Test fun dashPictureAndSoundBecomeOneMp4() {
        serveFixtures("/movie", "dash")
        val id = add("/movie/manifest.mpd") { it.copy(type = com.grs.trawl.data.DownloadType.DASH) }
        done(id)
        assertEquals(listOf("movie.mp4"), saved())
        assertEquals(listOf("audio", "video"), tracks(result(id)))
        assertEquals(6.0, seconds(result(id)), 0.2)
    }

    @Test fun byteRangesAndInitSection() {
        val init = fixture("dash/init-0.m4s")
        val chunks = (1..3).map { fixture("dash/c-0-$it.m4s") }
        val one = chunks.fold(init) { a, b -> a + b }
        serve("/r/all.mp4", one)
        var at = init.size
        val lines = chunks.mapIndexed { i, c ->
            val line = "#EXTINF:2.0,\n#EXT-X-BYTERANGE:${c.size}@$at\nall.mp4"
            at += c.size
            if (i == 0) "#EXT-X-MAP:URI=\"all.mp4\",BYTERANGE=\"${init.size}@0\"\n$line" else line
        }
        serve("/r/index.m3u8", media(*lines.toTypedArray()))
        val id = add("/r/index.m3u8")
        done(id)
        assertEquals(listOf("video"), tracks(result(id)))
        assertEquals(6.0, seconds(result(id)), 0.2)
        val ranges = srv.requests("/r/all.mp4").map { it.range }
        assertEquals(4, ranges.distinct().size)
        assertTrue(ranges.all { it != null && !it.endsWith("-") })
    }

    private fun encrypt(data: ByteArray, key: ByteArray, iv: ByteArray): ByteArray =
        Cipher.getInstance("AES/CBC/PKCS5Padding").apply { init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv)) }.doFinal(data)

    @Test fun aes128WithAGivenAndADerivedIv() {
        val key = ByteArray(16) { it.toByte() }
        val given = ByteArray(16) { 0x42 }
        fun sequence(n: Int) = ByteArray(16).also { it[15] = n.toByte() }
        serve("/aes/key.bin", key)
        serve("/aes/s0.ts", encrypt(ts[0], key, sequence(7)))
        serve("/aes/s1.ts", encrypt(ts[1], key, sequence(8)))
        serve("/aes/s2.ts", encrypt(ts[2], key, given))
        serve(
            "/aes/index.m3u8",
            media(
                "#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\"", seg("s0.ts"), seg("s1.ts"),
                "#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\",IV=0x" + "42".repeat(16), seg("s2.ts"), sequence = 7,
            ),
        )
        settings.set("st.container", "ts")
        val id = add("/aes/index.m3u8")
        done(id)
        assertEquals("aes.ts", row(id).finalName)
        assertArrayEquals(joinedTs, result(id).readBytes())
        assertEquals("the key is fetched once", 1, requested("/aes/key.bin"))
    }

    @Test fun aKeyThatCannotBeHadIsE50() {
        serve("/k/s0.ts", ts[0])
        serve("/k/index.m3u8", media("#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\"", seg("s0.ts")))
        for (bad in listOf<() -> Unit>({ }, { serve("/k/key.bin", ByteArray(15)) }, { serve("/k/key.bin", ByteArray(16)).hook = { _, _ -> resp(403) } })) {
            bad()
            assertEquals("E-50", run(add("/k/index.m3u8"))?.id)
        }
        assertEquals(emptyList<String>(), saved())
    }

    @Test fun aDiscontinuityPlaysOn() {
        serveTs("/d", media(seg("s0.ts"), seg("s1.ts"), "#EXT-X-DISCONTINUITY", seg("s0.ts?again"), seg("s1.ts?again")))
        val id = add("/d/index.m3u8")
        done(id)
        assertEquals(8.0, seconds(result(id)), 0.3)
        assertEquals(listOf("audio", "video"), tracks(result(id)))
    }

    private fun missing(): Long {
        serve("/m/s0.ts", ts[0])
        serve("/m/s2.ts", ts[2])
        serve("/m/index.m3u8", media(seg("s0.ts"), seg("s1.ts"), seg("s2.ts")))
        return add("/m/index.m3u8")
    }

    @Test fun aMissingPieceAsksAndThenRetries() {
        val id = missing()
        val e = run(id)!!
        assertEquals("E-12", e.id)
        assertEquals("2", e.args["n"])
        assertEquals(2, requested("/m/s1.ts"))
        assertEquals(listOf("DONE", "MISSING", "DONE"), segments(id).map { it.status })
        assertEquals(emptyList<String>(), saved())
        // "Retry missing pieces"
        serve("/m/s1.ts", ts[1])
        done(id)
        assertEquals("finished pieces are not fetched again", 1, requested("/m/s0.ts"))
        assertNull(row(id).warnings)
        assertEquals(6.0, seconds(result(id)), 0.2)
    }

    @Test fun mergeWhatWeHaveKeepsTheLengthAndWarns() {
        val id = missing()
        assertEquals("E-12", run(id)?.id)
        val before = requested("/m/s1.ts")
        edit(id) { it.copy(overrides = "mergePartial") }
        done(id)
        assertEquals(before, requested("/m/s1.ts"))
        assertEquals("gaps", row(id).warnings)
        assertEquals(6.0, seconds(result(id)), 0.2)
        assertFalse(dir(id).exists())
    }

    @Test fun missingPiecePolicies() {
        settings.set("st.missingSegment", "skip")
        val id = missing()
        done(id)
        assertEquals("gaps", row(id).warnings)
        settings.set("st.missingSegment", "stop")
        assertEquals("E-12", run(add("/m/index.m3u8"))?.id)
    }

    @Test fun anExpiredLinkIsReadAgainAndThePiecesMatched() {
        serveFixtures("/t1", "ts")
        serveFixtures("/t2", "ts")
        srv.files.getValue("/t1/s1.ts").hook = { _, _ -> resp(403) }
        val list = serve("/x/index.m3u8", "")
        list.hook = { _, n -> resp(200, body = media(*(0..2).map { seg("/t${if (n == 1) 1 else 2}/s$it.ts") }.toTypedArray())) }
        settings.set("st.container", "ts")
        settings.set("st.parallel", 1)
        val id = add("/x/index.m3u8")
        done(id)
        assertArrayEquals(joinedTs, result(id).readBytes())
        assertEquals(1, requested("/t1/s0.ts"))
        assertEquals(1, requested("/t2/s1.ts"))
        assertEquals(2, requested("/x/index.m3u8"))
    }

    @Test fun aDifferentPlaylistOnResumeIsE06() {
        val id = missing()
        assertEquals("E-12", run(id)?.id)
        serve("/m/index.m3u8", media(seg("s0.ts"), seg("s2.ts")))
        assertEquals("E-06", run(id)?.id)
        assertEquals(listOf("DONE", "MISSING", "DONE"), segments(id).map { it.status })
    }

    @Test fun startingOverForgetsThePieces() {
        val id = missing()
        assertEquals("E-12", run(id)?.id)
        serve("/m/s1.ts", ts[1])
        // What the engine's reset leaves.
        edit(id) { it.copy(resumable = null, fileUri = null, downloadedBytes = 0) }
        done(id)
        assertEquals(2, requested("/m/s0.ts"))
    }

    /** Stops the run in the middle of the third piece, as a kill would, and carries on. */
    @Test fun resumeKeepsFinishedPiecesAndContinuesTheHalfOne() {
        serveTs()
        val big = srv.files.getValue("/show/s2.ts")
        big.onBody = { _, at -> if (big.hits.get() == 1 && at >= 16384) Thread.sleep(5000) }
        settings.set("st.parallel", 1)
        settings.set("st.container", "ts")
        val id = add("/show/index.m3u8")
        runBlocking {
            val job = launch(Dispatchers.IO) { runSuspending(id) }
            // The third piece's own file: the first two have part files too, for a moment.
            fun third() = segments(id).getOrNull(2)?.let { java.io.File(dir(id), "${it.id}.part").length() } ?: 0
            while (requested("/show/s2.ts") == 0 || third() < 16384) delay(5)
            job.cancelAndJoin()
        }
        assertEquals(listOf("DONE", "DONE", "PENDING"), segments(id).map { it.status })
        assertEquals(16384L, segments(id)[2].receivedBytes)
        done(id)
        assertEquals(1, requested("/show/s0.ts"))
        assertEquals("bytes=16384-", srv.requests("/show/s2.ts").last().range)
        assertArrayEquals(joinedTs, result(id).readBytes())
    }

    private class Kill : Error()

    /** A kill at each step of the merge leaves one whole file and fetches no piece again. */
    @Test fun aKillWhileJoiningOrPlacingLeavesOneWholeFile() {
        serveFixtures("/film/v", "vonly")
        serve("/film/s/0.vtt", "WEBVTT\n\n00:00.000 --> 00:02.000\nOne\n")
        serve("/film/s/index.m3u8", media(seg("0.vtt")))
        serve(
            "/film/master.m3u8",
            "#EXTM3U\n#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"s\",NAME=\"English\",LANGUAGE=\"en\",URI=\"s/index.m3u8\"\n" +
                "#EXT-X-STREAM-INF:BANDWIDTH=100000,RESOLUTION=160x90,SUBTITLES=\"s\"\nv/index.m3u8\n",
        )
        for (at in listOf("work file", "writing", "main placed", "before row", "row saved")) {
            folder.listFiles()!!.forEach { it.delete() }
            val id = add("/film/master.m3u8")
            val pieces = { requested("/film/v/s0.ts") }
            val before = pieces()
            var killed = false
            fun die() { if (!killed) { killed = true; throw Kill() } }
            onStep = { if (it == at) die() }
            // The first report while the row says Merging comes from the middle of the join.
            onProgress = { if (at == "writing" && row(id).state == State.MERGING) die() }
            try { run(id) } catch (e: Kill) { /* gone */ }
            assertTrue(at, killed)
            done(id)
            assertEquals(at, before + 1, pieces())
            assertEquals(at, listOf("film.en.vtt", "film.mp4"), saved())
            assertEquals(at, 6.0, seconds(result(id)), 0.2)
            assertEquals(at, "file://" + result(id).path, row(id).fileUri)
            assertFalse(at, dir(id).exists())
        }
    }

    @Test fun aKillBetweenCreatingTheOutputAndNotingItLeavesOneFile() = runBlocking {
        val row = Download(url = "https://h/a", folderUri = folder.path, finalName = "a.mp4", tempName = "a.mp4.trawlpart", queuedAt = 1, addedAt = 1)
        val dies = object : FileStore by files {
            override fun openWork(download: Download): WorkFile { files.openWork(download).close(); throw Kill() }
        }
        try { Placing(dies, dir(1).apply { mkdirs() }).place("main", row) {}; fail() } catch (e: Kill) { /* gone */ }
        Placing(files, dir(1)).place("main", row) { it.writeAt(0, byteArrayOf(1), 1) }
        assertEquals(listOf("a.mp4"), saved())
    }

    /** ST-16: the disk fills up while the pieces are being joined. */
    @Test fun aFullDiskDuringTheMergeEndsInE03AndWorksOnceThereIsRoom() {
        serveFixtures("/film/v", "vonly")
        var full = true
        wrap = { real ->
            object : FileStore by real {
                override fun openWork(download: Download): WorkFile {
                    val w = real.openWork(download)
                    return object : WorkFile by w {
                        override fun writeAt(position: Long, buffer: ByteArray, count: Int) {
                            if (full && position + count > 4096) throw TrawlError("E-03")
                            w.writeAt(position, buffer, count)
                        }
                    }
                }
            }
        }
        val id = add("/film/v/index.m3u8", "film.mp4") { it.copy(overrides = "name") }
        assertEquals("E-03", run(id)?.id)
        assertEquals(emptyList<String>(), saved())
        assertEquals(null, row(id).fileUri)
        assertTrue(segments(id).all { File(dir(id), "${it.id}.seg").exists() })
        val asked = requested("/film/v/s0.ts")
        full = false
        done(id)
        assertEquals(listOf("film.mp4"), saved())
        assertEquals(asked, requested("/film/v/s0.ts"))
    }

    @Test fun aTakenNameFollowsThePersonsChoice() {
        serveFixtures("/film/v", "vonly")
        for ((choice, names) in listOf("replace" to listOf("film.mp4"), "number" to listOf("film (1).mp4", "film.mp4"))) {
            folder.listFiles()!!.forEach { it.delete() }
            File(folder, "film.mp4").writeText("old")
            val id = add("/film/v/index.m3u8", "film.mp4") { it.copy(overrides = "name," + Constraints.DUPLICATE + choice) }
            done(id)
            assertEquals(choice, names, saved())
            assertEquals(choice, 6.0, seconds(result(id)), 0.2)
        }
    }

    @Test fun removingADownloadTakesItsPiecesAndHalfWrittenFile() {
        serveTs()
        val id = add("/show/index.m3u8")
        onStep = { if (it == "work file") throw Kill() }
        try { run(id) } catch (e: Kill) { /* gone */ }
        assertTrue(folder.listFiles()!!.isNotEmpty())
        runner().discard(id)
        assertEquals(emptyList<String>(), saved())
        assertFalse(dir(id).exists())
    }

    @Test fun soundThatMp4CannotHoldIsKeptAsTs() {
        serveFixtures("/mp3", "mp3")
        val id = add("/mp3/index.m3u8", "My song.m3u8") { it.copy(overrides = "name") }
        done(id)
        assertEquals("tsFallback", row(id).warnings)
        assertEquals(listOf("mp3.ts"), saved())
        assertArrayEquals(fixture("mp3/s0.ts") + fixture("mp3/s1.ts"), result(id).readBytes())

        settings.set("st.tsFallback", false)
        val other = add("/mp3/index.m3u8", "Chosen.mp4") { it.copy(overrides = "name") }
        assertEquals("E-51", run(other)?.id)
        // "Save video and audio separately" with one muxed source keeps it as it is, under the person's name.
        edit(other) { it.copy(overrides = "name,saveAsTs") }
        done(other)
        assertEquals("Chosen.ts", row(other).finalName)
    }

    @Test fun separateTracksOnRequest() {
        serveFixtures("/movie", "dash")
        val id = add("/movie/manifest.mpd") { it.copy(overrides = "saveTracksSeparately") }
        done(id)
        assertEquals(listOf("movie.audio.m4a", "movie.mp4"), saved())
        assertEquals(listOf("video"), tracks(result(id)))
        assertEquals(listOf("audio"), tracks(java.io.File(folder, "movie.audio.m4a")))
    }

    @Test fun protectedAndLiveAreRefusedBeforeAnyPiece() {
        val keys = listOf(
            "#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\",KEYFORMAT=\"com.apple.streamingkeydelivery\"",
            "#EXT-X-KEY:METHOD=AES-128,URI=\"k\",KEYFORMAT=\"urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed\"",
            "#EXT-X-KEY:METHOD=SAMPLE-AES-CTR,URI=\"k\"",
        )
        keys.forEachIndexed { i, key ->
            serve("/drm$i/index.m3u8", media(key, seg("s0.ts")))
            assertEquals(key, "E-11", run(add("/drm$i/index.m3u8"))?.id)
        }
        serve("/session/master.m3u8", "#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\"\n#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n")
        assertEquals("E-11", run(add("/session/master.m3u8"))?.id)
        // Protected sound next to clear video is refused too.
        serve("/half/a.m3u8", media(keys[0], seg("a.ts")))
        serve("/half/v.m3u8", media(seg("v.ts")))
        serve("/half/master.m3u8", "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"x\",URI=\"a.m3u8\"\n#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO=\"a\"\nv.m3u8\n")
        assertEquals("E-11", run(add("/half/master.m3u8"))?.id)
        val mpd = String(fixture("dash/manifest.mpd")).replaceFirst(
            "<Representation", "<ContentProtection schemeIdUri=\"urn:mpeg:dash:mp4protection:2011\" value=\"cenc\"/><Representation",
        )
        serve("/dp/manifest.mpd", mpd)
        assertEquals("E-11", run(add("/dp/manifest.mpd"))?.id)

        serve("/live/index.m3u8", media(seg("s0.ts"), end = false))
        assertEquals("E-52", run(add("/live/index.m3u8"))?.id)
        serve("/ld/manifest.mpd", String(fixture("dash/manifest.mpd")).replace("type=\"static\"", "type=\"dynamic\""))
        assertEquals("E-52", run(add("/ld/manifest.mpd"))?.id)
        serve("/bad/index.m3u8", "hello")
        assertEquals("E-53", run(add("/bad/index.m3u8"))?.id)
        serve("/empty/index.m3u8", media())
        assertEquals("E-53", run(add("/empty/index.m3u8"))?.id)

        assertTrue("only playlists were asked for: ${srv.log.map { it.path }}", srv.log.all { it.path.endsWith("8") || it.path.endsWith("d") })
        assertEquals(emptyList<String>(), saved())
    }
}
