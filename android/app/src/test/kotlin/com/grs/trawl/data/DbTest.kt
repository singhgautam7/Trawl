package com.grs.trawl.data

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class DbTest {
    private lateinit var ctx: Context
    private lateinit var db: TrawlDb
    private val dl get() = db.downloads()

    @Before fun setUp() {
        ctx = ApplicationProvider.getApplicationContext()
        db = Room.inMemoryDatabaseBuilder(ctx, TrawlDb::class.java).allowMainThreadQueries().build()
    }

    @After fun tearDown() = db.close()

    private fun row(name: String, folder: String = "media:Download/Trawl", state: State = State.QUEUED, kind: String = "other", at: Long = 1) =
        Download(url = "https://h/$name", folderUri = folder, finalName = name, tempName = "$name.trawlpart", queuedAt = at, addedAt = at, state = state, kind = kind)

    @Test fun reserveNumbersDuplicatesAndKeepsTempNameInStep() = runBlocking {
        val a = dl.reserve(row("a.bin")) { false }
        val b = dl.reserve(row("A.bin")) { false }
        val c = dl.reserve(row("a.bin")) { it == "a (1).bin" }
        assertEquals("a.bin", a.finalName)
        assertEquals("A (1).bin", b.finalName)
        assertEquals("A (1).bin.trawlpart", b.tempName)
        assertEquals("a (2).bin", c.finalName)
        assertEquals(b.finalName, dl.get(b.id)!!.finalName)
    }

    @Test fun sameNameInAnotherFolderIsFree() = runBlocking {
        dl.reserve(row("a.bin", "media:Download/Trawl/Videos")) { false }
        assertEquals("a.bin", dl.reserve(row("a.bin", "media:Download/Trawl/Music")) { false }.finalName)
    }

    @Test fun releasedNameCanBeUsedAgain() = runBlocking {
        val a = dl.reserve(row("a.bin")) { false }
        dl.releaseName(a.id)
        assertEquals("a.bin", dl.reserve(row("a.bin")) { false }.finalName)
    }

    @Test fun activeNameIsUniqueEvenWhenInsertedDirectly() = runBlocking {
        dl.insert(row("a.bin").copy(activeName = "k"))
        try { dl.insert(row("b.bin").copy(activeName = "k")); fail() } catch (e: android.database.sqlite.SQLiteConstraintException) { }
    }

    @Test fun renameRefusesATakenName() = runBlocking {
        val a = dl.reserve(row("a.bin")) { false }
        val b = dl.reserve(row("b.bin")) { false }
        assertFalse(dl.rename(b.id, "A.bin"))
        assertTrue(dl.rename(b.id, "c.bin"))
        assertEquals("c.bin.trawlpart", dl.get(b.id)!!.tempName)
        assertTrue(dl.rename(a.id, "a.bin"))
    }

    @Test fun listFiltersAndSorts() = runBlocking {
        dl.insert(row("zeta.mp4", state = State.DOWNLOADING, kind = "video", at = 1).copy(totalSize = 10))
        dl.insert(row("alpha.zip", state = State.FAILED, kind = "compressed", at = 2).copy(totalSize = 300))
        dl.insert(row("100%_done.pdf", state = State.COMPLETED, kind = "document", at = 3).copy(totalSize = 20))
        dl.insert(row("hidden.bin", at = 4).copy(removeAt = 99))
        dl.insert(row("gone.bin", state = State.REMOVED, at = 5))
        fun names(f: kotlinx.coroutines.flow.Flow<List<Download>>) = runBlocking { f.first().map { it.finalName } }
        assertEquals(listOf("100%_done.pdf", "alpha.zip", "zeta.mp4"), names(dl.list()))
        assertEquals(listOf("zeta.mp4", "alpha.zip", "100%_done.pdf"), names(dl.list(sort = Sort.OLDEST)))
        assertEquals(listOf("100%_done.pdf", "alpha.zip", "zeta.mp4"), names(dl.list(sort = Sort.NAME)))
        assertEquals(listOf("alpha.zip", "100%_done.pdf", "zeta.mp4"), names(dl.list(sort = Sort.SIZE)))
        assertEquals(listOf("zeta.mp4"), names(dl.list(states = setOf(State.DOWNLOADING, State.QUEUED))))
        assertEquals(listOf("alpha.zip"), names(dl.list(kinds = setOf("compressed"))))
        assertEquals(listOf("alpha.zip"), names(dl.list(onlyErrors = true)))
        assertEquals(listOf("100%_done.pdf"), names(dl.list(text = "100%")))
        assertEquals(listOf("100%_done.pdf"), names(dl.list(text = "%_d")))
        assertEquals(emptyList<String>(), names(dl.list(text = "%zz")))
        assertEquals(listOf("zeta.mp4"), names(dl.list(text = "ZETA")))
    }

    @Test fun countsByStateAndKind() = runBlocking {
        dl.insert(row("a", state = State.COMPLETED, kind = "video"))
        dl.insert(row("b", state = State.COMPLETED, kind = "video"))
        dl.insert(row("c", state = State.FAILED, kind = "music"))
        assertEquals(2, dl.stateCounts().first().first { it.state == State.COMPLETED }.n)
        assertEquals(1, dl.kindCounts().first().first { it.kind == "music" }.n)
    }

    @Test fun checkpointWritesPartsAndTotalsTogether() = runBlocking {
        val d = dl.reserve(row("a.bin")) { false }
        dl.insertParts(listOf(Part(downloadId = d.id, idx = 0, start = 0, end = 99, offset = 0), Part(downloadId = d.id, idx = 1, start = 100, end = 199, offset = 100)))
        val before = dl.parts(d.id)
        dl.checkpoint(d.id, before.map { it.copy(offset = it.offset + 40) } + Part(downloadId = d.id, idx = 2, start = 150, end = 199, offset = 150), 80, 5, 7)
        assertEquals(listOf(40L, 140L, 150L), dl.parts(d.id).sortedBy { it.idx }.map { it.offset })
        assertEquals(80, dl.get(d.id)!!.downloadedBytes)
    }

    @Test fun failedCheckpointChangesNothing() = runBlocking {
        val d = dl.reserve(row("a.bin")) { false }
        dl.insertParts(listOf(Part(downloadId = d.id, idx = 0, start = 0, end = 99, offset = 0)))
        val bad = Part(downloadId = 9999, idx = 0, start = 0, end = 1, offset = 0) // no such download: the transaction must roll back
        try {
            dl.checkpoint(d.id, dl.parts(d.id).map { it.copy(offset = 50) } + bad, 50, 5, 7)
            fail()
        } catch (e: android.database.sqlite.SQLiteException) { }
        assertEquals(0L, dl.parts(d.id).single().offset)
        assertEquals(0L, dl.get(d.id)!!.downloadedBytes)
    }

    @Test fun deletingADownloadRemovesItsPartsAndSegments() = runBlocking {
        val d = dl.reserve(row("a.bin")) { false }
        dl.insertParts(listOf(Part(downloadId = d.id, idx = 0, start = 0, end = 9, offset = 0)))
        db.segments().insertAll(listOf(Segment(downloadId = d.id, trackId = "video", seq = 0, url = "u"), Segment(downloadId = d.id, trackId = "video", seq = 1, url = "u")))
        db.segments().putKey(StreamKey(d.id, "k", ByteArray(16)))
        dl.delete(listOf(d.id))
        assertTrue(dl.parts(d.id).isEmpty())
        assertTrue(db.segments().all(d.id).isEmpty())
        assertTrue(db.segments().keys(d.id).isEmpty())
    }

    @Test fun segmentsTrackProgress() = runBlocking {
        val d = dl.reserve(row("a.m3u8")) { false }
        val s = db.segments()
        s.insertAll((0..2).map { Segment(downloadId = d.id, trackId = "video", seq = it, url = "u$it") })
        s.mark(s.all(d.id)[0].id, "DONE", 100, 100)
        assertEquals(2, s.pending(d.id).size)
        assertEquals(1, s.statusCounts(d.id).first().first { it.status == "DONE" }.n)
        try { s.insertAll(listOf(Segment(downloadId = d.id, trackId = "video", seq = 1, url = "dup"))); fail() } catch (e: android.database.sqlite.SQLiteConstraintException) { }
    }

    @Test fun hostPolicyExpires() = runBlocking {
        db.hostPolicies().put(HostPolicy("h:443", 4, null, expiresAt = 100))
        assertEquals(4, db.hostPolicies().get("h:443", 50)!!.maxParts)
        assertNull(db.hostPolicies().get("h:443", 100))
        db.hostPolicies().purge(100)
        assertNull(db.hostPolicies().get("h:443", 0))
    }

    @Test fun eventLogKeepsTheLast5000() = runBlocking {
        repeat(5010) { db.events().add(EventLog(downloadId = null, at = it.toLong(), kind = "k", text = "t$it")) }
        assertEquals(5000, db.events().count())
        assertEquals("t5009", db.events().latest(1).single().text)
        assertEquals("t10", db.events().latest(5000).last().text)
    }

    @Test fun statsAddUp() = runBlocking {
        db.stats().add(10, "h", "video", 100, files = 1)
        db.stats().add(10, "h", "video", 50, failed = 1, activeMs = 9)
        db.stats().add(11, "h", "video", 1)
        val rows = db.stats().since(10).first()
        assertEquals(2, rows.size)
        assertEquals(DailyStat(10, "h", "video", 150, 1, 1, 9), rows[0])
    }

    @Test fun browserTablesWork() = runBlocking {
        val f = db.bookmarks().insert(BookmarkEntity(title = "f", url = null, parentId = null, isFolder = true))
        db.bookmarks().insert(BookmarkEntity(title = "a", url = "u", parentId = f, isFolder = false))
        assertEquals(1, db.bookmarks().children(f).first().size)
        assertEquals(1, db.bookmarks().children(null).first().size)
        db.history().add(HistoryEntry(title = "T", url = "https://x", visitedAt = 5))
        assertEquals(1, db.history().search("x", 10).size)
        db.tabs().replaceAll(listOf(TabEntity(1, "a", "u", 0, true), TabEntity(2, "b", "u", 1, false)))
        db.tabs().replaceAll(listOf(TabEntity(3, "c", "u", 0, true)))
        assertEquals(listOf(3L), db.tabs().all().map { it.id })
        db.siteRules().put(SiteRuleEntity("h", desktop = true))
        assertEquals(true, db.siteRules().get("h")!!.desktop)
        db.blockLists().put(BlockListEntity("l", "n", "u", "MIT"))
        db.blockLists().setEnabled("l", true)
        assertEquals(1, db.blockLists().enabled().size)
        db.blockLists().addBlocked(3, 2); db.blockLists().addBlocked(3, 5)
        assertEquals(7L, db.blockLists().blocked(0).first().single().count)
        db.stats().addSpeed(SpeedResultEntity(1, 2, 3, 4, "wifi"))
        assertEquals(1, db.stats().speeds(5).first().size)
    }

    @Test fun credentialsAreOwnedByOneRowOrHost() = runBlocking {
        val d = dl.reserve(row("a.bin")) { false }
        dl.putCredential(Credential(downloadId = d.id, host = null, username = "u", secret = byteArrayOf(1)))
        assertNotNull(dl.credentialFor(d.id))
        dl.putCredential(Credential(downloadId = null, host = "h", username = "u", secret = byteArrayOf(2)))
        assertEquals(2, dl.credentialForHost("h")!!.secret[0].toInt())
    }

    // ── Opening and recovery ─────────────────────────────────────────────

    @Test fun goodFileIsKeptAcrossOpens() = runBlocking {
        TrawlDb.open(ctx, "keep.db").let { assertFalse(it.wasReset); it.downloads().insert(row("a.bin")); it.close() }
        val again = TrawlDb.open(ctx, "keep.db")
        assertFalse(again.wasReset)
        assertEquals(1, again.downloads().byStates(State.entries).size)
        again.close()
    }

    @Test fun damagedFileIsSetAsideNotDeleted() = runBlocking {
        val file = ctx.getDatabasePath("bad.db")
        file.parentFile!!.mkdirs()
        file.writeBytes(ByteArray(4096) { (it * 31).toByte() })
        val opened = TrawlDb.open(ctx, "bad.db")
        assertTrue(opened.wasReset)
        assertEquals(0, opened.downloads().byStates(State.entries).size)
        opened.downloads().insert(row("new.bin"))
        val kept = file.parentFile!!.listFiles()!!.filter { it.name.startsWith("bad.db.reset-") }
        assertEquals(1, kept.size)
        assertEquals(4096L, kept.single().length())
        opened.close()
    }

    @Test fun truncatedRealDatabaseIsAlsoSetAside() = runBlocking {
        TrawlDb.open(ctx, "cut.db").also { runBlocking { it.downloads().insert(row("a.bin")) }; it.close() }
        val file = ctx.getDatabasePath("cut.db")
        File(file.path + "-wal").delete()
        val bytes = file.readBytes()
        file.writeBytes(bytes.copyOf(bytes.size / 2).also { for (i in 100 until it.size step 7) it[i] = 0x55 })
        val opened = TrawlDb.open(ctx, "cut.db")
        assertTrue(opened.wasReset)
        assertTrue(file.parentFile!!.listFiles()!!.any { it.name.startsWith("cut.db.reset-") })
        opened.close()
    }
}
