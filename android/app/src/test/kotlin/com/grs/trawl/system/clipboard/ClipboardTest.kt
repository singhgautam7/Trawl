package com.grs.trawl.system.clipboard

import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class ClipboardTest {
    private val text = "see https://a.example/x.zip and https://a.example/page.html, https://a.example.com and https://a.example/y.apk?k=1"

    @Test fun `offers files, not pages, and skips ignored extensions`() {
        assertEquals(listOf("https://a.example/x.zip", "https://a.example/y.apk?k=1"), ClipboardWatcher.offers(text, false, ""))
        assertEquals(listOf("https://a.example/x.zip"), ClipboardWatcher.offers(text, false, " .APK , exe"))
        assertEquals(3, ClipboardWatcher.offers(text, true, "apk").size)
        assertEquals(emptyList<String>(), ClipboardWatcher.offers("just words", true, ""))
    }
}
