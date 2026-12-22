package com.grs.trawl.system

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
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
        assertNull(Incoming.parse(Intent.ACTION_VIEW, null, "magnet:?xt=urn:btih:abc"))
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

    @Test fun `the manifest claims file links and shared text, never torrents or magnets`() {
        assertTrue(view("https://h.example/path/file.zip"))
        assertTrue(view("http://h.example/v1.2/app-release.2.0.apk"))
        assertFalse(view("https://h.example/page.html"))
        assertFalse(view("https://h.example/file.torrent"))
        assertFalse(view("magnet:?xt=urn:btih:abc"))
        assertTrue(handled(Intent(Intent.ACTION_SEND).setType("text/plain")))
        assertEquals("Trawl", context.applicationInfo.loadLabel(context.packageManager).toString())
    }
}
