package com.grs.trawl.streams

import com.grs.trawl.files.Names
import okhttp3.HttpUrl

/** R-STR-10: a stream is named after what the person or the page called it, never after a piece. */
object StreamNames {
    private val KNOWN = setOf("mp4", "m4a", "aac", "ts", "mkv", "webm", "m3u8", "m3u", "mpd", "vtt", "srt")
    private val GENERIC = Regex(
        "(index|master|playlist|manifest|prog_index|chunklist|media|main|video|audio|stream|hls|dash|seg|segment|init|download)([-_ .]?\\d+)*",
        RegexOption.IGNORE_CASE,
    )

    /** `name.ext` without the extension, but only when it is one a stream or a link would carry. */
    fun base(name: String): String {
        val ext = Names.extension(name).lowercase()
        return if (ext in KNOWN) name.dropLast(ext.length + 1) else name
    }

    /** True when the name the row was added under says nothing: it came from the link. */
    fun generic(name: String): Boolean =
        Names.extension(name).lowercase() in setOf("m3u8", "m3u", "mpd") || base(name).let { it.isBlank() || GENERIC.matches(it) }

    /** The last path part of the link that says something, else the site, else `stream`. */
    fun fromUrl(url: HttpUrl, title: String? = null): String {
        title?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
        return url.pathSegments.asReversed().asSequence().map { base(it) }
            .firstOrNull { it.isNotBlank() && !GENERIC.matches(it) }
            ?: url.host.takeIf { it.any(Char::isLetter) } ?: "stream"
    }

    /**
     * The file name. [given] is what the row has; [chosen] is true when the person picked it, so it is kept.
     * A name made from the link gets the height, `Title 720p`.
     */
    fun file(given: String, chosen: Boolean, url: HttpUrl, title: String?, height: Int?, ext: String, keepEmoji: Boolean = true): String {
        val named = chosen && !generic(given)
        val base = if (named) base(given) else fromUrl(url, title) + (height?.let { " ${it}p" } ?: "")
        return Names.sanitise("$base.$ext", keepEmoji)
    }
}
