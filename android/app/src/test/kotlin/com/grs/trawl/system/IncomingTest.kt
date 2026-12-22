package com.grs.trawl.system

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.engine.TestSettings
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class IncomingTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    private fun parse(text: String?) = Incoming.parse(Intent.ACTION_SEND, text, null)

    @Test fun `shared text becomes add, several links add many`() {
        assertEquals("add" to "http://h/a.zip", parse("Look: http://h/a.zip.").let { it!!.kind to it.text })
        assertEquals("addMany" to "http://h/a\nhttps://h/b", parse("http://h/a https://h/b").let { it!!.kind to it.text })
        assertEquals("add" to "no link here", parse("no link here").let { it!!.kind to it.text })
        assertNull(parse("  "))
        assertNull(parse(null))
    }

    @Test fun `viewed web links only`() {
        assertEquals("add", Incoming.parse(Intent.ACTION_VIEW, null, "https://h/a.zip")!!.kind)
        assertNull(Incoming.parse(Intent.ACTION_VIEW, null, "file:///sdcard/a.torrent"))
        assertNull(Incoming.parse(Intent.ACTION_MAIN, "http://h/a", null))
    }

    @Test fun `own extras win and unknown kinds are dropped`() {
        val a = Incoming.read(Incoming.open(context, "fix", 7))!!
        assertEquals("fix", a.kind)
        assertEquals(7L, a.id)
        assertNull(Incoming.read(Incoming.open(context, "evil")))
    }

    private fun handled(intent: Intent) = context.packageManager.queryIntentActivities(intent.setPackage(context.packageName), 0).isNotEmpty()
    private fun view(url: String) = handled(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE))

    @Test fun `the manifest claims file links and shared text, torrent files and magnets`() {
        assertTrue(view("https://h.example/path/file.zip"))
        assertTrue(view("http://h.example/v1.2/app-release.2.0.apk"))
        assertTrue(view("https://h.example/page.html")) // for Trawl's browser
        assertTrue(view("https://h.example/file.torrent"))
        assertTrue(view("magnet:?xt=urn:btih:abc"))
        fun typed(action: String) = handled(Intent(action).setDataAndType(Uri.parse("content://x/1"), "application/x-bittorrent"))
        assertTrue(typed(Intent.ACTION_VIEW))
        assertTrue(handled(Intent(Intent.ACTION_SEND).setType("application/x-bittorrent")))
        assertTrue(handled(Intent(Intent.ACTION_SEND).setType("text/plain")))
        assertEquals("Trawl", context.applicationInfo.loadLabel(context.packageManager).toString())
    }

    @Test fun `file links and web pages are each offered only while their switch is on`() {
        val s = TestSettings()
        fun claim(files: Boolean, pages: Boolean) {
            s.set("au.handleLinks", files); s.set("au.handleBrowser", pages)
            Incoming.claimLinks(context, s)
        }
        claim(files = false, pages = false)
        assertFalse(view("https://h.example/file.zip"))
        assertFalse(view("https://h.example/page.html"))
        assertTrue(view("https://h.example/file.torrent")) // stays with tr.enabled
        claim(files = true, pages = false)
        assertTrue(view("https://h.example/file.zip"))
        assertFalse(view("https://h.example/page.html"))
        claim(files = false, pages = true)
        assertTrue(view("https://h.example/page.html"))
    }

    @Test fun `a page link opens the browser, a file link the add sheet`() {
        fun kind(alias: String) = Incoming.read(
            Intent(Intent.ACTION_VIEW, Uri.parse("https://h/a")).setClassName(context.packageName, "com.grs.trawl$alias"),
        )!!.kind
        assertEquals("browser", kind(".PageLinks"))
        assertEquals("add", kind(".FileLinks"))
    }

    @Test fun `magnet links and torrent files become torrent`() {
        val magnet = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=x"
        fun view(data: String, mime: String? = null) = Incoming.parse(Intent.ACTION_VIEW, null, data, mime)!!.let { it.kind to it.text }
        assertEquals("torrent" to magnet, view(magnet))
        assertEquals("torrent" to "content://x/1", view("content://x/1", "application/x-bittorrent"))
        assertEquals("torrent" to "content://x/a.torrent", view("content://x/a.torrent", "application/octet-stream"))
        assertEquals("torrent" to "https://h/a.torrent?k=1", view("https://h/a.torrent?k=1"))
        assertEquals("torrent" to magnet, parse("see $magnet now").let { it!!.kind to it.text })
        val sent = Incoming.parse(Intent.ACTION_SEND, null, null, "application/x-bittorrent", "content://x/2")!!
        assertEquals("torrent" to "content://x/2", sent.kind to sent.text)
    }
}
