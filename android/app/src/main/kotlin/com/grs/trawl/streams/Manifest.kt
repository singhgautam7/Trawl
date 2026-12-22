package com.grs.trawl.streams

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.exoplayer.dash.manifest.DashManifest
import androidx.media3.exoplayer.dash.manifest.DashManifestParser
import androidx.media3.exoplayer.dash.manifest.Period
import androidx.media3.exoplayer.dash.manifest.Representation
import androidx.media3.exoplayer.hls.playlist.HlsMediaPlaylist
import androidx.media3.exoplayer.hls.playlist.HlsMultivariantPlaylist
import androidx.media3.exoplayer.hls.playlist.HlsPlaylistParser
import com.grs.trawl.data.DownloadType
import com.grs.trawl.engine.TrawlError
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** A fetched text and the address it really came from (after redirects). */
class Text(val url: HttpUrl, val bytes: ByteArray)

/** Fetches a playlist with the download's own headers. Throws [TrawlError]. */
typealias Fetch = suspend (HttpUrl) -> Text

/** A byte range of a file, the init section of a track or a piece of it. [length] -1 means to the end. */
data class Chunk(val url: String, val offset: Long? = null, val length: Long? = null, val keyUri: String? = null, val iv: ByteArray? = null)

/** One media piece. [group] counts discontinuities, init changes and periods: a group is one continuous timeline. */
data class Piece(val chunk: Chunk, val durationMs: Long, val group: Int, val init: Chunk? = null)

class Option(
    val id: String,
    val label: String,
    val height: Int? = null,
    val bandwidth: Int? = null,
    val language: String? = null,
    val codecs: String? = null,
    val isDefault: Boolean = false,
    /** Loads this track's pieces. Refuses protected and live media. */
    val pieces: suspend () -> List<Piece>,
)

class Manifest(
    val type: DownloadType,
    val videos: List<Option>,
    /** The sound tracks that go with [video]. Empty when the sound is inside the picture track. */
    val audiosFor: (Option) -> List<Option>,
    val subtitlesFor: (Option) -> List<Option>,
    /** 0 until known (HLS master playlists say nothing). */
    val durationMs: Long,
    val title: String?,
)

/** A playlist that would make this many pieces is broken or hostile. */
private const val MAX_PIECES = 100_000

private val DASH_PROTECTION = Regex("<([A-Za-z0-9_]+:)?ContentProtection[\\s/>]")
private val HLS_ATTR = Regex("""([A-Z0-9-]+)=("[^"]*"|[^,]*)""")

/**
 * E-11: read from the raw text, before any parsing and before any piece is asked for, so nothing the parser
 * doesn't understand can slip through. Only a plain AES-128 key is allowed.
 */
fun refuseProtected(text: String) {
    if (text.trimStart().startsWith("#EXTM3U")) {
        for (line in text.lineSequence()) {
            val l = line.trim()
            if (!l.startsWith("#EXT-X-KEY:") && !l.startsWith("#EXT-X-SESSION-KEY:")) continue
            val a = HLS_ATTR.findAll(l.substringAfter(':')).associate { it.groupValues[1] to it.groupValues[2].trim('"') }
            val method = a["METHOD"]
            val format = a["KEYFORMAT"]
            if (method != "NONE" && (method != "AES-128" || (format != null && format != "identity"))) throw TrawlError("E-11")
        }
    } else if (DASH_PROTECTION.containsMatchIn(text)) throw TrawlError("E-11")
}

/** Reads the playlist or manifest at [url]. */
suspend fun readManifest(url: HttpUrl, fetch: Fetch): Manifest {
    val text = fetch(url)
    val s = String(text.bytes, Charsets.UTF_8).removePrefix("\uFEFF")
    refuseProtected(s)
    return when {
        s.trimStart().startsWith("#EXTM3U") -> hls(text, fetch)
        "<MPD" in s.take(4096) || ":MPD" in s.take(4096) -> dash(text)
        else -> throw TrawlError("E-53")
    }
}

private fun parseHls(text: Text, master: HlsMultivariantPlaylist? = null) = try {
    val parser = if (master == null) HlsPlaylistParser() else HlsPlaylistParser(master, null)
    parser.parse(Uri.parse(text.url.toString()), text.bytes.inputStream())
} catch (e: Exception) {
    throw TrawlError("E-53", cause = e)
}

private fun resolve(base: HttpUrl, ref: String): String = base.resolve(ref)?.toString() ?: throw TrawlError("E-53")

private fun ivBytes(hex: String?): ByteArray? {
    if (hex == null) return null
    val h = hex.removePrefix("0x").removePrefix("0X")
    if (h.isEmpty() || h.length > 32) throw TrawlError("E-53")
    val full = h.padStart(32, '0')
    return ByteArray(16) { full.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
}

private fun hlsPieces(p: HlsMediaPlaylist, base: HttpUrl): List<Piece> {
    if (!p.hasEndTag && p.playlistType != HlsMediaPlaylist.PLAYLIST_TYPE_VOD) throw TrawlError("E-52")
    if (p.segments.isEmpty() || p.segments.size > MAX_PIECES) throw TrawlError("E-53")
    fun chunk(s: HlsMediaPlaylist.SegmentBase) = Chunk(
        resolve(base, s.url),
        s.byteRangeOffset.takeIf { s.byteRangeLength != C.LENGTH_UNSET.toLong() },
        s.byteRangeLength.takeIf { it != C.LENGTH_UNSET.toLong() },
        s.fullSegmentEncryptionKeyUri?.let { resolve(base, it) },
        ivBytes(s.encryptionIV),
    )
    var group = -1
    var last: Pair<Int, Chunk?>? = null
    return p.segments.map { s ->
        val init = s.initializationSegment?.let(::chunk)
        // The IV of an init section belongs to it alone; two tags naming the same bytes are the same init.
        val mark = s.relativeDiscontinuitySequence to init?.copy(iv = null)
        if (mark != last) { group++; last = mark }
        Piece(chunk(s), s.durationUs / 1000, group, init)
    }
}

private fun languageName(tag: String?) = tag?.let { java.util.Locale.forLanguageTag(it).getDisplayLanguage(java.util.Locale.getDefault()) }?.takeIf { it.isNotBlank() }

/** Option ids travel in a comma separated column. */
private fun id(vararg parts: Any?) = parts.joinToString("|") { it?.toString().orEmpty().replace(',', ' ').replace('|', ' ') }

private fun videoLabel(height: Int?, bandwidth: Int?) = when {
    height != null -> "${height}p"
    bandwidth != null -> "${bandwidth / 1000} kbps"
    else -> "Video"
}

private suspend fun hls(text: Text, fetch: Fetch): Manifest {
    val parsed = parseHls(text)
    /** A media playlist of the master (or the link itself), read once. */
    fun loader(url: HttpUrl, master: HlsMultivariantPlaylist): suspend () -> List<Piece> = {
        val t = fetch(url)
        refuseProtected(String(t.bytes, Charsets.UTF_8))
        val media = parseHls(t, master) as? HlsMediaPlaylist ?: throw TrawlError("E-53")
        hlsPieces(media, t.url)
    }
    if (parsed is HlsMediaPlaylist) {
        val pieces = hlsPieces(parsed, text.url)
        val only = Option("v||", "Video") { pieces }
        return Manifest(DownloadType.HLS, listOf(only), { emptyList() }, { emptyList() }, pieces.sumOf { it.durationMs }, null)
    }
    val master = parsed as HlsMultivariantPlaylist
    fun url(u: Uri) = u.toString().toHttpUrlOrNull() ?: throw TrawlError("E-53")
    val videos = master.variants.distinctBy { it.url }.map { v ->
        val h = v.format.height.takeIf { it > 0 }
        val bw = v.format.bitrate.takeIf { it > 0 }
        Option(id("v", h, bw), videoLabel(h, bw), h, bw, codecs = v.format.codecs, pieces = loader(url(v.url), master))
    }
    if (videos.isEmpty()) throw TrawlError("E-53")
    fun variantOf(video: Option) = master.variants.first { id("v", it.format.height.takeIf { h -> h > 0 }, it.format.bitrate.takeIf { b -> b > 0 }) == video.id }
    fun renditions(list: List<HlsMultivariantPlaylist.Rendition>, group: String?, role: String) =
        list.filter { it.url != null && it.groupId == group }.map { r ->
            Option(
                id(role, r.format.language, r.name), r.name.ifBlank { languageName(r.format.language) ?: r.format.language ?: "Track" },
                language = r.format.language, codecs = r.format.codecs,
                isDefault = r.format.selectionFlags and C.SELECTION_FLAG_DEFAULT != 0,
                pieces = loader(url(r.url!!), master),
            )
        }.distinctBy { it.id }
    return Manifest(
        DownloadType.HLS, videos,
        { renditions(master.audios, variantOf(it).audioGroupId, "a") },
        { renditions(master.subtitles, variantOf(it).subtitleGroupId, "s") },
        0, null,
    )
}

private fun dash(text: Text): Manifest {
    val m: DashManifest = try {
        DashManifestParser().parse(Uri.parse(text.url.toString()), text.bytes.inputStream())
    } catch (e: Exception) {
        throw TrawlError("E-53", cause = e)
    }
    if (m.dynamic) throw TrawlError("E-52")
    if (m.periodCount == 0) throw TrawlError("E-53")

    class Track(val period: Int, val format: Format, val rep: Representation)
    fun tracks(period: Int, type: Int): List<List<Track>> =
        m.getPeriod(period).adaptationSets.filter { it.type == type }.map { set -> set.representations.map { Track(period, it.format, it) } }

    /** The pieces of one track across every period; [pick] chooses its representation in each. */
    fun loader(type: Int, pick: (List<List<Track>>) -> Track?): suspend () -> List<Piece> = {
        val out = ArrayList<Piece>()
        var group = 0
        for (p in 0 until m.periodCount) {
            val t = pick(tracks(p, type)) ?: continue
            dashPieces(t.rep, m.getPeriodDurationUs(p), m.getPeriod(p), group, out)
            group++
        }
        if (out.isEmpty()) throw TrawlError("E-53")
        out
    }

    val videos = tracks(0, C.TRACK_TYPE_VIDEO).flatten().map { t ->
        val h = t.format.height.takeIf { it > 0 }
        val bw = t.format.bitrate.takeIf { it > 0 }
        Option(id("v", h, bw), videoLabel(h, bw), h, bw, codecs = t.format.codecs, pieces = loader(C.TRACK_TYPE_VIDEO) { sets ->
            sets.flatten().minByOrNull { kotlin.math.abs(it.format.height - t.format.height) * 1_000_000L + kotlin.math.abs(it.format.bitrate - t.format.bitrate) }
        })
    }
    val audios = tracks(0, C.TRACK_TYPE_AUDIO).map { set ->
        val t = set.maxBy { it.format.bitrate }
        val lang = t.format.language
        Option(
            id("a", lang, t.format.label ?: t.format.codecs), t.format.label ?: languageName(lang) ?: "Audio",
            bandwidth = t.format.bitrate.takeIf { it > 0 }, language = lang, codecs = t.format.codecs,
            pieces = loader(C.TRACK_TYPE_AUDIO) { sets ->
                val same = sets.filter { it.first().format.language == lang && it.first().format.codecs == t.format.codecs }
                (same.ifEmpty { sets.filter { it.first().format.language == lang } }.ifEmpty { sets }).firstOrNull()?.maxByOrNull { it.format.bitrate }
            },
        )
    }.distinctBy { it.id }
    // Only whole subtitle files: text in MP4 fragments would need converting.
    // ponytail: wvtt and stpp are not offered; convert them when a real manifest needs it.
    val subtitles = tracks(0, C.TRACK_TYPE_TEXT).map { it.first() }
        .filter { it.format.containerMimeType == MimeTypes.TEXT_VTT || it.format.containerMimeType == MimeTypes.APPLICATION_TTML }
        .map { t ->
            val lang = t.format.language
            Option(id("s", lang, t.format.label), t.format.label ?: languageName(lang) ?: "Subtitles", language = lang,
                codecs = t.format.containerMimeType, pieces = loader(C.TRACK_TYPE_TEXT) { sets -> sets.flatten().firstOrNull { it.format.language == lang } })
        }.distinctBy { it.id }
    val all = videos.ifEmpty { audios }
    if (all.isEmpty()) throw TrawlError("E-53")
    return Manifest(
        DownloadType.DASH, all, { if (videos.isEmpty()) emptyList() else audios }, { subtitles },
        if (m.durationMs == C.TIME_UNSET) 0 else m.durationMs, m.programInformation?.title,
    )
}

private fun dashPieces(rep: Representation, periodUs: Long, period: Period, group: Int, out: MutableList<Piece>) {
    val base = rep.baseUrls.first().url
    val index = rep.index
    if (index == null) {
        // One file for the whole representation: it holds its own init section.
        val total = if (periodUs == C.TIME_UNSET) 0 else periodUs / 1000
        out += Piece(Chunk(base), total, group)
        return
    }
    fun chunk(u: androidx.media3.exoplayer.dash.manifest.RangedUri): Chunk {
        val url = u.resolveUriString(base)
        val whole = u.start == 0L && u.length == C.LENGTH_UNSET.toLong()
        return Chunk(url, u.start.takeIf { !whole }, u.length.takeIf { it != C.LENGTH_UNSET.toLong() })
    }
    val init = rep.initializationUri?.let(::chunk)
    val count = index.getSegmentCount(periodUs)
    if (count <= 0 || count + out.size > MAX_PIECES) throw TrawlError("E-53")
    val first = index.firstSegmentNum
    for (n in first until first + count) {
        out += Piece(chunk(index.getSegmentUrl(n)), index.getDurationUs(n, periodUs) / 1000, group, init)
    }
}
