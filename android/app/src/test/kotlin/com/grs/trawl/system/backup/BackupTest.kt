package com.grs.trawl.system.backup

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.data.BookmarkEntity
import com.grs.trawl.data.Credential
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadCookie
import com.grs.trawl.data.DownloadHeader
import com.grs.trawl.data.HistoryEntry
import com.grs.trawl.data.SettingsStore
import com.grs.trawl.data.SiteRuleEntity
import com.grs.trawl.data.State
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.data.Vault
import com.grs.trawl.engine.Conditions
import com.grs.trawl.engine.DownloadEngine
import com.grs.trawl.engine.HttpClients
import com.grs.trawl.engine.MemFiles
import com.grs.trawl.engine.RoomEngineStore
import com.grs.trawl.engine.testNamer
import java.io.File
import java.io.IOException
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class BackupTest {
    @get:Rule val tmp = TemporaryFolder()
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val vault = Vault { SecretKeySpec(ByteArray(32) { 7 }, "AES") }
    private val phones = ArrayList<Phone>()

    private val definitions = generateSequence(File("").absoluteFile) { it.parentFile }
        .map { File(it, "assets/settings.json") }.first { it.exists() }.readText()

    /** A settings store whose writes can be made to fail. */
    private class Flaky(private val real: DataStore<Preferences>) : DataStore<Preferences> by real {
        var fail = false
        override suspend fun updateData(transform: suspend (Preferences) -> Preferences): Preferences =
            if (fail) throw IOException("disk full") else real.updateData(transform)
    }

    private inner class Phone {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val db = Room.inMemoryDatabaseBuilder(context, TrawlDb::class.java).allowMainThreadQueries().build()
        val disk = Flaky(PreferenceDataStoreFactory.create(scope = scope) { File(tmp.newFolder(), "s.preferences_pb") })
        val settings = SettingsStore(disk, { definitions }, vault)
        val files = MemFiles()

        // Offline, so nothing is fetched.
        val engine = DownloadEngine(
            RoomEngineStore(db, vault), files, settings, scope, MutableStateFlow(Conditions(online = false)), HttpClients(settings), testNamer,
        )
        val backup = Backup(db, settings, engine, "1.0", vault, isFile = { _, _ -> true }, canUseFolder = { false })
        val dao = db.downloads()

        fun boot() = apply { engine.start(); runBlocking { engine.awaitReady() } }

        fun close() {
            scope.cancel()
            db.close()
        }
    }

    private fun phone() = Phone().also { phones += it }

    @After fun close() = phones.forEach { it.close() }

    private fun row(name: String, state: State, url: String = "https://example.test/$name") = Download(
        url = url, state = state, folderUri = "media:Download/Trawl", finalName = name, tempName = "$name.trawlpart",
        activeName = "media:download/trawl/$name".takeIf { state.isActive }, queuedAt = 1, addedAt = 1,
        completedAt = 2L.takeIf { state == State.COMPLETED }, fileUri = "content://media/1".takeIf { state == State.COMPLETED },
        totalSize = 10, downloadedBytes = 10,
    )

    private fun full(): Phone = phone().boot().apply {
        runBlocking {
            settings.set("dl.parts", 5)
            settings.set("q.schedule.enabled", true)
            settings.set("ad.custom", "||ads.example^")
            settings.set("net.proxy.password", "proxy-secret")
            dao.insert(row("done.bin", State.COMPLETED))
            val id = dao.insert(row("half.bin", State.DOWNLOADING, "https://user:url-secret@example.test/half.bin"))
            dao.addHeaders(listOf(DownloadHeader(downloadId = id, name = "Authorization", value = "header-secret")))
            dao.addCookies(listOf(DownloadCookie(downloadId = id, host = "example.test", value = "sid=cookie-secret")))
            dao.putCredential(Credential(downloadId = id, host = null, username = "me", secret = vault.seal("row-secret")))
            dao.putCredential(Credential(downloadId = null, host = "example.test", username = "me", secret = vault.seal("host-secret")))
            val folder = db.bookmarks().insert(BookmarkEntity(title = "Folder", url = null, parentId = null, isFolder = true))
            db.bookmarks().insert(BookmarkEntity(title = "Inside", url = "https://in.test", parentId = folder, isFolder = false))
            db.history().add(HistoryEntry(title = "Seen", url = "https://seen.test", visitedAt = 5))
            db.siteRules().put(SiteRuleEntity("site.test", blocking = false))
        }
    }

    private val all = listOf("settings", "downloads", "bookmarks", "history", "sites", "adRules", "schedule", "signins")

    private fun zip(bytes: ByteArray) = tmp.newFile().apply { writeBytes(bytes) }

    private fun restore(to: Phone, file: File, password: String?, replace: Boolean) = runBlocking {
        val (_, text) = BackupFile.data(file, password)
        to.backup.restore(to.backup.parse(text), all, replace)
    }

    /** A phone with things of its own, one of which the backup also has. */
    private fun used(): Phone = phone().apply {
        runBlocking {
            settings.set("dl.maxConcurrent", 5)
            settings.set("ad.custom", "||mine.example^")
            dao.insert(row("done.bin", State.COMPLETED))
            dao.insert(row("own.bin", State.PAUSED).copy(fileUri = files.work("own")))
            dao.insert(row("half.bin", State.PAUSED, "https://other.test/half.bin"))
            db.bookmarks().insert(BookmarkEntity(title = "Own", url = "https://own.test", parentId = null, isFolder = false))
            db.history().add(HistoryEntry(title = "Own", url = "https://own.test", visitedAt = 9))
            db.siteRules().put(SiteRuleEntity("own.test", desktop = true))
            dao.putCredential(Credential(downloadId = null, host = "own.test", username = "o", secret = vault.seal("x")))
        }
    }

    private fun MemFiles.work(name: String) = "mem:$name".also { works[it] = Work(it) }

    private fun check(password: String?, replace: Boolean) {
        val (bytes, manifest) = runBlocking { full().backup.create(all, password, mapOf("ui.theme" to "dark", "ui.tabs" to listOf("a"))) }
        val file = zip(bytes)
        assertEquals(password != null, manifest.kdf != null)
        assertEquals(manifest.counts, BackupFile.manifest(file).counts)
        if (password == null) {
            assertNull("sign-ins need a password", manifest.counts["signins"])
            val text = ZipFile(file).use { z -> z.entries().toList().joinToString { String(z.getInputStream(it).readBytes()) } }
            assertFalse(text, "secret" in text)
        } else {
            assertEquals(2, manifest.counts["signins"])
        }

        val to = used().boot()
        val ui = restore(to, file, password, replace)
        assertEquals("dark", ui["ui.theme"])
        assertEquals(listOf("a"), ui["ui.tabs"])
        assertEquals(5, to.settings.int("dl.parts"))
        assertTrue(to.settings.bool("q.schedule.enabled"))
        assertEquals(if (replace) 3 else 5, to.settings.int("dl.maxConcurrent"))
        assertEquals(if (replace) "||ads.example^" else "||mine.example^\n||ads.example^", to.settings.string("ad.custom"))

        runBlocking {
            val rows = to.dao.all()
            val names = rows.map { it.finalName }.sorted()
            if (replace) assertEquals(listOf("done.bin", "half.bin"), names)
            // Its own done.bin is the same download; its own half.bin is another one, so the backup's gets a number.
            else assertEquals(listOf("done.bin", "half (1).bin", "half.bin", "own.bin"), names)
            val half = rows.single { it.url.endsWith("example.test/half.bin") }
            assertEquals(State.PAUSED, half.state)
            assertEquals(0, half.downloadedBytes)
            val done = rows.single { it.finalName == "done.bin" }
            assertEquals(State.COMPLETED, done.state)
            assertEquals("content://media/1", done.fileUri)
            // The engine holds what the database holds.
            assertEquals(rows.map { it.id }.sorted(), to.engine.snapshot().map { it.id })

            val marks = to.db.bookmarks().everything()
            assertEquals(if (replace) 2 else 3, marks.size)
            assertEquals(marks.single { it.title == "Folder" }.id, marks.single { it.title == "Inside" }.parentId)
            assertEquals(if (replace) 1 else 2, to.db.history().page("", 10, 0).size)
            assertEquals(if (replace) 1 else 2, to.db.siteRules().everything().size)

            if (password == null) {
                assertEquals("https://example.test/half.bin", half.url)
                assertEquals(emptyList<Any>(), to.dao.headers(half.id))
                assertEquals(if (replace) 0 else 1, to.dao.hostCredentials().size.let { if (replace) it - 1 else it })
            } else {
                assertEquals("header-secret", to.dao.headers(half.id).single().value)
                assertEquals("sid=cookie-secret", to.dao.cookies(half.id).single().value)
                assertEquals("row-secret", vault.open(to.dao.credentialFor(half.id)!!.secret))
                assertEquals("host-secret", vault.open(to.dao.credentialForHost("example.test")!!.secret))
                assertEquals(if (replace) 1 else 2, to.dao.hostCredentials().size)
            }
        }
        assertEquals(replace, !to.files.works.containsKey("mem:own"))

        // Twice is the same as once.
        if (!replace) {
            val before = runBlocking { to.dao.all().size to to.db.bookmarks().everything().size }
            restore(to, file, password, false)
            assertEquals(before, runBlocking { to.dao.all().size to to.db.bookmarks().everything().size })
        }
    }

    @Test fun `round trip, merge`() = check(null, false)
    @Test fun `round trip, replace`() = check(null, true)
    @Test fun `round trip with a password, merge`() = check("correct horse", false)
    @Test fun `round trip with a password, replace`() = check("correct horse", true)

    private fun refused(id: String, block: () -> Unit) {
        try {
            block()
            fail("expected $id")
        } catch (e: BackupError) {
            assertEquals(id, e.id)
        }
    }

    private fun zipOf(vararg entries: Pair<String, ByteArray>): File = tmp.newFile().also { f ->
        ZipOutputStream(f.outputStream()).use { z ->
            for ((name, bytes) in entries) {
                z.putNextEntry(ZipEntry(name))
                z.write(bytes)
                z.closeEntry()
            }
        }
    }

    @Test fun `wrong password, changed manifest, newer schema and damaged files are refused`() {
        val made = BackupFile.write(Manifest(createdAt = 1), "{}".toByteArray(), "right").first
        val file = zip(made)
        assertEquals("{}", BackupFile.data(file, "right").second)
        refused(E_PASSWORD) { BackupFile.data(file, "wrong") }
        refused(E_PASSWORD) { BackupFile.data(file, null) }

        val (head, body) = ZipFile(file).use { z ->
            z.getInputStream(z.getEntry("manifest.json")).readBytes() to z.getInputStream(z.getEntry("data.bin")).readBytes()
        }
        val changed = String(head).replace("\"createdAt\":1", "\"createdAt\":2").toByteArray()
        refused(E_PASSWORD) { BackupFile.data(zipOf("manifest.json" to changed, "data.bin" to body), "right") }

        refused(E_NEWER) { BackupFile.manifest(zipOf("manifest.json" to """{"schema":2,"counts":"new shape"}""".toByteArray())) }
        refused(E_NOT_BACKUP) { BackupFile.manifest(zip(made.copyOf(made.size / 2))) }
        refused(E_NOT_BACKUP) { BackupFile.manifest(zip(ByteArray(100) { it.toByte() })) }
        refused(E_NOT_BACKUP) { BackupFile.manifest(zipOf("../manifest.json" to "{}".toByteArray())) }
        refused(E_NOT_BACKUP) { BackupFile.data(zipOf("manifest.json" to """{"schema":1}""".toByteArray()), null) }
        refused(E_NOT_BACKUP) { BackupFile.manifest(zipOf("manifest.json" to ByteArray(1 shl 20) { ' '.code.toByte() })) }
        refused(E_NOT_BACKUP) { BackupFile.data(zipOf("manifest.json" to """{"schema":1}""".toByteArray(), "data.json" to ByteArray(17 shl 20)), null) }
        refused(E_NOT_BACKUP) { BackupFile.manifest(zipOf(*Array(17) { "e$it" to ByteArray(1) })) }
        refused(E_NOT_BACKUP) { phone().backup.parse("[".repeat(100_000)) }
    }

    @Test fun `a restore that fails changes nothing`() {
        val (bytes, _) = runBlocking { full().backup.create(all, "pw", emptyMap()) }
        val to = used().boot()
        suspend fun everything() = listOf(
            to.dao.all(), to.db.bookmarks().everything().map { it.id }, to.db.history().page("", 10, 0),
            to.db.siteRules().everything(), to.dao.hostCredentials().map { it.host },
        )
        val before = runBlocking { everything() }
        // Settings are written last, so every row has been changed by then.
        to.disk.fail = true
        try {
            restore(to, zip(bytes), "pw", true)
            fail("expected the write to fail")
        } catch (e: IOException) {
            assertNotNull(e)
        }
        runBlocking { assertEquals(before, everything()) }
        assertEquals(8, to.settings.int("dl.parts"))
        assertTrue(to.files.works.containsKey("mem:own"))
        assertEquals(3, to.engine.snapshot().size)
    }
}
