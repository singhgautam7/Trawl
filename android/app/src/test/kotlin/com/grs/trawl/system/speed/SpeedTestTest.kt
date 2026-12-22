package com.grs.trawl.system.speed

import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okhttp3.OkHttpClient
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout

class SpeedTestTest {
    @get:Rule val timeout: Timeout = Timeout(60, TimeUnit.SECONDS)

    private class Seen(val path: String, val bytes: Long, val cookie: String?)

    private val seen = CopyOnWriteArrayList<Seen>()
    private val server = MockWebServer()
    @Volatile private var refuse: (Seen) -> Int? = { null }
    @Volatile private var slow = false

    private fun start(): SpeedTestConfig {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val s = Seen(request.url.encodedPath, request.url.queryParameter("bytes")!!.toLong(), request.headers["Cookie"])
                seen += s
                refuse(s)?.let { return MockResponse.Builder().code(it).build() }
                val b = MockResponse.Builder().addHeader("Set-Cookie", "a=b").addHeader("cf-meta-ip", "1.2.3.4")
                if (s.path == "/__down") {
                    b.body(Buffer().write(ByteArray(s.bytes.toInt())))
                    if (slow && s.bytes > 0) b.throttleBody(1000, 100, TimeUnit.MILLISECONDS)
                }
                return b.build()
            }
        }
        server.start()
        val url = server.url("/").toString().trimEnd('/')
        return SpeedTestConfig(
            base = url, parallel = List(4) { url }, pings = 3, downMs = 3000, upMs = 3000,
            maxRequest = 500_000, cap = 6_000_000, downCap = 4_000_000, tickMs = 20,
        )
    }

    @After fun stop() = server.close()

    private fun asked(path: String) = seen.filter { it.path == path }.sumOf { it.bytes }

    @Test fun `measures both ways and stops at the data cap`() = runBlocking {
        val config = start()
        val phases = CopyOnWriteArrayList<Reading>()
        val speeds = SpeedTest(OkHttpClient(), config).run { phases += it }
        assertTrue(speeds.downBps > 0 && speeds.upBps > 0)
        assertEquals(config.downCap, asked("/__down"))
        assertEquals(config.cap - config.downCap, asked("/__up"))
        assertTrue(seen.all { it.bytes <= config.maxRequest && it.cookie == null })
        assertEquals(listOf("ping", "download", "upload"), phases.map { it.phase }.distinct())
        assertTrue(phases.filter { it.phase != "ping" }.all { it.pingMs == speeds.pingMs && it.secondsLeft!! in 0..3 && it.fraction <= 1.0 })
        assertNull(phases.first().pingMs)
    }

    @Test fun `stop cancels at once`() = runBlocking {
        val config = start()
        slow = true
        val job = launch(Dispatchers.IO) { SpeedTest(OkHttpClient(), config.copy(downMs = 30_000)).run {} }
        while (seen.none { it.bytes > 0 }) delay(10)
        val began = System.currentTimeMillis()
        job.cancelAndJoin()
        assertTrue(System.currentTimeMillis() - began < 2000)
        val count = seen.size
        delay(300)
        assertEquals(count, seen.size)
        assertEquals(0, asked("/__up"))
    }

    private fun failsAfter(config: SpeedTestConfig) = runBlocking {
        try {
            SpeedTest(OkHttpClient(), config).run {}
            fail("expected a failure")
        } catch (e: SpeedFailed) {
            delay(200)
        }
    }

    @Test fun `429 on the first request ends the test`() {
        val config = start()
        refuse = { 429 }
        failsAfter(config)
        assertEquals(1, seen.size)
    }

    @Test fun `429 while downloading ends the test with no retry`() {
        val config = start()
        refuse = { s -> 429.takeIf { s.bytes > 0 } }
        failsAfter(config)
        assertTrue("one per connection at most", seen.count { it.bytes > 0 } <= config.parallel.size)
        assertEquals(0, asked("/__up"))
    }

    @Test fun `403 while uploading ends the test`() {
        val config = start()
        refuse = { s -> 403.takeIf { s.path == "/__up" } }
        failsAfter(config)
        assertTrue(seen.count { it.path == "/__up" } <= config.parallel.size)
    }
}
