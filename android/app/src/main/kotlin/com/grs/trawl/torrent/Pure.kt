package com.grs.trawl.torrent

import com.grs.trawl.files.Names
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.URLDecoder
import java.net.URLEncoder

// Everything here is plain code, so it is tested on the JVM without libtorrent.

sealed interface Source {
    class Magnet(val uri: String, val hash: String) : Source
    class Web(val url: String) : Source
    class Content(val uri: String) : Source
    /** A torrent [open][com.grs.trawl.channel.TorrentsApi.open] has already read. */
    class Stored(val hash: String) : Source
}

const val STORED = "trawl-torrent:"

private val HEX40 = Regex("[0-9a-fA-F]{40}")
private val BASE32 = Regex("[A-Za-z2-7]{32}")

/** What a person or an intent gave. Null is E-58. A `file:` path is refused: it could point into our own data. */
fun parseSource(text: String): Source? {
    val s = text.trim()
    return when {
        s.startsWith("magnet:", true) -> magnetHash(s)?.let { Source.Magnet(s, it) }
        HEX40.matches(s) || BASE32.matches(s) -> infoHash(s)?.let { Source.Magnet("magnet:?xt=urn:btih:$it", it) }
        s.startsWith("http://", true) || s.startsWith("https://", true) -> Source.Web(s)
        s.startsWith("content:") -> Source.Content(s)
        s.startsWith(STORED) -> s.removePrefix(STORED).takeIf(HEX40::matches)?.let { Source.Stored(it.lowercase()) }
        else -> null
    }
}

/** 40 hex or 32 base32 characters, as lower case hex. */
fun infoHash(s: String): String? = when {
    HEX40.matches(s) -> s.lowercase()
    BASE32.matches(s) -> {
        var bits = 0L
        var n = 0
        val out = StringBuilder()
        for (c in s.uppercase()) {
            bits = (bits shl 5) or (if (c >= 'A') c - 'A' else c - '2' + 26).toLong()
            n += 5
            while (n >= 4) { n -= 4; out.append(Character.forDigit(((bits shr n) and 15).toInt(), 16)) }
        }
        out.toString()
    }
    else -> null
}

private fun params(magnet: String): List<Pair<String, String>> = magnet.substringAfter('?', "").split('&').mapNotNull {
    val eq = it.indexOf('=')
    if (eq < 1) null else runCatching { it.substring(0, eq).lowercase() to URLDecoder.decode(it.substring(eq + 1), "UTF-8") }.getOrNull()
}

/** The v1 info hash of a magnet link. A link with only a v2 hash is not supported. */
fun magnetHash(magnet: String): String? = params(magnet)
    .filter { (k, v) -> (k == "xt" || k.startsWith("xt.")) && v.startsWith("urn:btih:", true) }
    .firstNotNullOfOrNull { infoHash(it.second.substring(9)) }

fun magnetName(magnet: String): String? = params(magnet).firstOrNull { it.first == "dn" }?.second?.takeIf { it.isNotBlank() }
fun magnetTrackers(magnet: String): List<String> = params(magnet).filter { it.first == "tr" }.map { it.second }.filter(::isTracker).distinct()
/** `x.pe` peers, as host and port. */
fun magnetPeers(magnet: String): List<Pair<String, Int>> = params(magnet).filter { it.first == "x.pe" }.mapNotNull { (_, v) ->
    val port = v.substringAfterLast(':').toIntOrNull()?.takeIf { it in 1..65535 } ?: return@mapNotNull null
    v.substringBeforeLast(':').trim('[', ']').takeIf { it.isNotEmpty() }?.let { it to port }
}

fun magnetOf(hash: String, name: String, trackers: List<String>): String {
    fun enc(s: String) = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
    return "magnet:?xt=urn:btih:$hash&dn=${enc(name)}" + trackers.joinToString("") { "&tr=${enc(it)}" }
}

fun isTracker(url: String) = Regex("(?i)(https?|udp|wss?)://[^\\s/]+\\S*").matches(url)

/** Tracker addresses in free text, one per line or parted by spaces. */
fun trackerLines(text: String): List<String> = text.split(Regex("\\s+")).filter(::isTracker).distinct()

/** A path inside a torrent as clean names, or null when it tries to leave its folder. */
fun safePath(path: String, keepEmoji: Boolean = true): List<String>? {
    if (path.startsWith('/') || path.startsWith('\\')) return null
    val parts = path.split('/', '\\').filter { it.isNotEmpty() && it != "." }
    if (parts.isEmpty() || parts.any { it == ".." }) return null
    return parts.map { Names.sanitise(it, keepEmoji) }
}

// ── sharing ──────────────────────────────────────────────────────────────

/** Where sharing stops. 0 means no limit. */
data class Limits(val enabled: Boolean, val ratio: Double, val minutes: Long, val wifiOnly: Boolean) {
    /** The first limit reached wins. */
    fun reached(uploaded: Long, size: Long, sharedMs: Long): Boolean = !enabled ||
        (ratio > 0 && size > 0 && uploaded >= ratio * size) || (minutes > 0 && sharedMs >= minutes * 60_000)
}

/** The rows that may share now, oldest first, at most [max]. */
fun <T> pickSeeds(waiting: List<T>, max: Int, since: (T) -> Long, allowed: (T) -> Boolean): List<T> =
    waiting.filter(allowed).sortedBy(since).take(max.coerceAtLeast(0))

// ── pieces ───────────────────────────────────────────────────────────────

/** Pieces squeezed into at most 48 cells of 0 to 100. */
fun cells(pieces: Int, have: (Int) -> Boolean): ByteArray {
    val n = minOf(48, pieces.coerceAtLeast(0))
    return ByteArray(n) { i ->
        val from = (i.toLong() * pieces / n).toInt()
        val to = ((i + 1L) * pieces / n).toInt()
        ((from until to).count(have) * 100 / (to - from)).toByte()
    }
}

// ── bencode ──────────────────────────────────────────────────────────────

class Bencode private constructor(private val b: ByteArray) {
    private var i = 0
    /** Where the top dictionary's `info` value lies, when there is one. */
    private var info: IntRange? = null

    private fun value(depth: Int): Any {
        require(depth < 64)
        return when (b[i].toInt().toChar()) {
            'i' -> { i++; number('e') }
            'l' -> { i++; buildList { while (b[i] != 'e'.code.toByte()) add(value(depth + 1)); i++ } }
            'd' -> {
                i++
                val map = LinkedHashMap<String, Any>()
                while (b[i] != 'e'.code.toByte()) {
                    val key = String(bytes())
                    val from = i
                    map[key] = value(depth + 1)
                    if (depth == 0 && key == "info") info = from until i
                }
                i++
                map
            }
            else -> bytes()
        }
    }

    private fun number(end: Char): Long {
        var j = i
        while (b[j] != end.code.toByte()) j++
        return String(b, i, j - i).toLong().also { i = j + 1 }
    }

    private fun bytes(): ByteArray {
        val n = number(':').toInt()
        require(n >= 0 && n <= b.size - i)
        return b.copyOfRange(i, i + n).also { i += n }
    }

    companion object {
        /** The top dictionary and the raw bytes of its `info`, or null when this is not bencode. */
        fun parse(data: ByteArray): Pair<Map<*, *>, ByteArray?>? = runCatching {
            val p = Bencode(data)
            val top = p.value(0) as Map<*, *>
            top to p.info?.let { data.copyOfRange(it.first, it.last + 1) }
        }.getOrNull()

        /** The trackers a torrent file names. */
        fun trackers(data: ByteArray): List<String> {
            val top = parse(data)?.first ?: return emptyList()
            val tiers = (top["announce-list"] as? List<*>).orEmpty().flatMap { (it as? List<*>).orEmpty() }
            return (listOf(top["announce"]) + tiers).mapNotNull { (it as? ByteArray)?.let(::String) }.filter(::isTracker).distinct()
        }

        /** Web addresses that hold the same files (BEP 19). libtorrent 2.1 leaves reading them to us. */
        fun webSeeds(data: ByteArray): List<String> {
            val top = parse(data)?.first ?: return emptyList()
            val several = (top["info"] as? Map<*, *>)?.containsKey("files") == true
            val list = top["url-list"].let { it as? List<*> ?: listOf(it) }
            return list.mapNotNull { (it as? ByteArray)?.let(::String)?.trim() }
                .filter { it.startsWith("http://", ignoreCase = true) || it.startsWith("https://", ignoreCase = true) }
                .map { if (several && !it.endsWith('/')) "$it/" else it }.distinct()
        }

        /** A torrent file around an `info` dictionary. */
        fun torrentFile(info: ByteArray, trackers: List<String>): ByteArray {
            val out = ByteArrayOutputStream()
            fun put(s: String) = out.write(s.toByteArray())
            fun string(s: String) = put("${s.toByteArray().size}:$s")
            put("d")
            if (trackers.isNotEmpty()) {
                string("announce"); string(trackers[0])
                string("announce-list"); put("l"); trackers.forEach { put("l"); string(it); put("e") }; put("e")
            }
            string("info"); out.write(info)
            put("e")
            return out.toByteArray()
        }
    }
}

// ── IP block list ────────────────────────────────────────────────────────

private val IP = Regex("\\d{1,3}(\\.\\d{1,3}){3}|[0-9a-fA-F]*:[0-9a-fA-F:.]+")

/** One line of an eMule `.dat` or a PeerGuardian `.p2p` list, as the range to block. */
fun blockedRange(line: String): Pair<InetAddress, InetAddress>? {
    val s = line.trim()
    if (s.isEmpty() || s.startsWith("#") || s.startsWith("//")) return null
    val dat = s.split(',')
    val range = if (dat.size >= 2 && '-' in dat[0]) {
        if ((dat[1].trim().toIntOrNull() ?: 0) >= 128) return null // the list allows it
        dat[0]
    } else s.substringAfterLast(':') // p2p is "name:from-to"; names may hold colons
    val ends = range.split('-').map { it.trim().split('.').joinToString(".") { p -> p.toIntOrNull()?.toString() ?: p } }
    // Only number addresses: a name would be looked up.
    if (ends.size != 2 || !ends.all(IP::matches)) return null
    return runCatching { InetAddress.getByName(ends[0]) to InetAddress.getByName(ends[1]) }.getOrNull()
}

/** The person's proxy as libtorrent takes it. Its HTTP kind carries no UDP, so nothing may be sent that needs it. */
data class TorrentProxy(val socks: Boolean, val host: String, val port: Int, val user: String, val password: String) {
    fun reaches(tracker: String) = socks || !tracker.trim().startsWith("udp:", ignoreCase = true)

    /** What `tr.discovery` may still use. The local network ways and UPnP would go around the proxy. */
    fun allows(way: String) = when (way) {
        "dht", "utp" -> socks
        "pex" -> true
        else -> false
    }
}

fun torrentProxy(s: com.grs.trawl.engine.Settings): TorrentProxy? =
    if (!s.bool("net.proxy.enabled") || s.string("net.proxy.host").isBlank()) null
    else TorrentProxy(
        s.string("net.proxy.type") == "socks5", s.string("net.proxy.host"), s.int("net.proxy.port"),
        s.string("net.proxy.user"), s.string("net.proxy.password"),
    )
