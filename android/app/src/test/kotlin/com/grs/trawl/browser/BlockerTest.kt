package com.grs.trawl.browser

import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.data.BlockListEntity
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.engine.Settings
import java.io.File
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okhttp3.OkHttpClient
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class BlockerTest {
    @get:Rule val tmp = TemporaryFolder()
    private val db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), TrawlDb::class.java).build()
    private val server = MockWebServer().apply { start() }
    private val values = mutableMapOf("ad.enabled" to "true", "ad.filterLists" to "false", "ad.cosmetic" to "true", "ad.autoUpdate" to "true", "ad.custom" to "")
    private val settings = object : Settings {
        override val changes: Flow<String> = emptyFlow()
        override fun bool(key: String) = values.getValue(key) == "true"
        override fun long(key: String) = 0L
        override fun string(key: String) = values.getValue(key)
        override fun list(key: String) = emptyList<String>()
    }
    private val data by lazy { BrowserData(db, File("thumbs")) }
    private var fresh = false
    private var on = emptyList<String>()
    private val blocker by lazy {
        Blocker(tmp.root, db, settings, data, { OkHttpClient() }, { values["ad.filterLists"] = "true" }, { fresh = it }, { on = it })
    }
    private val ad = Req("https://ads.test/x.js", "ads.test", "page.test", ReqType.SCRIPT)

    @After fun tearDown() {
        server.close()
        db.close()
    }

    private suspend fun list(body: String): BlockListEntity {
        server.enqueue(MockResponse(body = body))
        return BlockListEntity("t", "Test", server.url("/list").toString(), "MIT").also { db.blockLists().put(it) }
    }

    @Test fun nothingIsBundledSoNothingIsBlockedUntilAListIsTurnedOn() = runBlocking {
        blocker.reload()
        assertFalse(blocker.blocks(ad))
        assertEquals(0, server.requestCount)
        assertFalse(fresh)
        list("0.0.0.0 ads.test\n")
        assertNull(blocker.setEnabled("t", true))
        assertTrue(blocker.blocks(ad))
        assertTrue(fresh)
        assertEquals(1, blocker.lists().single { it.id == "t" }.rules)
        assertEquals(listOf("t"), on) // what the settings row counts
        assertNull(blocker.setEnabled("t", false))
        assertFalse(blocker.blocks(ad))
    }

    @Test fun ownRulesWinAndASiteCanBeLeftAlone() = runBlocking {
        list("[Adblock Plus 2.0]\n||ads.test^\n##.ad\n")
        blocker.setEnabled("t", true)
        assertEquals("true", values["ad.filterLists"])
        assertEquals(".ad{display:none!important}", blocker.css("page.test"))
        data.changeRule("page.test", false) { it.copy(blocking = false) }
        assertFalse(blocker.blocks(ad))
        assertNull(blocker.css("page.test"))
        data.deleteRule("page.test")
        values["ad.custom"] = "@@ads.test"
        blocker.reload()
        assertFalse(blocker.blocks(ad))
        values["ad.custom"] = ""
        values["ad.filterLists"] = "false"
        blocker.reload()
        assertFalse(blocker.blocks(ad))
    }

    @Test fun aBadAnswerKeepsTheOldListAndAddingNeedsHttps() = runBlocking {
        list("0.0.0.0 ads.test\n")
        blocker.setEnabled("t", true)
        server.enqueue(MockResponse(body = "<html>not a list</html>"))
        assertEquals("E-09", blocker.update()!!.id)
        server.enqueue(MockResponse(code = 500))
        assertEquals("E-28", blocker.update()!!.id)
        assertTrue(blocker.blocks(ad))
        assertEquals("E-35", blocker.add("http://lists.test/a.txt")!!.id)
        assertEquals("E-35", blocker.add("file:///etc/hosts")!!.id)
    }
}
