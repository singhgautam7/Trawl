package com.grs.trawl.system.speed

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.Response
import okio.BufferedSink

/** Where and how much (decision D16). `GET __down?bytes=N` and `POST __up?bytes=N`; no token. */
data class SpeedTestConfig(
    val base: String = "https://speed.cloudflare.com",
    /** One per parallel connection. */
    val parallel: List<String> = List(4) { "https://t$it.speed.cloudflare.com" },
    val pings: Int = 8,
    val downMs: Long = 10_000,
    val upMs: Long = 8_000,
    val firstRequest: Long = 100_000,
    /** A download of 100,000,000 is refused. */
    val maxRequest: Long = 25_000_000,
    /** Never asked for or sent, both directions together. */
    val cap: Long = 200_000_000,
    /** The part of [cap] the download may use. */
    val downCap: Long = 150_000_000,
    val tickMs: Long = 200,
)

/** [phase] is ping, download or upload. */
data class Reading(val phase: String, val bps: Long, val fraction: Double, val pingMs: Int?, val secondsLeft: Int?)

data class Speeds(val downBps: Long, val upBps: Long, val pingMs: Int)

/** The server refused, or the network failed. There is no retry. */
class SpeedFailed(cause: Throwable? = null) : Exception(cause)

/**
 * One test. Sends no cookies and no results, and reads nothing from a reply but its status and body: Cloudflare's
 * `cf-meta-*` headers hold the IP address and place. Cancelling the coroutine cancels the requests at once.
 */
class SpeedTest(client: OkHttpClient, private val config: SpeedTestConfig = SpeedTestConfig()) {
    private val client = client.newBuilder().callTimeout(config.downMs + config.upMs, TimeUnit.MILLISECONDS).build()

    /** Bytes asked for or sent so far. Reserved before each request, so the cap can't be passed. */
    private val used = AtomicLong()

    suspend fun run(report: (Reading) -> Unit): Speeds {
        val ping = ping(report)
        val down = phase("download", config.downMs, config.downCap, ping, report)
        val up = phase("upload", config.upMs, config.cap, ping, report)
        return Speeds(down, up, ping)
    }

    private fun request(host: String, path: String, bytes: Long) =
        Request.Builder().url("$host/$path?bytes=$bytes").header("User-Agent", "Trawl").header("Cache-Control", "no-store")

    private fun Response.checked() = apply { if (!isSuccessful) throw SpeedFailed() }

    /** The median time to the first byte of an empty download. The first also opens the connection, so it isn't counted. */
    private suspend fun ping(report: (Reading) -> Unit): Int {
        val times = ArrayList<Long>()
        for (i in 0..config.pings) {
            report(Reading("ping", 0, i.toDouble() / (config.pings + 1), null, null))
            val call = client.newCall(request(config.base, "__down", 0).build())
            val began = System.nanoTime()
            cancelling(call) { call.execute().use { it.checked() } }
            if (i > 0) times += System.nanoTime() - began
        }
        return ((times.sorted()[times.size / 2] + 500_000) / 1_000_000).toInt()
    }

    /** Runs a blocking call so that cancelling the coroutine cancels it. */
    private suspend fun cancelling(call: Call, block: () -> Unit) = suspendCancellableCoroutine<Unit> { c ->
        c.invokeOnCancellation { call.cancel() }
        Dispatchers.IO.asExecutor().execute {
            val result = runCatching(block)
            c.resumeWith(result.recoverCatching { throw if (it is SpeedFailed) it else SpeedFailed(it) })
        }
    }

    /** Runs the connections until the time or the bytes are used up, and returns bytes per second. */
    private suspend fun phase(name: String, ms: Long, limit: Long, ping: Int, report: (Reading) -> Unit): Long {
        val moved = AtomicLong()
        val over = AtomicBoolean()
        val failed = AtomicBoolean()
        val calls: MutableSet<Call> = ConcurrentHashMap.newKeySet()
        val start = System.nanoTime()
        fun elapsed() = (System.nanoTime() - start) / 1_000_000
        fun end() {
            over.set(true)
            calls.forEach { it.cancel() }
        }
        val warmup = ms / 5
        var warmMs = 0L
        var warmBytes = 0L
        // The screen moves to this phase at once.
        report(Reading(name, 0, 0.0, ping, (ms / 1000).toInt()))
        coroutineScope {
            // Undispatched and first, so its `finally` is in place before any request: that is what Stop relies on.
            val ticker = launch(start = CoroutineStart.UNDISPATCHED) {
                val window = ArrayDeque<Pair<Long, Long>>()
                window.add(0L to 0L)
                try {
                    while (!over.get()) {
                        delay(config.tickMs)
                        val t = elapsed()
                        val bytes = moved.get()
                        if (warmMs == 0L && t >= warmup) {
                            warmMs = t
                            warmBytes = bytes
                        }
                        window.add(t to bytes)
                        while (window.size > 2 && t - window.first().first > WINDOW_MS) window.removeFirst()
                        val (t0, b0) = window.first()
                        val fraction = maxOf(t.toDouble() / ms, used.get().toDouble() / limit).coerceAtMost(1.0)
                        report(Reading(name, (bytes - b0) * 1000 / (t - t0).coerceAtLeast(1), fraction, ping, ((ms - t + 999) / 1000).toInt().coerceAtLeast(0)))
                        if (t >= ms) end()
                    }
                } finally {
                    // Also the way out when the test is stopped.
                    end()
                }
            }
            val workers = config.parallel.map { host ->
                launch(Dispatchers.IO) {
                    var size = config.firstRequest
                    while (!over.get()) {
                        val n = take(size, limit)
                        if (n <= 0) break
                        val began = System.nanoTime()
                        try {
                            transfer(name, host, n, moved, over, calls)
                        } catch (e: Exception) {
                            // Cancelled because the phase ended, or a real failure that ends the test.
                            if (!over.get()) {
                                failed.set(true)
                                end()
                            }
                            break
                        }
                        // The next request should take about a second.
                        val took = (System.nanoTime() - began).coerceAtLeast(1)
                        size = (n * 1e9 / took).toLong().coerceIn(config.firstRequest, config.maxRequest)
                    }
                }
            }
            workers.joinAll()
            ticker.cancel()
        }
        val took = elapsed().coerceAtMost(ms).coerceAtLeast(1)
        val bytes = moved.get()
        if (failed.get() || bytes == 0L) throw SpeedFailed()
        // Without the slow start, when the phase lasted long enough to have one.
        return if (warmMs in 1 until took && bytes > warmBytes) (bytes - warmBytes) * 1000 / (took - warmMs) else bytes * 1000 / took
    }

    private fun take(want: Long, limit: Long): Long {
        while (true) {
            val now = used.get()
            val n = minOf(want, limit - now)
            if (n <= 0) return 0
            if (used.compareAndSet(now, now + n)) return n
        }
    }

    private fun transfer(phase: String, host: String, n: Long, moved: AtomicLong, over: AtomicBoolean, calls: MutableSet<Call>) {
        val up = phase == "upload"
        val builder = request(host, if (up) "__up" else "__down", n)
        if (up) builder.post(Zeros(n, moved))
        val call = client.newCall(builder.build())
        calls.add(call)
        try {
            // After adding: the end of the phase either sees the call or is seen here.
            if (over.get()) return
            call.execute().use { response ->
                response.checked()
                if (up) return
                val source = response.body.source()
                val buffer = ByteArray(CHUNK)
                var left = n
                while (left > 0) {
                    val read = source.read(buffer, 0, minOf(left, CHUNK.toLong()).toInt())
                    if (read < 0) throw IOException("short body")
                    left -= read
                    moved.addAndGet(read.toLong())
                }
            }
        } finally {
            calls.remove(call)
        }
    }

    private class Zeros(private val length: Long, private val moved: AtomicLong) : RequestBody() {
        override fun contentType() = null
        override fun contentLength() = length
        override fun isOneShot() = true
        override fun writeTo(sink: BufferedSink) {
            val buffer = ByteArray(CHUNK)
            var left = length
            while (left > 0) {
                val n = minOf(left, CHUNK.toLong()).toInt()
                sink.write(buffer, 0, n)
                sink.flush()
                left -= n
                moved.addAndGet(n.toLong())
            }
        }
    }

    private companion object {
        const val CHUNK = 64 * 1024
        const val WINDOW_MS = 1000
    }
}
