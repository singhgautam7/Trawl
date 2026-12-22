package com.grs.trawl.browser

import kotlinx.coroutines.runBlocking
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okhttp3.OkHttpClient
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class GrabberTest {
    private val server = MockWebServer()
    private val asked = ArrayList<String>()
    private var robots = MockResponse(code = 404)
    private var clock = 0L
    private val sleeps = ArrayList<Long>()

    private fun page(body: String) = MockResponse.Builder().addHeader("Content-Type", "text/html").body(body).build()

    @Before fun start() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                synchronized(asked) { asked += "${request.method} ${request.target}" }
                return when (request.target) {
                    "/robots.txt" -> robots
                    "/" -> page("""<a href="a.pdf">a</a> <a href='/big.zip'>b</a> <a href="next">n</a> <a href="http://other.invalid/x.pdf">o</a> <img src="logo.png">""")
                    "/next" -> page("""<a href="c.pdf">c</a> <a href="deeper">d</a> <a href="/">home</a>""")
                    "/deeper" -> page("""<a href="d.pdf">d</a>""")
                    "/moved" -> MockResponse.Builder().code(302).addHeader("Location", "/private/page").build()
                    else -> MockResponse.Builder().addHeader("Content-Length", if (request.target == "/big.zip") "5000" else "100").build()
                }
            }
        }
        server.start()
    }

    @After fun stop() = server.close()

    private fun grab(depth: Int = 0, maxFiles: Int = 100, maxBytes: Long? = null, kinds: Set<String> = emptySet(), path: String = "/", filter: String? = null): List<Grabbed> {
        val out = ArrayList<Grabbed>()
        val grabber = Grabber(OkHttpClient(), "Trawl test", paceMs = 500, now = { clock }, sleep = { sleeps += it; clock += it })
        runBlocking {
            grabber.run(GrabRequest(listOf(server.url(path).toString()), kinds, depth, true, maxFiles, maxBytes, filter), { out += it }, {})
        }
        return out
    }

    private fun names(found: List<Grabbed>) = found.map { it.name }

    @Test fun depthZeroReadsOnePage() {
        assertEquals(listOf("a.pdf", "big.zip", "logo.png"), names(grab()))
        assertFalse(asked.contains("GET /next"))
    }

    @Test fun depthCountSizeKindAndFilterLimits() {
        assertEquals(listOf("a.pdf", "c.pdf"), names(grab(depth = 1, kinds = setOf("document"))))
        assertFalse(asked.contains("GET /deeper"))
        assertEquals(listOf("a.pdf", "c.pdf", "d.pdf"), names(grab(depth = 2, kinds = setOf("document"))))
        assertEquals(1, grab(depth = 2, maxFiles = 1).size)
        assertFalse(names(grab(maxBytes = 1000)).contains("big.zip"))
        assertEquals(listOf("big.zip"), names(grab(filter = "\\.zip$")))
    }

    @Test fun requestsToOneHostArePaced() {
        grab(depth = 1)
        // The first request goes at once; every later one waits out the gap.
        assertEquals(asked.size - 1, sleeps.size)
        assertTrue(sleeps.all { it == 500L })
    }

    @Test fun robotsIsFollowedEvenAfterARedirect() {
        robots = MockResponse(body = "User-agent: *\nDisallow: /private\nDisallow: /a.pdf\nCrawl-delay: 2")
        assertEquals(listOf("big.zip", "logo.png"), names(grab()))
        assertFalse(asked.any { it.contains("a.pdf") })
        assertTrue(sleeps.contains(2000L))
        grab(path = "/moved")
        assertFalse(asked.any { it.contains("/private") })
    }

    @Test fun aRobotsFileThatFailsClosesTheSite() {
        robots = MockResponse(code = 503)
        assertTrue(grab().isEmpty())
        assertEquals(listOf("GET /robots.txt"), asked)
    }

    @Test fun longestRuleWinsAndOurOwnGroupBeatsTheStar() {
        val r = Robots.parse("User-agent: *\nDisallow: /\n\nUser-agent: Trawl\nDisallow: /a\nAllow: /a/b\nDisallow: /*.zip$")
        assertFalse(r.allows("/a/x"))
        assertTrue(r.allows("/a/b/c"))
        assertTrue(r.allows("/other"))
        assertFalse(r.allows("/f.zip"))
        assertTrue(r.allows("/f.zip.txt"))
    }

    @Test fun linksWithoutQuotesAreFound() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest) = when (request.target) {
                "/" -> page("""<base href=/files/><a href=doc.pdf>d</a> <img src=p1.jpg width=150> <a class=x href=a.zip>z</a>""")
                else -> MockResponse(code = 404)
            }
        }
        assertEquals(listOf("doc.pdf", "p1.jpg", "a.zip"), names(grab()))
    }

    private fun problem(url: String = server.url("/").toString()) = runBlocking {
        Grabber(OkHttpClient(), "Trawl test", paceMs = 0, sleep = {}).run(GrabRequest(listOf(url), emptySet(), 1, true, 10), {}, {})
    }

    @Test fun aStartPageThatCannotBeReadSaysWhy() {
        assertEquals(null, problem())
        assertEquals("E-35", problem("not an address")?.id)
        assertEquals("E-35", problem("https://www.youtube.com/watch?v=x")?.id)
        assertEquals("E-21", problem("http://nowhere.invalid/")?.id)
        fun answers(r: MockResponse) {
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest) = if (request.target == "/robots.txt") robots else r
            }
        }
        answers(MockResponse(code = 404))
        assertEquals("E-25", problem()?.id)
        answers(MockResponse(code = 418))
        assertEquals(ListProblem("E-28", mapOf("code" to "418")), problem())
        answers(MockResponse(body = "plain words"))
        assertEquals(ListProblem("E-28", mapOf("code" to "200")), problem())
        robots = MockResponse(body = "User-agent: *\nDisallow: /")
        assertEquals("E-05", problem()?.id)
        robots = MockResponse(code = 503)
        assertEquals("E-27", problem()?.id)
    }
}
