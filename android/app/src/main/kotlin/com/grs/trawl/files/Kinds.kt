package com.grs.trawl.files

/** File types: which folder a file goes to and which tab it shows under. */
object Kinds {
    val ALL = listOf("video", "music", "photo", "document", "compressed", "program", "subtitle", "torrent", "stream", "other")

    /** The nine `fs.typeFolder.<key>` settings. Streams share the video folder. */
    val TYPE_KEYS = listOf("videos", "music", "photos", "documents", "compressed", "programs", "torrents", "subtitles", "others")

    fun typeKey(kind: String) = when (kind) {
        "video", "stream" -> "videos"
        "music" -> "music"
        "photo" -> "photos"
        "document" -> "documents"
        "compressed" -> "compressed"
        "program" -> "programs"
        "subtitle" -> "subtitles"
        "torrent" -> "torrents"
        else -> "others"
    }

    /** The folder name under `Download/Trawl`: Videos, Music and so on. */
    fun folderName(kind: String) = typeKey(kind).replaceFirstChar { it.uppercase() }

    /** The built-in map. `fs.typeMap` in assets/settings.json holds the same, for the editor; a test compares them. */
    val BUILT_IN: Map<String, String> = mapOf(
        "video" to "mp4 mkv webm avi mov wmv flv m4v 3gp mpg mpeg ts m2ts ogv",
        "music" to "mp3 m4a aac flac wav ogg oga opus wma mid midi amr",
        "photo" to "jpg jpeg png gif webp bmp heic heif avif svg tif tiff ico",
        "document" to "pdf doc docx xls xlsx ppt pptx txt rtf odt ods odp csv epub mobi md html htm xml json",
        "compressed" to "zip rar 7z tar gz tgz bz2 xz zst lz iso cab",
        "program" to "apk xapk apks aab exe msi dmg deb rpm bat sh jar appimage",
        "subtitle" to "srt vtt ass ssa sub",
        "torrent" to "torrent",
        "stream" to "m3u8 mpd",
    )

    private val byExt: Map<String, String> = buildMap { BUILT_IN.forEach { (kind, exts) -> exts.split(' ').forEach { put(it, kind) } } }

    /** The person's own changes, extension to kind. The settings store keeps it current. */
    @Volatile var changes: Map<String, String> = emptyMap()

    private val CHANGE = Regex("[a-z0-9_+-]{1,16}:(${ALL.joinToString("|")})")

    /** `ext:kind,ext:kind` as `fs.typeMap` is saved; null when [text] is not that. */
    fun parseChanges(text: String): Map<String, String>? {
        val entries = text.split(',').filter { it.isNotEmpty() }
        return if (entries.all(CHANGE::matches)) entries.associate { it.substringBefore(':') to it.substringAfter(':') } else null
    }

    // The first extension listed for a type is the one a type gets when the name has none.
    private val mimes = listOf(
        "video/mp4" to "mp4", "video/x-matroska" to "mkv", "video/webm" to "webm", "video/quicktime" to "mov",
        "video/x-msvideo" to "avi", "video/3gpp" to "3gp", "video/mp2t" to "ts",
        "audio/mpeg" to "mp3", "audio/mp4" to "m4a", "audio/aac" to "aac", "audio/ogg" to "ogg", "audio/opus" to "opus",
        "audio/flac" to "flac", "audio/wav" to "wav", "audio/x-wav" to "wav",
        "image/jpeg" to "jpg", "image/png" to "png", "image/gif" to "gif", "image/webp" to "webp", "image/heic" to "heic",
        "image/svg+xml" to "svg", "image/avif" to "avif",
        "application/pdf" to "pdf", "application/zip" to "zip", "application/gzip" to "gz", "application/x-gzip" to "gz",
        "application/x-7z-compressed" to "7z", "application/vnd.rar" to "rar", "application/x-rar-compressed" to "rar",
        "application/x-tar" to "tar", "application/vnd.android.package-archive" to "apk",
        "application/x-bittorrent" to "torrent", "application/vnd.apple.mpegurl" to "m3u8", "application/x-mpegurl" to "m3u8",
        "application/dash+xml" to "mpd", "application/json" to "json", "text/plain" to "txt", "text/html" to "html",
        "text/csv" to "csv", "text/vtt" to "vtt", "application/x-subrip" to "srt",
    )

    private fun cleanMime(mime: String?) = mime?.substringBefore(';')?.trim()?.lowercase().orEmpty()

    /** Null for `application/octet-stream` and anything unknown. */
    fun extensionForMime(mime: String?) = cleanMime(mime).let { m -> mimes.firstOrNull { it.first == m }?.second }

    fun mimeForExtension(ext: String) = mimes.firstOrNull { it.second == ext.lowercase() }?.first ?: "application/octet-stream"

    /**
     * The kind for a file. Order: the person's own extension map ([own], extension to kind), the built-in map,
     * then the MIME type. The MIME type never beats an extension the name already has.
     */
    fun of(name: String, mime: String? = null, own: Map<String, String> = changes): String {
        val ext = Names.extension(name)
        own[ext]?.takeIf { it in ALL }?.let { return it }
        byExt[ext]?.let { return it }
        extensionForMime(mime)?.let { own[it] ?: byExt[it] }?.let { return it }
        return when (cleanMime(mime).substringBefore('/')) {
            "video" -> "video"
            "audio" -> "music"
            "image" -> "photo"
            else -> "other"
        }
    }

    /** An extension from the first bytes of a body, or null when they say nothing. */
    fun sniff(head: ByteArray): String? {
        fun at(i: Int, s: String) = head.size >= i + s.length && s.indices.all { head[i + it].toInt() and 0xFF == s[it].code }
        fun b(i: Int) = if (head.size > i) head[i].toInt() and 0xFF else -1
        return when {
            at(0, "PK\u0003\u0004") -> "zip"
            b(0) == 0x1F && b(1) == 0x8B -> "gz"
            at(0, "%PDF") -> "pdf"
            at(0, "\u0089PNG") -> "png"
            b(0) == 0xFF && b(1) == 0xD8 && b(2) == 0xFF -> "jpg"
            at(0, "GIF8") -> "gif"
            at(0, "RIFF") && at(8, "WEBP") -> "webp"
            at(0, "RIFF") && at(8, "WAVE") -> "wav"
            at(4, "ftyp") -> when {
                at(8, "heic") || at(8, "heix") || at(8, "mif1") -> "heic"
                at(8, "M4A ") -> "m4a"
                else -> "mp4"
            }
            b(0) == 0x1A && b(1) == 0x45 && b(2) == 0xDF && b(3) == 0xA3 -> "mkv"
            at(0, "7z\u00BC\u00AF\u0027\u001C") -> "7z"
            at(0, "Rar!") -> "rar"
            at(0, "MZ") -> "exe"
            at(0, "ID3") || (b(0) == 0xFF && (b(1) and 0xE0) == 0xE0) -> "mp3"
            at(0, "OggS") -> "ogg"
            at(0, "fLaC") -> "flac"
            else -> null
        }
    }
}
