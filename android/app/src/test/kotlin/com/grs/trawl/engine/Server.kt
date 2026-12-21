package com.grs.trawl.engine

import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockResponseBody
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okio.BufferedSink
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger

/** Deterministic bytes: the same (seed, size) is always the same file. */
object Content {
    private val cache = ConcurrentHashMap<Pair<Int, Int>, ByteArray>()
    fun bytes(seed: Int, size: Int): ByteArray = cache.getOrPut(seed to size) {
        var x = seed * 2654435761L + 12345
        ByteArray(size) { x = x xor (x shl 13); x = x xor (x ushr 7); x = x xor (x shl 17); (x ushr 24).toByte() }
    }
    fun sha256(b: ByteArray) = MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }
}

class Req(val path: String, val range: String?, val ifRange: String?, val conn: Int, val at: Long, val headers: Map<String, String>)

/** One file on the test server and how it misbehaves. [hook] may answer a request itself; null means "serve normally". */
class Res(
    var size: Int,
    var seed: Int = 1,
    var etag: String? = "\"v1\"",
    var lastModified: String? = null,
    var ranges: Boolean = true,
    var acceptRangesNone: Boolean = false,
    var chunked: Boolean = false,
    var contentRangeStar: Boolean = false,
    var headers: Map<String, String> = emptyMap(),
    var contentType: String = "application/octet-stream",
    var hook: ((Req, Int) -> MockResponse?)? = null,
    /** Called with the byte offset while a body is written: throw to cut the connection, sleep to stall. */
    var onBody: ((Req, Long) -> Unit)? = null,
    var bodyOverride: ByteArray? = null,
    /** Called when a body ends, cut or not. */
    var onEnd: ((Req) -> Unit)? = null,
) {
    val hits = AtomicInteger()
    val data get() = bodyOverride ?: Content.bytes(seed, size)
    val sha get() = Content.sha256(data)
}

class FileServer : Dispatcher() {
    val server = MockWebServer()
    val files = ConcurrentHashMap<String, Res>()
    val log = CopyOnWriteArrayList<Req>()
    val cut = IOException("cut")

    fun start() = apply { server.dispatcher = this; server.start() }
    fun stop() { runCatching { server.close() } }
    fun url(path: String) = server.url(path).toString()
    fun add(path: String, res: Res) = res.also { files[path] = it }
    fun requests(path: String) = log.filter { it.path == path }

    override fun dispatch(request: RecordedRequest): MockResponse {
        val path = request.url.encodedPath
        val req = Req(path, request.headers["Range"], request.headers["If-Range"], request.connectionIndex, System.currentTimeMillis(), request.headers.toMultimap().mapValues { it.value.first() })
        log += req
        val res = files[path] ?: return MockResponse.Builder().code(404).body("no").build()
        val n = res.hits.incrementAndGet()
        res.hook?.invoke(req, n)?.let { return it }
        return serve(res, req)
    }

    private fun serve(res: Res, req: Req): MockResponse {
        val data = res.data
        val total = data.size.toLong()
        val b = MockResponse.Builder()
        res.etag?.let { b.setHeader("ETag", it) }
        res.lastModified?.let { b.setHeader("Last-Modified", it) }
        res.headers.forEach { (k, v) -> b.setHeader(k, v) }
        b.setHeader("Content-Type", res.contentType)
        b.setHeader("Accept-Ranges", if (res.ranges && !res.acceptRangesNone) "bytes" else "none")
        val m = req.range?.let { Regex("""bytes=(\d*)-(\d*)""").matchEntire(it) }
        // If-Range that doesn't match: a full answer (RFC 9110).
        val validator = req.ifRange?.let { it == res.etag || it == res.lastModified } ?: true
        var from = 0L
        var to = total - 1
        if (m != null && res.ranges && validator) {
            from = m.groupValues[1].toLongOrNull() ?: 0
            to = minOf(m.groupValues[2].toLongOrNull() ?: (total - 1), total - 1)
            if (from >= total && total > 0) return b.code(416).setHeader("Content-Range", "bytes */$total").body("").build()
            if (total == 0L) return b.code(416).setHeader("Content-Range", "bytes */0").body("").build()
            b.code(206).setHeader("Content-Range", "bytes $from-$to/${if (res.contentRangeStar) "*" else total}")
        } else b.code(200)
        val len = to - from + 1
        if (res.chunked) return b.chunkedBody(okio.Buffer().write(data, from.toInt(), len.toInt()), 4096).build()
        b.body(object : MockResponseBody {
            override val contentLength get() = len
            override fun writeTo(sink: BufferedSink) {
                var pos = from
                try {
                    while (pos <= to) {
                        res.onBody?.invoke(req, pos)
                        val n = minOf(16384L, to - pos + 1).toInt()
                        sink.write(data, pos.toInt(), n)
                        sink.flush()
                        pos += n
                    }
                } catch (e: IOException) {
                    if (e !== cut) throw e
                    runCatching { sink.flush(); sink.close() }   // a cut: the client sees the connection end early
                } finally { res.onEnd?.invoke(req) }
            }
        })
        return b.build()
    }
}

fun resp(code: Int, vararg headers: Pair<String, String>, body: String = ""): MockResponse =
    MockResponse.Builder().code(code).apply { headers.forEach { (k, v) -> setHeader(k, v) } }.body(body).build()
