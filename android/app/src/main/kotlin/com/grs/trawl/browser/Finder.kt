package com.grs.trawl.browser

import com.grs.trawl.engine.TrawlError
import com.grs.trawl.files.Kinds
import com.grs.trawl.streams.refuseProtected
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** One thing found on a page. [stream] is "hls" or "dash". */
data class Found(
    val id: String,
    val url: String,
    val title: String,
    val kind: String,
    val size: Long = -1,
    val mime: String? = null,
    val stream: String? = null,
    val quality: String? = null,
    val isProtected: Boolean = false,
    val likelyAd: Boolean = false,
)

/**
 * What one page has to offer. Addresses come from the request log, the download listener and the page script,
 * so all of it is untrusted. Playlists are grouped with their variants. Safe to call from any thread.
 */
class Finder(private val extraTypes: Set<String> = emptySet()) {
    private val items = LinkedHashMap<String, Found>()
    private val variants = HashMap<String, String>() // variant address -> master address
    private val removed = HashSet<String>()
    private var protectedPage = false
    private var next = 0

    /**
     * Offers an address. [tag] is what the page used it in: video, audio, link, or null for a plain request.
     * Returns the new item, or null when it isn't one or is already known.
     */
    @Synchronized
    fun offer(url: String, tag: String? = null, mime: String? = null, title: String = ""): Found? {
        if (items.size >= MAX_ITEMS || url.length > MAX_URL || url in items || url in variants || url in removed) return null
        val parsed = url.toHttpUrlOrNull() ?: return null
        if (unsupported(parsed.host)) return null
        val name = parsed.pathSegments.lastOrNull().orEmpty()
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext == "ts" || ext == "m4s") return null // pieces of a stream
        val cleanMime = mime?.substringBefore(';')?.trim()?.lowercase()
        val stream = when {
            ext == "m3u8" || cleanMime?.contains("mpegurl") == true -> "hls"
            ext == "mpd" || cleanMime == "application/dash+xml" -> "dash"
            else -> null
        }
        val byName = Kinds.of(name, cleanMime)
        val kind = when {
            stream != null -> "video"
            tag == "video" || cleanMime?.startsWith("video/") == true -> "video"
            tag == "audio" || cleanMime?.startsWith("audio/") == true -> "music"
            byName == "video" || byName == "music" || byName == "subtitle" -> byName
            // Pictures and pages are never "found files"; other files only when the page links to them.
            (tag == "link" || tag == null) && ext in FILES -> byName
            ext.isNotEmpty() && ext in extraTypes -> byName
            else -> return null
        }
        val item = Found(
            id = "f${++next}", url = url, title = title.take(MAX_TITLE).ifBlank { name.ifBlank { parsed.host } }, kind = kind,
            mime = cleanMime, stream = stream, isProtected = protectedPage && kind == "video",
            likelyAd = AD.containsMatchIn(parsed.host + parsed.encodedPath),
        )
        items[url] = item
        return item
    }

    /**
     * A message from the page script: `[{"u": address, "t": video|audio|link}]`, or `{"t": "encrypted"}` when
     * the player asks for a key. The page can send anything through the same door, so it is read as untrusted.
     */
    fun fromScript(message: String): List<Found> {
        if (message.length > MAX_MESSAGE) return emptyList()
        val entries = runCatching { Json.parseToJsonElement(message) as? JsonArray }.getOrNull() ?: return emptyList()
        return entries.take(100).mapNotNull { e ->
            val o = e as? JsonObject ?: return@mapNotNull null
            fun text(key: String) = (o[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
            when (val tag = text("t")) {
                "encrypted" -> { protect(); null }
                "video", "audio", "link" -> text("u")?.let { offer(it, tag) }
                else -> null
            }
        }
    }

    /** The text of a playlist that was found: marks protection and takes its variants out of the list. */
    @Synchronized
    fun playlist(url: String, text: String) {
        val base = url.toHttpUrlOrNull() ?: return
        val master = variants[url] ?: url
        val item = items[master] ?: return
        val isProtected = try { refuseProtected(text); false } catch (e: TrawlError) { true }
        var height = 0
        var children = emptyList<String>()
        if (item.stream == "hls") {
            val lines = text.lines().map { it.trim() }
            val found = ArrayList<String>()
            lines.forEachIndexed { i, l ->
                if (l.startsWith("#EXT-X-STREAM-INF")) {
                    HEIGHT_HLS.find(l)?.let { height = maxOf(height, it.groupValues[1].toInt()) }
                    lines.drop(i + 1).firstOrNull { it.isNotEmpty() && !it.startsWith("#") }?.let(found::add)
                } else if (l.startsWith("#EXT-X-MEDIA:") || l.startsWith("#EXT-X-I-FRAME-STREAM-INF")) {
                    URI.find(l)?.let { found += it.groupValues[1] }
                }
            }
            children = found.mapNotNull { base.resolve(it)?.toString() }.filter { it != url }
        } else {
            HEIGHT_DASH.findAll(text).forEach { height = maxOf(height, it.groupValues[1].toIntOrNull() ?: 0) }
        }
        for (c in children) {
            variants[c] = master
            items.remove(c)?.let { seen -> if (seen.isProtected) items[master] = items.getValue(master).copy(isProtected = true) }
        }
        items[master] = items.getValue(master).let {
            it.copy(isProtected = it.isProtected || isProtected, quality = if (height > 0) "${height}p" else it.quality)
        }
    }

    /** The page asked for a licence key: what it plays is protected. */
    @Synchronized
    fun protect() {
        protectedPage = true
        items.replaceAll { _, v -> if (v.kind == "video" || v.kind == "music") v.copy(isProtected = true) else v }
    }

    @Synchronized
    fun sized(url: String, size: Long, mime: String?) {
        items[url]?.let { items[url] = it.copy(size = size, mime = mime ?: it.mime) }
    }

    @Synchronized
    fun get(id: String): Found? = items.values.firstOrNull { it.id == id }

    @Synchronized
    fun clear() {
        items.clear(); variants.clear(); removed.clear(); protectedPage = false
    }

    /** Everything worth showing. Streams and unknown sizes are never "too small". */
    @Synchronized
    fun list(minSize: Long = 0): List<Found> = items.values.filter { it.stream != null || it.size < 0 || it.kind == "subtitle" || it.size >= minSize }

    companion object {
        private const val MAX_ITEMS = 300
        private const val MAX_MESSAGE = 64 * 1024
        const val MAX_URL = 4096
        private const val MAX_TITLE = 200
        private val FILES = "zip rar 7z gz tgz xz bz2 iso apk xapk apks exe msi dmg deb pdf epub mobi doc docx xls xlsx ppt pptx torrent srt vtt ass".split(' ').toSet()
        private val AD = Regex("""doubleclick|googlesyndication|adservice|(^|[./_-])(ads?|advert\w*|preroll|midroll|vast|banner)([./_-]|$)""", RegexOption.IGNORE_CASE)
        private val HEIGHT_HLS = Regex("""RESOLUTION=\d+x(\d{2,5})""")
        private val HEIGHT_DASH = Regex("""\sheight="(\d{2,5})"""")
        private val URI = Regex("""URI="([^"]+)"""")
        private val YOUTUBE = listOf("youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com")

        /** YouTube is not supported: nothing from it is listed or downloaded. */
        fun unsupported(host: String) = Domains.within(host.lowercase(), YOUTUBE)
    }
}
