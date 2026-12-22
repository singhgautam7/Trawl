package com.grs.trawl.engine

import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.data.Download
import com.grs.trawl.data.Part
import com.grs.trawl.data.State
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.data.Vault
import com.grs.trawl.data.activeNameKey
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class RoomEngineStoreTest {
    private lateinit var db: TrawlDb
    private lateinit var store: RoomEngineStore
    private val folder = "media:Download/Trawl"

    @Before fun setUp() {
        db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), TrawlDb::class.java).allowMainThreadQueries().build()
        store = RoomEngineStore(db, Vault { SecretKeySpec(ByteArray(32) { it.toByte() }, "AES") })
    }

    @After fun tearDown() = db.close()

    private fun row(name: String) = Download(
        url = "https://h/$name", folderUri = folder, finalName = name, tempName = "$name.trawlpart",
        activeName = activeNameKey(folder, name), queuedAt = 1, addedAt = 1,
    )

    @Test fun reservationSeesActiveNamesOfTheFolder() = runBlocking {
        val a = store.insert(folder) { row("A.bin") }
        store.insert(folder) { row("gone.bin").copy(state = State.COMPLETED, activeName = null) }
        var seen = emptySet<String>()
        store.insert(folder) { seen = it; row("b.bin") }
        assertEquals(setOf("a.bin", activeNameKey(folder, "A.bin")), seen)
        // A row does not count against itself.
        store.rename(a.id) { taken, cur -> seen = taken; cur }
        assertEquals(setOf("b.bin", activeNameKey(folder, "b.bin")), seen)
        assertNull(store.rename(999) { _, cur -> cur })
    }

    @Test fun checkpointReplacesPartsAndRowTogether() = runBlocking {
        val d = store.insert(folder) { row("a.bin") }
        store.checkpoint(d.copy(downloadedBytes = 5), listOf(Part(downloadId = d.id, idx = 0, start = 0, end = 9, offset = 5)))
        store.checkpoint(d.copy(downloadedBytes = 7), listOf(Part(downloadId = d.id, idx = 0, start = 0, end = 4, offset = 5), Part(downloadId = d.id, idx = 1, start = 5, end = 9, offset = 7)))
        assertEquals(listOf(5L, 7L), store.parts(d.id).map { it.offset })
        assertEquals(7L, store.loadAll().single().downloadedBytes)
        // A second part with the same index breaks the table rule: neither the row nor the parts may change.
        val twice = Part(downloadId = d.id, idx = 0, start = 0, end = 9, offset = 9)
        runCatching { store.checkpoint(d.copy(downloadedBytes = 9), listOf(twice, twice)) }
        assertEquals(7L, store.loadAll().single().downloadedBytes)
        assertEquals(2, store.parts(d.id).size)
    }

    @Test fun passwordsAreSealedAndGoWithTheDownload() = runBlocking {
        val d = store.insert(folder) { row("a.bin") }
        store.saveCredential(d.id, "h", "me", "secret-word", forHost = true)
        assertEquals("secret-word", store.credential(d.id, "h")!!.password)
        assert("secret-word" !in String(db.downloads().credentialFor(d.id)!!.secret))
        store.delete(d.id)
        assertNull(db.downloads().credentialFor(d.id))
        assertEquals("me", store.credential(77, "h")!!.username)
    }

    @Test fun headersAndCookiesAreReplaced() = runBlocking {
        val d = store.insert(folder) { row("a.bin") }
        store.saveHeaders(d.id, listOf("A" to "1"))
        store.saveHeaders(d.id, listOf("B" to "2"))
        store.saveCookies(d.id, listOf("h" to "a=1"))
        assertEquals(listOf("B" to "2"), store.headers(d.id))
        assertEquals(listOf("h" to "a=1"), store.cookies(d.id))
    }

    /** The engine's own name logic on top of this store: the same link twice gives two names. */
    @Test fun engineNumbersASecondCopy() = runBlocking {
        val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
        val settings = TestSettings()
        val engine = DownloadEngine(
            store, MemFiles(), settings, scope, MutableStateFlow(Conditions(online = false)), HttpClients(settings), testNamer,
        )
        engine.start()
        engine.awaitReady()
        try {
            val a = engine.add(AddRequest("https://h/x.bin", folderUri = folder))!!
            val b = engine.add(AddRequest("https://h/x.bin", folderUri = folder))!!
            assertEquals("x.bin", a.finalName)
            assertEquals("x (1).bin", b.finalName)
        } finally {
            scope.cancel()
        }
    }
}
