package com.grs.trawl.files

import android.system.ErrnoException
import android.system.OsConstants
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.data.Download
import com.grs.trawl.engine.Settings
import com.grs.trawl.engine.TrawlError
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private class MapSettings(val map: MutableMap<String, Any> = mutableMapOf()) : Settings {
    override fun bool(key: String) = map[key] as? Boolean ?: false
    override fun long(key: String) = (map[key] as? Number)?.toLong() ?: 0L
    override fun string(key: String) = map[key] as? String ?: ""
    override fun list(key: String) = emptyList<String>()
    override val changes: Flow<String> = emptyFlow()
}

/** A fake volume on temp files stands in for MediaStore; the SAF and MediaStore classes need a device (see the report). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class DiskFileStoreTest {
    @get:Rule val tmp = TemporaryFolder()
    private val settings = MapSettings()
    private var free = Long.MAX_VALUE
    private var mountsText = ""
    private lateinit var root: File
    private lateinit var store: DiskFileStore
    private val folder = "media:Download/Trawl/Videos"

    @Before fun setUp() {
        root = tmp.newFolder("storage")
        settings.map += mapOf("dl.partSuffix" to true, "dl.preallocate" to true, "fs.useTypeFolders" to true, "fs.mediaLibrary" to "show", "fs.lowSpace" to 0L)
        val vol = FileVolume(root) { free }
        store = DiskFileStore(ApplicationProvider.getApplicationContext(), settings, tmp.newFolder("work"), media = vol, local = vol, mounts = { mountsText })
    }

    private fun dl(name: String = "movie.mp4", size: Long = -1, uri: String? = null, dest: String = folder) =
        Download(url = "https://h/$name", folderUri = dest, finalName = name, tempName = "$name.trawlpart", queuedAt = 1, addedAt = 1, totalSize = size, fileUri = uri)

    private fun code(block: () -> Unit): String = try { block(); "none" } catch (e: TrawlError) { e.id }

    private fun bytes(n: Int, seed: Int = 1) = ByteArray(n) { (it * seed).toByte() }

    private fun file(uri: String) = File(uri.removePrefix("file://"))

    @Test fun workFileTakesWritesAtAnyPosition() {
        val w = store.openWork(dl())
        assertTrue(file(w.uri).path.endsWith("Download/Trawl/Videos/movie.mp4.trawlpart"))
        w.writeAt(10, bytes(10), 10)
        w.writeAt(0, bytes(10, 3), 10)
        w.flush()
        assertEquals(20, w.length())
        val got = ByteArray(20)
        assertEquals(20, w.readAt(0, got))
        assertArrayEquals(bytes(10, 3) + bytes(10), got)
        w.writeAt(5, bytes(100), 3) // only count bytes are written
        assertEquals(20, w.length())
        w.close()
        assertArrayEquals(bytes(10, 3).copyOf(5) + bytes(100).copyOf(3) + bytes(10, 3).copyOfRange(8, 10) + bytes(10), file(w.uri).readBytes())
    }

    @Test fun aFinishedFileIsFoundByItsFinalNameOnlyWithTheExpectedSize() {
        val w = store.openWork(dl())
        w.writeAt(0, bytes(100), 100); w.close()
        assertEquals(null, store.findFinished(dl(size = 100, uri = w.uri))) // only the work file is there
        val saved = store.finish(dl(uri = w.uri), replace = false)
        assertEquals(saved, store.findFinished(dl(size = 100, uri = w.uri)))
        assertEquals(null, store.findFinished(dl(size = 101, uri = w.uri)))
        assertEquals(null, store.findFinished(dl(size = -1, uri = w.uri)))
        assertEquals("movie (1).mp4", store.finishName(dl(uri = w.uri), replace = false))
        assertEquals("movie.mp4", store.finishName(dl(uri = w.uri), replace = true))
    }

    @Test fun aFolderThatCantBeWrittenByPositionGetsItsWorkFileInPrivateStorage() {
        // E-41: some providers hand out a pipe. A FIFO is one, so every positional write on it fails.
        val disk = FileVolume(root)
        val pipes = object : Volume by disk {
            override fun create(folder: String, name: String, mime: String, pending: Boolean): String {
                if (!name.endsWith(".trawlpart")) return disk.create(folder, name, mime, pending)
                val f = File(root, name)
                assertEquals(0, ProcessBuilder("mkfifo", f.path).start().waitFor())
                return "file://${f.path}"
            }
        }
        val private = tmp.newFolder("private")
        val s = DiskFileStore(ApplicationProvider.getApplicationContext(), settings, private, media = pipes, local = disk, mounts = { "" })
        val w = s.openWork(dl())
        assertTrue(file(w.uri).path.startsWith(private.path))
        w.writeAt(10, bytes(10), 10)
        w.writeAt(0, bytes(10, 3), 10)
        w.flush(); w.close()
        assertFalse(File(root, "movie.mp4.trawlpart").exists())
        val saved = s.finish(dl(uri = w.uri), replace = false)
        assertTrue(file(saved.uri).path.endsWith("Videos/movie.mp4"))
        assertArrayEquals(bytes(10, 3) + bytes(10), file(saved.uri).readBytes())
        assertFalse(file(w.uri).exists())
    }

    @Test fun finishGivesTheRealName() {
        val w = store.openWork(dl())
        w.writeAt(0, bytes(100), 100); w.close()
        val saved = store.finish(dl(uri = w.uri), replace = false)
        assertEquals("movie.mp4", saved.name)
        assertTrue(file(saved.uri).path.endsWith("Videos/movie.mp4"))
        assertFalse(file(w.uri).exists())
        assertArrayEquals(bytes(100), file(saved.uri).readBytes())
        assertEquals(listOf("movie.mp4"), file(saved.uri).parentFile!!.list()!!.toList())
    }

    @Test fun withoutTheSuffixTheFinalNameIsUsedFromTheStart() {
        settings.map["dl.partSuffix"] = false
        val w = store.openWork(dl())
        assertTrue(file(w.uri).path.endsWith("Videos/movie.mp4"))
        w.writeAt(0, bytes(5), 5); w.close()
        val saved = store.finish(dl(uri = w.uri), replace = false)
        assertEquals(w.uri, saved.uri)
        assertEquals("movie.mp4", saved.name)
    }

    @Test fun finishNeverOverwritesUnlessAsked() { // NM-13, NM-18, NM-19
        val first = store.openWork(dl()).also { it.writeAt(0, bytes(4, 1), 4); it.close() }
        assertEquals("movie.mp4", store.finish(dl(uri = first.uri), false).name)
        val second = store.openWork(dl()).also { it.writeAt(0, bytes(4, 2), 4); it.close() }
        val saved = store.finish(dl(uri = second.uri), false)
        assertEquals("movie (1).mp4", saved.name)
        assertArrayEquals(bytes(4, 1), File(file(saved.uri).parentFile, "movie.mp4").readBytes())
        val third = store.openWork(dl()).also { it.writeAt(0, bytes(4, 3), 4); it.close() }
        assertEquals("movie.mp4", store.finish(dl(uri = third.uri), true).name)
        assertArrayEquals(bytes(4, 3), File(file(saved.uri).parentFile, "movie.mp4").readBytes())
        assertEquals(setOf("movie.mp4", "movie (1).mp4"), file(saved.uri).parentFile!!.list()!!.toSet())
    }

    @Test fun twoDownloadsWithOneNameBothSurvive() { // NM-18
        val a = store.openWork(dl("same.bin", 0)).also { it.close() }
        val b = store.openWork(dl("same.bin")).also { it.close() }
        assertNotEquals(a.uri, b.uri)
        val one = store.finish(dl("same.bin", uri = a.uri), false)
        val two = store.finish(dl("same.bin", uri = b.uri), false)
        assertEquals(setOf("same.bin", "same (1).bin"), setOf(one.name, two.name))
    }

    @Test fun preallocationShowsTheFullSizeAndKeepsOldBytes() {
        val w = store.openWork(dl(size = 1 shl 20))
        assertEquals(1L shl 20, w.length())
        w.writeAt(100, bytes(10), 10); w.close()
        val again = store.openWork(dl(size = 1 shl 20, uri = w.uri))
        val got = ByteArray(10)
        again.readAt(100, got)
        assertArrayEquals(bytes(10), got)
        assertEquals(1L shl 20, again.length())
        again.close()
    }

    @Test fun noPreallocationWhenTurnedOffOrUnknown() {
        settings.map["dl.preallocate"] = false
        store.openWork(dl(size = 1000)).use { assertEquals(0, it.length()) }
        settings.map["dl.preallocate"] = true
        store.openWork(dl("b.bin", size = -1)).use { assertEquals(0, it.length()) }
    }

    @Test fun setLengthGrowsAndShrinks() {
        val w = store.openWork(dl())
        w.setLength(50); assertEquals(50, w.length())
        w.setLength(10); assertEquals(10, w.length())
        w.close()
    }

    @Test fun aVanishedWorkFileIsE40() {
        val w = store.openWork(dl()).also { it.close() }
        file(w.uri).delete()
        assertEquals("E-40", code { store.openWork(dl(uri = w.uri)) })
        assertEquals("E-40", code { store.finish(dl(uri = w.uri), false) })
        assertFalse(store.exists(w.uri))
    }

    @Test fun anUnreachableFolderIsE14() {
        assertEquals("E-14", code { store.checkRoom("file:///proc/no/such/folder", 10) })
        assertEquals("E-42", code { store.openWork(dl(dest = "file:///proc/no/such/folder")) })
    }

    @Test fun roomRuleIsSizePlusFivePercentPlus16MiB() {
        val size = 1_000_000_000L
        val need = size + size / 20 + 16 * 1024 * 1024
        free = need - 1
        assertEquals("E-03", code { store.checkRoom(folder, size) })
        try { store.checkRoom(folder, size) } catch (e: TrawlError) { assertEquals(need.toString(), e.args["need"]); assertEquals((need - 1).toString(), e.args["free"]) }
        free = need
        store.checkRoom(folder, size)
        store.checkRoom(folder, -1)
    }

    @Test fun fat32CannotTakeFourGiB() {
        val dir = File(root, "Download/Trawl/Videos").path
        mountsText = "tmpfs /storage tmpfs rw 0 0\n/dev/fuse ${root.path} fuse rw 0 0\n/dev/block/vold /x vfat rw 0 0\n/dev/block/vold ${root.path} vfat rw 0 0\n"
        assertEquals("E-04", code { store.checkRoom(folder, 4L shl 30) })
        assertEquals("E-04", code { store.checkRoom(folder, (4L shl 30) - 1) })
        store.checkRoom(folder, (4L shl 30) - 2)
        mountsText = "/dev/block/vold ${root.path} exfat rw 0 0\n"
        store.checkRoom(folder, 5L shl 30)
        assertTrue(dir.isNotEmpty())
    }

    @Test fun mountLookupTakesTheLongestMatch() {
        val m = "a / ext4 rw\nb /storage tmpfs rw\nc /storage/1234-ABCD vfat rw\nd /storage/1234-ABCDE exfat rw\n"
        assertEquals("vfat", Mounts.typeOf("/storage/1234-ABCD/Movies", m))
        assertEquals("vfat", Mounts.typeOf("/storage/1234-ABCD", m))
        assertEquals("tmpfs", Mounts.typeOf("/storage/emulated/0", m))
        assertFalse(Mounts.isFat(null, m))
    }

    @Test fun lowSpaceIsSeparate() {
        settings.map["fs.lowSpace"] = 200L
        free = 199; assertTrue(store.isLow(folder))
        free = 200; assertFalse(store.isLow(folder))
        settings.map["fs.lowSpace"] = 0L
        free = 0; assertFalse(store.isLow(folder))
    }

    @Test fun freeNameSeesFilesPartFilesAndTakenNames() {
        store.openWork(dl("a.bin")).close() // leaves a.bin.trawlpart
        File(root, "Download/Trawl/Videos/b.bin").createNewFile()
        assertEquals("a (1).bin", store.freeName(folder, "a.bin", emptySet()))
        assertEquals("B (1).bin", store.freeName(folder, "B.bin", emptySet()))
        assertEquals("c (2).bin", store.freeName(folder, "c.bin", setOf("c.bin", "C (1).bin")))
        assertEquals("fresh.bin", store.freeName("media:Download/Trawl/New", "fresh.bin", emptySet()))
    }

    @Test fun renameMovesAndCleansTheName() {
        val w = store.openWork(dl()).also { it.writeAt(0, bytes(3), 3); it.close() }
        val done = store.finish(dl(uri = w.uri), false)
        val renamed = store.rename(done.uri, "new:name?.mp4")
        assertEquals("new_name_.mp4", renamed.name)
        assertTrue(store.exists(renamed.uri))
        assertFalse(store.exists(done.uri))
    }

    @Test fun moveCopiesChecksAndDeletesTheSource() {
        val w = store.openWork(dl()).also { it.writeAt(0, bytes(5000), 5000); it.close() }
        val done = store.finish(dl(uri = w.uri), false)
        val other = "file://" + tmp.newFolder("sdcard").path
        val moved = store.move(done.uri, other)
        assertEquals("movie.mp4", moved.name)
        assertArrayEquals(bytes(5000), file(moved.uri).readBytes())
        assertFalse(store.exists(done.uri))
        val w2 = store.openWork(dl()).also { it.writeAt(0, bytes(3), 3); it.close() }
        val again = store.move(store.finish(dl(uri = w2.uri), false).uri, other)
        assertEquals("movie (1).mp4", again.name)
    }

    @Test fun aCopyWhoseSourceWasLeftByAKillIsSettledAtStart() {
        val w = store.openWork(dl()).also { it.writeAt(0, bytes(9), 9); it.close() }
        val done = store.finish(dl(uri = w.uri), false)
        val copy = store.copy(done.uri, "media:Download/Trawl/Music")
        store.settleCopies(setOf(done.uri)) // the row still points at the source: nothing goes
        assertTrue(store.exists(done.uri))
        store.settleCopies(setOf(copy.uri))
        assertFalse(store.exists(done.uri))
        assertTrue(store.exists(copy.uri))
    }

    @Test fun phoneStorageBuildsTheFileInTheAppAndThenPutsItInPlace() {
        settings.map["fs.tempLocation"] = "phone"
        val w = store.openWork(dl()).also { it.writeAt(0, bytes(9), 9); it.close() }
        assertTrue(w.uri, w.uri.contains("/work/"))
        assertArrayEquals(bytes(9), file(store.finish(dl(uri = w.uri), false).uri).readBytes())
    }

    @Test fun copyKeepsTheSource() {
        val w = store.openWork(dl()).also { it.writeAt(0, bytes(9), 9); it.close() }
        val done = store.finish(dl(uri = w.uri), false)
        val copy = store.copy(done.uri, "media:Download/Trawl/Music")
        assertTrue(store.exists(done.uri))
        assertArrayEquals(bytes(9), file(copy.uri).readBytes())
    }

    private class Kill : Error()

    /** A process killed while the finished file is copied to its place leaves one whole file after the next try. */
    @Test fun aKillDuringTheCopyLeavesExactlyOneWholeFile() {
        for (at in listOf("create", "half", "published")) {
            root.deleteRecursively()
            val disk = FileVolume(root)
            var dead = false
            fun die(): Nothing { dead = true; throw Kill() }
            // Another volume than the work file's, so [finish] has to copy.
            val target = object : Volume by disk {
                var armed = true
                override fun create(folder: String, name: String, mime: String, pending: Boolean) =
                    disk.create(folder, name, mime, pending).also { if (armed && at == "create") die() }
                override fun size(uri: String): Long {
                    if (armed && at == "half") { file(uri).writeBytes(bytes(40)); die() }
                    return disk.size(uri)
                }
                override fun publish(uri: String, mime: String) { if (armed && at == "published") die() }
                override fun delete(uri: String) = !dead && disk.delete(uri) // a dead process cleans nothing up
            }
            val own = tmp.newFolder("own-$at")
            File(own, "w.trawlpart").writeBytes(bytes(100))
            val s = DiskFileStore(ApplicationProvider.getApplicationContext(), settings, tmp.newFolder("work-$at"), media = target, local = disk, mounts = { "" })
            val d = dl(size = 100, uri = "file://${own.path}/w.trawlpart")
            try { s.finish(d, false); fail(at) } catch (e: Kill) { /* gone */ }
            target.armed = false
            dead = false
            assertEquals(at, "movie.mp4", s.finishName(d, false))
            assertEquals(at, "movie.mp4", s.finish(d, false).name)
            val dir = File(root, "Download/Trawl/Videos")
            assertEquals(at, listOf("movie.mp4"), dir.list()!!.toList())
            assertArrayEquals(at, bytes(100), File(dir, "movie.mp4").readBytes())
        }
    }

    @Test fun replaceKeepsTheOldFileUntilTheCopyIsWhole() {
        val disk = FileVolume(root)
        var fail = true
        val target = object : Volume by disk {
            override fun publish(uri: String, mime: String) { if (fail) throw IOException("refused") }
        }
        val s = DiskFileStore(ApplicationProvider.getApplicationContext(), settings, tmp.newFolder("w2"), media = target, local = disk, mounts = { "" })
        val dir = File(root, "Download/Trawl/Videos").apply { mkdirs() }
        File(dir, "movie.mp4").writeBytes(bytes(7))
        val own = tmp.newFile("w.trawlpart").apply { writeBytes(bytes(100)) }
        val d = dl(uri = "file://${own.path}")
        assertEquals("E-60", code { s.finish(d, true) })
        assertArrayEquals(bytes(7), File(dir, "movie.mp4").readBytes())
        fail = false
        assertEquals("movie.mp4", s.finish(d, true).name)
        assertEquals(listOf("movie.mp4"), dir.list()!!.toList())
        assertArrayEquals(bytes(100), File(dir, "movie.mp4").readBytes())
    }

    @Test fun storageThatRefusesReadWriteStillGetsTheRightBytes() {
        val disk = FileVolume(root)
        val writeOnly = object : Volume by disk {
            override fun open(uri: String, mode: String) =
                if (mode == "rw") throw FileNotFoundException("Unsupported mode") else disk.open(uri, mode)
        }
        val s = DiskFileStore(ApplicationProvider.getApplicationContext(), settings, tmp.newFolder("w3"), media = writeOnly, local = disk, mounts = { "" })
        val w = s.openWork(dl())
        w.writeAt(10, bytes(10), 10)
        w.writeAt(0, bytes(10, 3), 10)
        w.close()
        val saved = s.finish(dl(uri = w.uri), false)
        assertArrayEquals(bytes(10, 3) + bytes(10), file(saved.uri).readBytes())
        assertEquals(listOf("movie.mp4"), file(saved.uri).parentFile!!.list()!!.toList())
    }

    @Test fun hidingAddsNoMedia() {
        settings.map["fs.mediaLibrary"] = "hide"
        val w = store.openWork(dl()).also { it.close() }
        val saved = store.finish(dl(uri = w.uri), false)
        assertTrue(File(file(saved.uri).parentFile, ".nomedia").exists())
        settings.map["fs.mediaLibrary"] = "show"
        val w2 = store.openWork(dl("x.mp4", dest = "media:Download/Trawl/Other")).also { it.close() }
        val s2 = store.finish(dl("x.mp4", uri = w2.uri, dest = "media:Download/Trawl/Other"), false)
        assertFalse(File(file(s2.uri).parentFile, ".nomedia").exists())
    }

    @Test fun deleteAndExists() {
        val w = store.openWork(dl()).also { it.close() }
        assertTrue(store.exists(w.uri))
        assertTrue(store.delete(w.uri))
        assertFalse(store.exists(w.uri))
        assertFalse(store.delete(w.uri))
    }

    @Test fun foldersFollowTheSettings() {
        assertEquals("media:Download/Trawl/Videos", store.folderFor("video"))
        assertEquals("media:Download/Trawl/Videos", store.folderFor("stream"))
        assertEquals("media:Download/Trawl/Programs", store.folderFor("program"))
        assertEquals("media:Download/Trawl/Others", store.folderFor("other"))
        settings.map["fs.typeFolder.music"] = "content://x/tree/music"
        assertEquals("content://x/tree/music", store.folderFor("music"))
        settings.map["fs.defaultFolder"] = "file:///base"
        assertEquals("file:///base/Photos", store.folderFor("photo"))
        settings.map["fs.useTypeFolders"] = false
        assertEquals("file:///base", store.folderFor("photo"))
        assertEquals("Download/Trawl/Videos", store.label(folder))
    }

    @Test fun streamPiecesLiveInAPrivateFolderThatIsCleaned() {
        val a = store.streamDir(1); File(a, "seg0").writeBytes(bytes(100))
        val b = store.streamDir(2); File(b, "seg0").writeBytes(bytes(50))
        assertEquals(50, store.cleanLeftovers(setOf(1)))
        assertTrue(a.exists()); assertFalse(b.exists())
        assertEquals(100, store.cleanLeftovers(emptySet()))
        assertEquals(0, store.cleanLeftovers(emptySet()))
    }

    // ── Error mapping ────────────────────────────────────────────────────

    @Test fun storageErrorsMapToTheCatalogue() {
        assertEquals("E-03", mapIo(IOException("write failed: ENOSPC (No space left on device)")).id)
        assertEquals("E-03", mapIo(IOException("x", ErrnoException("write", OsConstants.ENOSPC))).id)
        assertEquals("E-03", mapIo(ErrnoException("write", OsConstants.EDQUOT)).id)
        assertEquals("E-03", mapIo(IOException("EDQUOT")).id)
        assertEquals("E-04", mapIo(ErrnoException("write", OsConstants.EFBIG)).id)
        assertEquals("E-41", mapIo(ErrnoException("lseek", OsConstants.ESPIPE)).id)
        assertEquals("E-14", mapIo(SecurityException("revoked")).id)
        assertEquals("E-14", mapIo(IllegalStateException("x", SecurityException("revoked"))).id)
        assertEquals("E-40", mapIo(FileNotFoundException("gone"), "E-40").id)
        assertEquals("E-14", mapIo(FileNotFoundException("gone"), "E-14").id)
        assertEquals("E-40", mapIo(ErrnoException("open", OsConstants.ENOENT), "E-40").id)
        assertEquals("E-60", mapIo(IOException("EIO")).id)
        assertEquals("E-60", mapIo(RuntimeException("boom")).id)
        assertEquals("E-14", mapIo(TrawlError("E-14")).id)
    }

    @Test fun aWriteOnAClosedFileIsAnErrorNotACrash() {
        val w = store.openWork(dl())
        w.close()
        assertEquals("E-60", code { w.writeAt(0, bytes(4), 4) })
    }
}
