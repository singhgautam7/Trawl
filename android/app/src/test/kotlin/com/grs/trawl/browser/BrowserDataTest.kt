package com.grs.trawl.browser

import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.data.TrawlDb
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class BrowserDataTest {
    private val db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), TrawlDb::class.java).build()
    private var clock = 0L
    private val data = BrowserData(db, File("thumbs"), now = { ++clock })

    @After fun close() = db.close()

    @Test fun aPrivateTabWritesNothing() = runBlocking {
        data.visit("https://secret.test/", "Secret", incognito = true)
        data.retitle("https://secret.test/", "Secret", incognito = true)
        data.saveTabs(listOf(TabRecord(1, "https://secret.test/", "Secret", incognito = true, active = true)))
        data.changeRule("secret.test", incognito = true) { it.copy(blocking = false) }
        assertNull(data.thumbFile(1, incognito = true))
        assertTrue(data.history(null, 0, 10).isEmpty())
        assertTrue(data.tabs().isEmpty())
        assertTrue(db.siteRules().everything().isEmpty())
        // The choice still holds while the tab is open, and only there.
        assertEquals(false, data.rule("secret.test", incognito = true)!!.blocking)
        assertNull(data.rule("secret.test"))
        data.forgetPrivate()
        assertNull(data.rule("secret.test", incognito = true))
    }

    @Test fun aSignInIsSavedForItsHostButNotFromAPrivateTab() = runBlocking {
        data.saveSignIn("a.test", "me", byteArrayOf(1), incognito = true)
        assertEquals(0, db.downloads().hostCredentials().size)
        data.saveSignIn("a.test", "me", byteArrayOf(1), incognito = false)
        data.saveSignIn("a.test", "you", byteArrayOf(2), incognito = false)
        assertEquals("you", db.downloads().hostCredentials().single().username)
    }

    @Test fun historyIsNewestFirstSearchablePagedAndReloadsAreOneVisit() = runBlocking {
        data.visit("https://a.test/", "Apples", false)
        data.visit("https://b.test/100%", "Bananas", false)
        data.visit("https://b.test/100%", "", false)
        data.visit("about:blank", "", false)
        data.visit("https://c.test/", "Cherries", false)
        data.retitle("https://c.test/", "Cherry jam", false)
        assertEquals(listOf("Cherry jam", "Bananas", "Apples"), data.history(null, 0, 10).map { it.title })
        assertEquals(listOf("Bananas"), data.history(null, 1, 1).map { it.title })
        assertEquals(listOf("Apples"), data.history("appl", 0, 10).map { it.title })
        // A percent sign is a percent sign.
        assertEquals(listOf("Bananas"), data.history("%", 0, 10).map { it.title })
        data.deleteHistory(data.history("jam", 0, 10).map { it.id })
        assertEquals(2, data.history(null, 0, 10).size)
        data.clearHistory()
        assertTrue(data.history(null, 0, 10).isEmpty())
    }

    @Test fun bookmarkFoldersCountSearchMoveAndDelete() = runBlocking {
        val page = data.saveBookmark(0, "Page", "https://p.test/", null, false)
        val folder = data.saveBookmark(0, "Folder", null, null, true)
        val inner = data.saveBookmark(0, "Inner", null, folder, true)
        data.saveBookmark(0, "Deep", "https://deep.test/", inner, false)
        assertEquals(listOf("Page" to 0, "Folder" to 1), data.bookmarks(null, null, false).map { it.first.title to it.second })
        assertEquals(listOf("Folder", "Page"), data.bookmarks(null, null, true).map { it.first.title })
        assertEquals(listOf("Deep"), data.bookmarks(null, "deep.te", false).map { it.first.title })
        assertTrue(data.bookmarked("https://p.test/"))
        // A folder can't be moved inside itself.
        data.saveBookmark(folder, "Folder", null, inner, true)
        assertNull(data.bookmarks(null, "Folder", false).single().first.parentId)
        data.saveBookmark(page, "Page", "https://p.test/", folder, false)
        data.deleteBookmarks(listOf(folder))
        assertTrue(data.bookmarks(null, null, false).isEmpty())
        assertTrue(db.bookmarks().everything().isEmpty())
    }

    @Test fun siteRulesLastAndBlockedCountsAddUp() = runBlocking {
        data.changeRule("a.test", false) { it.copy(desktop = true) }
        data.changeRule("a.test", false) { it.copy(blocking = false) }
        val again = BrowserData(db, File("thumbs")).apply { init() }
        assertEquals(true, again.rule("a.test")!!.desktop)
        assertEquals(false, again.rule("a.test")!!.blocking)
        again.deleteRule("a.test")
        assertTrue(again.siteRules().isEmpty())
        data.addBlocked(3)
        data.addBlocked(4)
        assertEquals(7L, data.blockedThisMonth())
    }
}
