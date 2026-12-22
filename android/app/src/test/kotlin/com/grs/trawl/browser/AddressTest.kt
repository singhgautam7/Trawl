package com.grs.trawl.browser

import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AddressTest {
    @Test fun addressesAreOpened() {
        for ((typed, opened) in listOf(
            "example.com" to "https://example.com/",
            " Example.com/a?b=1 " to "https://example.com/a?b=1",
            "http://x.test/p" to "http://x.test/p",
            "192.168.1.1:8080/a" to "http://192.168.1.1:8080/a",
            "localhost:3000" to "http://localhost:3000/",
            "sub.domain.co.uk" to "https://sub.domain.co.uk/",
            "about:blank" to "about:blank",
        )) assertEquals(typed, opened, Address.url(typed))
    }

    @Test fun everythingElseIsSearchedFor() {
        for (typed in listOf("cats", "cats and dogs", "what is 3.14", "3.14", "javascript:alert(1)", "file:///etc/hosts", "data:text/html,x", "content://a/b")) {
            assertNull(typed, Address.url(typed))
        }
        assertEquals("https://duckduckgo.com/?q=cats+%26+dogs", Address.resolve("cats & dogs", "duckduckgo", ""))
        assertEquals("https://s.test/?q=a", Address.search("a", "custom", "https://s.test/?q=%s"))
        assertEquals("https://www.google.com/search?q=a", Address.search("a", "custom", "javascript:%s"))
    }

    @Test fun suggestionsAreReadAndProblemsAreQuiet() {
        MockWebServer().use { server ->
            server.start()
            server.enqueue(MockResponse(body = """["ca",["cats","cars"],[]]"""))
            server.enqueue(MockResponse(body = "<html>"))
            val client = OkHttpClient()
            assertEquals(listOf("cats", "cars"), Address.suggestions(client, server.url("/s?q=").toString(), "c a"))
            assertEquals("/s?q=c+a", server.takeRequest().target)
            assertEquals(emptyList<String>(), Address.suggestions(client, server.url("/s?q=").toString(), "x"))
        }
    }
}
