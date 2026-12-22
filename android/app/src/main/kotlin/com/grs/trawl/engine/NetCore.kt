package com.grs.trawl.engine

import com.grs.trawl.data.Download
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeout
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.net.ConnectException
import java.net.ProtocolException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.security.cert.CertPathValidatorException
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import javax.net.ssl.SSLException
import javax.net.ssl.SSLHandshakeException
import javax.net.ssl.SSLPeerUnverifiedException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** The raw facts a name is chosen from. The picker (files package) sanitises and numbers; the engine only hands over. */
class NameInput(
    /** Every response header exactly as received, in order. Empty before the first request. */
    val headers: List<Pair<String, String>>,
    val finalUrl: String,
    val originalUrl: String,
    val contentType: String?,
    /** An extension from the first bytes (zip, gz, pdf, html ...) or null. Used only when the name has none. */
    val sniffedExt: String?,
)
typealias NamePicker = (NameInput) -> String

/** A request in flight. [close] cancels it, which also closes the socket. */
class Open(val call: Call, val response: Response) : Closeable {
    override fun close() {
        call.cancel()
        response.close()
    }
}

/** Everything a download request carries: the person's headers, cookies, referer, user agent and sign-in. */
class RequestContext(
    val url: String,
    private val headers: List<Pair<String, String>>,
    /** (host, `a=b; c=d`) */
    private val cookies: List<Pair<String, String>>,
    referer: String?,
    private val userAgent: String,
    private val basic: StoredCredential?,
) {
    private val originHost = url.toHttpUrl().host
    private val referer = referer?.takeIf { it.isNotBlank() } ?: url

    /** Authorization, Cookie and Referer go to the host the person gave and nowhere else (R-PROBE-6). */
    fun request(url: HttpUrl, range: String? = null, ifRange: String? = null): Request {
        val b = Request.Builder().url(url).get()
        val own = url.host.equals(originHost, ignoreCase = true)
        b.header("User-Agent", userAgent)
        for ((n, v) in headers) {
            if (!own && n.lowercase() in SAME_HOST_ONLY) continue
            b.header(n, v)
        }
        if (own) {
            b.header("Referer", referer)
            basic?.let { b.header("Authorization", okhttp3.Credentials.basic(it.username, it.password)) }
        }
        val cookie = cookies.filter { (h, _) -> url.host.equals(h, true) || url.host.endsWith(".$h", true) }.joinToString("; ") { it.second }
        if (cookie.isNotEmpty()) b.header("Cookie", cookie)
        b.header("Accept-Encoding", "identity")
        range?.let { b.header("Range", it) }
        ifRange?.let { b.header("If-Range", it) }
        return b.build()
    }

    private companion object {
        val SAME_HOST_ONLY = setOf("authorization", "cookie", "referer")
    }
}

internal suspend fun Call.await(): Response = suspendCancellableCoroutine { c ->
    c.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) = c.resumeWithException(e)
        override fun onResponse(call: Call, response: Response) = c.resume(response) { _, _, _ -> response.close() }
    })
}

/** Sends [request] and returns when the headers are in. [headerTimeoutMs] covers connect, TLS and headers (E-16a). */
internal suspend fun OkHttpClient.open(request: Request, headerTimeoutMs: Long): Open {
    val call = newCall(request)
    try {
        val r = withTimeout(headerTimeoutMs) { call.await() }
        return Open(call, r)
    } catch (e: TimeoutCancellationException) {
        throw TrawlError("E-16a", cause = SocketTimeoutException("no headers"))
    }
}

class Followed(val open: Open, val url: HttpUrl, val hops: Int)

/**
 * R-PROBE-6: redirects followed here, never by OkHttp. At most 10 hops; a repeated URL is a loop (E-17a at once);
 * HTTPS to HTTP follows [downgrade] (`ask`, `block` or `allow`). Authorization, Cookie and Referer are dropped when the host
 * changes, by [RequestContext].
 */
internal suspend fun follow(
    client: OkHttpClient, ctx: RequestContext, start: HttpUrl, range: String?, ifRange: String?, downgrade: String, headerTimeoutMs: Long,
): Followed {
    var url = start
    val seen = hashSetOf(url.toString())
    var hops = 0
    while (true) {
        val open = try {
            client.open(ctx.request(url, range, ifRange), headerTimeoutMs)
        } catch (e: IOException) {
            throw classifyIo(e, afterHeaders = false)
        }
        val code = open.response.code
        if (code !in REDIRECTS) return Followed(open, url, hops)
        val loc = open.response.header("Location")
        open.close()
        val next = loc?.let { url.resolve(it) } ?: throw TrawlError("E-28", mapOf("code" to code.toString()), code)
        hops++
        if (hops > 10 || !seen.add(next.toString())) throw TrawlError("E-17a")
        if (url.isHttps && !next.isHttps) when (downgrade) {
            "allow" -> {}
            "block" -> throw TrawlError("E-17b", mapOf("policy" to "block"))
            else -> throw TrawlError("E-17b", mapOf("policy" to "ask", "url" to next.toString()))
        }
        url = next
    }
}

private val REDIRECTS = setOf(301, 302, 303, 307, 308)

/** Maps what OkHttp and the socket throw to the catalogue (05). [afterHeaders] tells a stall (E-16b) from a connect timeout (E-16a). */
internal fun classifyIo(e: Throwable, afterHeaders: Boolean, stalled: Boolean = false): TrawlError {
    if (e is TrawlError) return e
    if (stalled) return TrawlError("E-16b", cause = e)
    // A host with several addresses: the failures after the first one are only "suppressed" on it.
    generateSequence(listOf(e)) { level -> level.flatMap { listOfNotNull(it.cause) + it.suppressed }.ifEmpty { null } }
        .flatten().take(16).forEach { c ->
        if (c is CertPathValidatorException || c is SSLPeerUnverifiedException || c is SSLHandshakeException && c.message?.contains("reset", true) != true)
            return TrawlError("E-23", cause = e)
        if (c is UnknownHostException) return TrawlError("E-21", cause = e)
        val m = c.message.orEmpty()
        if (m.contains("ENOSPC") || m.contains("No space left") || m.contains("EDQUOT")) return TrawlError("E-03", cause = e)
        }
    return when {
        e is SocketTimeoutException -> TrawlError(if (afterHeaders) "E-16b" else "E-16a", cause = e)
        e is ConnectException -> TrawlError("E-22", cause = e)
        e is ProtocolException && e.message?.contains("unexpected end of stream") == true -> TrawlError("E-31", cause = e)
        e is EOFException && afterHeaders -> TrawlError("E-31", cause = e)
        e is SocketException || e is EOFException || e is SSLException -> TrawlError("E-22", cause = e)
        else -> TrawlError(if (afterHeaders) "E-31" else "E-22", cause = e)
    }
}

/** Seconds or an HTTP date, capped at ten minutes (R-SPLIT-3.4). Null when absent or unreadable. */
internal fun retryAfterMs(value: String?, now: Long): Long? {
    val v = value?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    val ms = v.toLongOrNull()?.let { it * 1000 }
        ?: runCatching { ZonedDateTime.parse(v, DateTimeFormatter.RFC_1123_DATE_TIME).toInstant().toEpochMilli() - now }.getOrNull()
        ?: return null
    return ms.coerceIn(0, 600_000)
}

/** The error for a status that is not a success, from a response whose body the caller closes. */
internal fun statusError(r: Response, now: Long, hadProgress: Boolean = false): TrawlError {
    val code = r.code
    val ra = retryAfterMs(r.header("Retry-After"), now)
    val args = buildMap {
        put("code", code.toString())
        ra?.let { put("retryAfterMs", it.toString()) }
    }
    return when (code) {
        401 -> TrawlError("E-08", args + ("basic" to (r.header("WWW-Authenticate")?.startsWith("Basic", true) == true).toString()), code)
        407 -> TrawlError("E-24", args, code)
        403 -> TrawlError(if (hadProgress) "E-05" else "E-08", args, code)
        410 -> TrawlError("E-05", args, code)
        404 -> TrawlError("E-25", args, code)
        408 -> TrawlError("E-16a", args, code)
        429, 503 -> TrawlError("E-10", args, code)
        in 500..599 -> TrawlError("E-27", args, code)
        else -> TrawlError("E-28", args, code)
    }
}

/** What the first bytes say the file is (R-PROBE-5). */
internal object Sniff {
    private fun starts(b: ByteArray, vararg x: Int) = b.size >= x.size && x.indices.all { (b[it].toInt() and 0xFF) == x[it] }

    fun ext(b: ByteArray): String? = when {
        starts(b, 'P'.code, 'K'.code, 3, 4) -> "zip"
        starts(b, 0x1f, 0x8b) -> "gz"
        starts(b, '%'.code, 'P'.code, 'D'.code, 'F'.code) -> "pdf"
        starts(b, 0x89, 'P'.code, 'N'.code, 'G'.code) -> "png"
        starts(b, 0xFF, 0xD8, 0xFF) -> "jpg"
        b.size >= 8 && String(b, 4, 4, Charsets.ISO_8859_1) == "ftyp" -> "mp4"
        starts(b, 0x1A, 0x45, 0xDF, 0xA3) -> "mkv"
        starts(b, '7'.code, 'z'.code, 0xBC, 0xAF) -> "7z"
        starts(b, 'R'.code, 'a'.code, 'r'.code, '!'.code) -> "rar"
        isHtml(b) -> "html"
        else -> null
    }

    fun isHtml(b: ByteArray): Boolean {
        var s = String(b, Charsets.ISO_8859_1).removePrefix("\u00EF\u00BB\u00BF").trimStart().lowercase()
        s = s.take(64)
        return s.startsWith("<!doctype html") || s.startsWith("<html") || s.startsWith("<head") || s.startsWith("<body")
    }
}

internal fun Download.isNonResumableRestart() = resumable == false && downloadedBytes > 0
