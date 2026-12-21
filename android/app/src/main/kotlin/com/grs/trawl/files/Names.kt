package com.grs.trawl.files

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.text.Normalizer
import java.util.Base64

/** A chosen name. [guessed] is true when neither the headers nor the link gave one (E-38). */
class Named(val value: String, val guessed: Boolean)

/** File names: reading them from headers and links, making them safe, and numbering duplicates (study 04 section 8). */
object Names {
    const val MAX_BYTES = 200
    private const val MAX_EXT_BYTES = 20
    private const val FALLBACK = "download"
    private val RESERVED = setOf("CON", "PRN", "AUX", "NUL") + (1..9).flatMap { listOf("COM$it", "LPT$it") }
    private val DYNAMIC = setOf("php", "asp", "aspx", "jsp", "cgi", "do", "action", "pl")
    private val BIDI = setOf(0x061C, 0x200E, 0x200F, 0xFEFF) + (0x202A..0x202E) + (0x2066..0x2069)

    /** Picks the name in this order: Content-Disposition, final link, first link, `download`. Adds an extension only when missing. */
    fun resolve(
        contentDisposition: String?, finalUrl: String?, url: String?, mime: String? = null, head: ByteArray? = null,
        keepEmoji: Boolean = true,
    ): Named {
        val raw = listOf(fromContentDisposition(contentDisposition), fromUrl(finalUrl), fromUrl(url)).firstOrNull { !it.isNullOrBlank() }
        val name = sanitise(raw ?: FALLBACK, keepEmoji)
        return Named(withExtension(name, mime, head, keepEmoji), raw == null)
    }

    /** `README` stays as it is unless the body or MIME type names a type. A web-page extension such as `.php` counts as none. */
    fun withExtension(name: String, mime: String?, head: ByteArray?, keepEmoji: Boolean = true): String {
        val ext = extension(name)
        if (ext.isNotEmpty() && ext !in DYNAMIC) return name
        val add = head?.let { Kinds.sniff(it) } ?: Kinds.extensionForMime(mime) ?: return name
        val base = if (ext.isEmpty()) name else name.dropLast(ext.length + 1)
        return sanitise("$base.$add", keepEmoji)
    }

    /** Lower case, no dot. Empty when the name has none: `README`, `.bashrc`, or a tail with spaces and symbols. */
    fun extension(name: String): String {
        val dot = name.lastIndexOf('.')
        val ext = if (dot > 0) name.substring(dot + 1) else ""
        return if (ext.length in 1..10 && ext.all { it.isLetterOrDigit() && it.code < 128 }) ext.lowercase() else ""
    }

    // ── Content-Disposition ──────────────────────────────────────────────

    fun fromContentDisposition(header: String?): String? {
        if (header.isNullOrBlank()) return null
        val params = LinkedHashMap<String, String>()
        parseParams(header).forEach { (k, v) -> params.putIfAbsent(k, v) }
        params["filename*"]?.let { extValue(it) }?.takeIf { it.isNotBlank() }?.let { return it }
        val plain = params["filename"] ?: return null
        val s = if ("=?" in plain) decodeWords(plain) else plain
        return (pctStrict(s) ?: fixMojibake(s)).takeIf { it.isNotBlank() }
    }

    // Lenient on purpose: servers send unquoted values with spaces, missing end quotes and stray backslashes.
    private fun parseParams(h: String): List<Pair<String, String>> {
        val out = ArrayList<Pair<String, String>>()
        var i = h.indexOf(';')
        if (i < 0) return out
        while (i < h.length) {
            while (i < h.length && (h[i] == ';' || h[i].isWhitespace())) i++
            val eq = h.indexOf('=', i)
            val semi = h.indexOf(';', i).let { if (it < 0) h.length else it }
            if (eq < 0) break
            if (semi < eq) { i = semi; continue }
            val name = h.substring(i, eq).trim().lowercase()
            i = eq + 1
            while (i < h.length && h[i] == ' ') i++
            val sb = StringBuilder()
            if (i < h.length && h[i] == '"') {
                i++
                while (i < h.length && h[i] != '"') {
                    if (h[i] == '\\' && i + 1 < h.length && (h[i + 1] == '"' || h[i + 1] == '\\')) i++
                    sb.append(h[i++])
                }
                i++
            } else {
                val end = h.indexOf(';', i).let { if (it < 0) h.length else it }
                sb.append(h, i, end)
                i = end
            }
            out += name to (if (h.getOrNull(i - 1) == '"') sb.toString() else sb.toString().trim())
        }
        return out
    }

    /** `UTF-8''%e2%82%ac%20rates.txt` (RFC 5987). Without the quotes the whole value is taken as UTF-8 percent text. */
    private fun extValue(v: String): String? {
        val parts = v.split('\'', limit = 3)
        val (cs, text) = if (parts.size == 3) parts[0] to parts[2] else "UTF-8" to v
        val charset = runCatching { Charset.forName(cs.trim().ifEmpty { "UTF-8" }) }.getOrDefault(Charsets.UTF_8)
        val bytes = pctBytes(text)
        return if (charset == Charsets.UTF_8) utf8OrNull(bytes) ?: String(bytes, Charsets.ISO_8859_1) else String(bytes, charset)
    }

    /** RFC 2047: `=?UTF-8?B?...?=` and `=?ISO-8859-1?Q?...?=`. Words separated by blanks join up. */
    private fun decodeWords(s: String): String {
        val joined = s.replace(Regex("""\?=\s+=\?"""), "?==?")
        return Regex("""=\?([^?\s]+)\?([bBqQ])\?([^?]*)\?=""").replace(joined) { m ->
            val charset = runCatching { Charset.forName(m.groupValues[1].substringBefore('*')) }.getOrDefault(Charsets.UTF_8)
            val bytes = runCatching {
                if (m.groupValues[2].lowercase() == "b") Base64.getMimeDecoder().decode(m.groupValues[3])
                else pctBytes(m.groupValues[3].replace('_', ' ').replace('=', '%'))
            }.getOrNull()
            bytes?.let { String(it, charset) } ?: m.value
        }
    }

    /** UTF-8 read as Latin-1 (`Ã©`) is what a client that guessed wrong leaves behind; undo it when the bytes are valid UTF-8. */
    private fun fixMojibake(s: String): String {
        if (s.any { it.code > 0xFF } || s.none { it.code >= 0x80 }) return s
        return utf8OrNull(s.toByteArray(Charsets.ISO_8859_1)) ?: s
    }

    // ── Links ────────────────────────────────────────────────────────────

    /** The last path part, decoded once. Query and fragment are ignored. Null when the link ends in `/`. */
    fun fromUrl(url: String?): String? {
        if (url.isNullOrBlank()) return null
        val p = url.substringBefore('#').substringBefore('?')
        val path = if ("://" in p) p.substringAfter("://").substringAfter('/', "") else p
        return percentDecode(path.substringAfterLast('/')).takeIf { it.isNotBlank() }
    }

    private val PCT = Regex("%[0-9a-fA-F]{2}")

    /** Decodes `%XX` as UTF-8, or as Latin-1 when the bytes are not valid UTF-8. */
    fun percentDecode(s: String): String {
        if (!PCT.containsMatchIn(s)) return s
        val b = pctBytes(s)
        return utf8OrNull(b) ?: String(b, Charsets.ISO_8859_1)
    }

    private fun pctStrict(s: String): String? = if (PCT.containsMatchIn(s)) utf8OrNull(pctBytes(s)) else null

    private fun pctBytes(s: String): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        var i = 0
        while (i < s.length) {
            val hex = if (s[i] == '%' && i + 3 <= s.length) s.substring(i + 1, i + 3).takeIf { h -> h.all { it.digitToIntOrNull(16) != null } }?.toInt(16) else null
            if (hex != null) { out.write(hex); i += 3 }
            else { val cp = s.codePointAt(i); out.write(String(Character.toChars(cp)).toByteArray()); i += Character.charCount(cp) }
        }
        return out.toByteArray()
    }

    private fun utf8OrNull(b: ByteArray): String? = try {
        Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(b)).toString()
    } catch (e: CharacterCodingException) { null }

    // ── Making a name safe ───────────────────────────────────────────────

    /** Always returns a non-empty name of at most [MAX_BYTES] bytes of UTF-8 that is safe on FAT, exFAT and ext4. */
    fun sanitise(raw: String, keepEmoji: Boolean = true): String {
        val sb = StringBuilder()
        val s = Normalizer.normalize(raw, Normalizer.Form.NFC)
        var i = 0
        while (i < s.length) {
            val cp = s.codePointAt(i)
            i += Character.charCount(cp)
            if (cp in BIDI) continue
            val bad = when (Character.getType(cp).toByte()) {
                Character.CONTROL, Character.LINE_SEPARATOR, Character.PARAGRAPH_SEPARATOR, Character.SURROGATE,
                Character.UNASSIGNED, Character.PRIVATE_USE -> true
                else -> false
            }
            sb.appendCodePoint(
                if (bad || (cp < 128 && cp.toChar() in "/\\:*?\"<>|") || (!keepEmoji && isEmoji(cp))) '_'.code else cp,
            )
        }
        var name = sb.toString().trim(' ', '.').ifEmpty { FALLBACK }
        if (name.substringBefore('.').trimEnd().uppercase() in RESERVED) name = "_$name"
        return Normalizer.normalize(cap(name), Normalizer.Form.NFC)
    }

    private fun isEmoji(cp: Int) = cp >= 0x10000 || cp in 0x2190..0x2BFF || cp in 0xFE00..0xFE0F || cp == 0x200D ||
        cp in setOf(0xA9, 0xAE, 0x203C, 0x2049, 0x2122, 0x2139, 0x3030, 0x303D, 0x3297, 0x3299)

    private fun bytes(s: String) = s.toByteArray().size

    /** Cuts the base so the whole name fits, keeps a short extension, never splits a code point. */
    private fun cap(name: String): String {
        if (bytes(name) <= MAX_BYTES) return name
        val dot = name.lastIndexOf('.')
        val ext = if (dot > 0 && bytes(name.substring(dot)) <= MAX_EXT_BYTES) name.substring(dot) else ""
        val sb = StringBuilder()
        var used = bytes(ext)
        var i = 0
        val base = name.dropLast(ext.length)
        while (i < base.length) {
            val cp = base.codePointAt(i)
            val n = String(Character.toChars(cp)).toByteArray().size
            if (used + n > MAX_BYTES) break
            sb.appendCodePoint(cp)
            used += n
            i += Character.charCount(cp)
        }
        return sb.toString().trimEnd(' ', '.').ifEmpty { FALLBACK } + ext
    }

    // ── Duplicates ───────────────────────────────────────────────────────

    /** `name (1).ext`. A `.tar.gz` ending counts as one extension. */
    fun numbered(name: String, n: Int): String {
        if (n <= 0) return name
        val dot = name.lastIndexOf('.')
        var cut = if (dot > 0 && bytes(name.substring(dot)) <= MAX_EXT_BYTES) dot else name.length
        if (name.substring(0, cut).lowercase().endsWith(".tar")) cut -= 4
        return cap(name.substring(0, cut) + " ($n)" + name.substring(cut))
    }

    /** The first of `name`, `name (1)`, `name (2)`, ... that [taken] does not know. */
    fun freeName(name: String, taken: (String) -> Boolean): String {
        var n = 0
        while (taken(numbered(name, n))) n++
        return numbered(name, n)
    }
}
