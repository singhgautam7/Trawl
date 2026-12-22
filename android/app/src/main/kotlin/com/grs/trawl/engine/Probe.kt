package com.grs.trawl.engine

import com.grs.trawl.data.Download
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import java.io.Closeable
import java.io.IOException
import java.util.Base64

/**
 * What the first request learned (R-PROBE-1 to 8). The response stays open in [open] and becomes part 1 of the
 * download (R-PROBE-2); the caller must [close] it when it is not used.
 */
class ProbeResult(
    val open: Open?,
    val finalUrl: HttpUrl,
    val hops: Int,
    /** -1 when unknown. */
    val total: Long,
    /** The server honours `Range`. A 200 answer is not resumable. */
    val resumable: Boolean,
    /** The body is a transport compression to undo while saving (R-PROBE-8): one connection, no resume. */
    val decode: Boolean,
    val zeroByte: Boolean,
    val etag: String?,
    val lastModified: String?,
    val mime: String?,
    val name: String,
    /** (md5 | sha1 | sha256, lower-case hex) the server announced, or null. */
    val hash: Pair<String, String>?,
) : Closeable {
    override fun close() {
        open?.close()
    }
}

/** R-PROBE-1: one GET with `Range: bytes=0-`, never HEAD. */
class Prober(private val namePicker: NamePicker, private val clock: () -> Long) {

    suspend fun probe(
        client: OkHttpClient, ctx: RequestContext, d: Download, start: HttpUrl, downgrade: String, headerTimeoutMs: Long,
    ): ProbeResult {
        var f = follow(client, ctx, start, "bytes=0-", null, downgrade, headerTimeoutMs)
        try {
            if (f.open.response.code == 416) {
                // Probably an empty file: ask again without a range, once (R-PROBE-3).
                f.open.close()
                f = follow(client, ctx, start, null, null, downgrade, headerTimeoutMs)
                if (f.open.response.code == 200 && f.open.response.body.contentLength() == 0L) {
                    val r = f.open.response
                    val res = result(f, d, 0, resumable = false, decode = false, zero = true, sniff = ByteArray(0))
                    r.close()
                    return res
                }
            }
            val r = f.open.response
            val total: Long
            var resumable: Boolean
            when (r.code) {
                206 -> {
                    val m = CONTENT_RANGE.matchEntire(r.header("Content-Range").orEmpty().trim())
                        ?: throw TrawlError("E-30", mapOf("why" to "no Content-Range"))
                    if (m.groupValues[1].toLong() != 0L) throw TrawlError("E-30", mapOf("why" to "start"))
                    total = m.groupValues[3].toLongOrNull() ?: -1
                    resumable = true
                }
                200 -> {
                    val cl = r.body.contentLength()
                    total = if (cl >= 0) cl else -1
                    resumable = false
                }
                else -> throw statusError(r, clock(), hadProgress = d.downloadedBytes > 0)
            }
            val src = r.body.source()
            val sniff = try {
                src.request(512)
                src.peek().readByteArray(minOf(512L, src.buffer.size))
            } catch (e: IOException) {
                throw classifyIo(e, afterHeaders = true)
            }
            val name = nameOf(f, d, sniff)
            val ext = name.substringAfterLast('.', "").lowercase()
            // What the links themselves asked for; the chosen name may carry an ".html" the picker added.
            fun linkExt(u: HttpUrl) = u.pathSegments.last().substringAfterLast('.', "").lowercase()
            val asked = linkExt(start)
            val pageLink = linkExt(f.url) in HTML_EXT && (asked.isEmpty() || asked in HTML_EXT)
            val mime = mimeOf(r)

            // R-PROBE-8: identity was asked for. A compression that is still there is undone unless the file is itself an archive.
            val ce = r.header("Content-Encoding")?.trim()?.lowercase()
            val decode = ce in setOf("gzip", "x-gzip", "deflate") && ext !in ARCHIVES
            if (decode) resumable = false

            // R-PROBE-5.1: a web page where a file was expected.
            val htmlType = mime == "text/html" || mime == "application/xhtml+xml" || Sniff.isHtml(sniff)
            val attachment = r.header("Content-Disposition")?.trimStart()?.startsWith("attachment", true) == true
            if (htmlType && !attachment && !pageLink && !d.allowHtml) throw TrawlError("E-09", mapOf("url" to f.url.toString()))

            if (r.code == 200 && total == 0L) {
                val res = result(f, d, 0, resumable = false, decode = false, zero = true, sniff = sniff)
                r.close()
                return res
            }
            return result(f, d, if (decode) -1 else total, resumable, decode, zero = false, sniff = sniff, keep = true)
        } catch (e: Throwable) {
            f.open.close()
            throw e
        }
    }

    private fun mimeOf(r: okhttp3.Response) = r.body.contentType()?.let { "${it.type}/${it.subtype}".lowercase() }

    private fun nameOf(f: Followed, d: Download, sniff: ByteArray): String {
        val r = f.open.response
        return namePicker(NameInput(r.headers.map { it.first to it.second }, f.url.toString(), d.url, r.header("Content-Type"), Sniff.ext(sniff)))
    }

    private fun result(f: Followed, d: Download, total: Long, resumable: Boolean, decode: Boolean, zero: Boolean, sniff: ByteArray, keep: Boolean = false): ProbeResult {
        val r = f.open.response
        return ProbeResult(
            open = if (keep) f.open else null, finalUrl = f.url, hops = f.hops, total = total, resumable = resumable && !zero,
            decode = decode, zeroByte = zero, etag = r.header("ETag"), lastModified = r.header("Last-Modified"), mime = mimeOf(r),
            name = nameOf(f, d, sniff), hash = announcedHash(r.headers.map { it.first.lowercase() to it.second }, decode),
        )
    }

    companion object {
        private val CONTENT_RANGE = Regex("""bytes\s+(\d+)-(\d+)/(\d+|\*)""", RegexOption.IGNORE_CASE)
        private val HTML_EXT = setOf("htm", "html", "xhtml", "php", "asp", "aspx", "jsp")
        private val ARCHIVES = setOf("gz", "tgz", "zip", "br", "bz2", "xz", "7z", "rar", "zst", "z")

        /** `X-Expected-*` and `X-Checksum-*` (hex), `Digest` and `Content-MD5` (base64). The last two describe the encoded body, so not when decoding. */
        fun announcedHash(headers: List<Pair<String, String>>, decode: Boolean): Pair<String, String>? {
            val found = mutableMapOf<String, String>()
            for ((n, v) in headers) {
                val t = v.trim()
                when (n) {
                    "x-expected-sha256", "x-checksum-sha256" -> found["sha256"] = t.lowercase()
                    "x-expected-sha1", "x-checksum-sha1" -> found["sha1"] = t.lowercase()
                    "x-expected-md5", "x-checksum-md5" -> found["md5"] = t.lowercase()
                    "content-md5" -> if (!decode) b64hex(t)?.let { found.putIfAbsent("md5", it) }
                    "digest" -> if (!decode) t.split(',').forEach { p ->
                        val (alg, value) = p.trim().split('=', limit = 2).let { it[0].lowercase() to it.getOrElse(1) { "" } }
                        val type = mapOf("sha-256" to "sha256", "sha-1" to "sha1", "md5" to "md5")[alg]
                        if (type != null) b64hex(value)?.let { found.putIfAbsent(type, it) }
                    }
                }
            }
            val len = mapOf("sha256" to 64, "sha1" to 40, "md5" to 32)
            return listOf("sha256", "sha1", "md5").firstOrNull { found[it]?.length == len[it] }?.let { it to found.getValue(it) }
        }

        private fun b64hex(s: String): String? =
            runCatching { Base64.getDecoder().decode(s).joinToString("") { "%02x".format(it) } }.getOrNull()
    }
}
