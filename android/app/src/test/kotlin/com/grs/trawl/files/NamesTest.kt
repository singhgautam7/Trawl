package com.grs.trawl.files

import java.text.Normalizer
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NamesTest {
    private fun cd(h: String?) = Names.fromContentDisposition(h)
    private fun resolve(cd: String? = null, url: String? = null, mime: String? = null, head: ByteArray? = null, emoji: Boolean = true) =
        Names.resolve(cd, url, url, mime, head, emoji)

    // ── Content-Disposition ──────────────────────────────────────────────

    @Test fun plainAndQuoted() {
        assertEquals("a b.txt", cd("attachment; filename=\"a b.txt\""))
        assertEquals("a.txt", cd("attachment; filename=a.txt"))
        assertEquals("my report.pdf", cd("attachment; filename=my report.pdf; size=3"))
        assertEquals("a;b.txt", cd("attachment; filename=\"a;b.txt\"; x=1")) // NM-17
        assertEquals("a\"b.txt", cd("attachment; filename=\"a\\\"b.txt\""))
        assertEquals("open.txt", cd("attachment; filename=\"open.txt"))
        assertEquals("a.txt", cd("ATTACHMENT; FileName=\"a.txt\""))
        assertNull(cd("attachment"))
        assertNull(cd("attachment; filename=\"\""))
        assertNull(cd(null))
    }

    @Test fun extendedNameBeatsPlainOne() { // NM-05
        assertEquals("\u20AC rates.txt", cd("attachment; filename=\"plain.txt\"; filename*=UTF-8''%E2%82%AC%20rates.txt"))
        assertEquals("\u20AC rates.txt", cd("attachment; filename*=UTF-8''%E2%82%AC%20rates.txt; filename=\"plain.txt\""))
        assertEquals("caf\u00E9.txt", cd("attachment; filename*=ISO-8859-1'en'caf%E9.txt"))
        assertEquals("caf\u00E9.txt", cd("attachment; filename*=utf-8''caf%c3%a9.txt"))
        assertEquals("a b.txt", cd("attachment; filename*=a%20b.txt")) // no charset part
    }

    @Test fun invalidUtf8InExtendedValueFallsBackToLatin1() {
        assertEquals("caf\u00E9.txt", cd("attachment; filename*=UTF-8''caf%E9.txt"))
    }

    @Test fun mimeEncodedWords() {
        assertEquals("\u20AC.txt", cd("attachment; filename=\"=?UTF-8?B?4oKsLnR4dA==?=\""))
        assertEquals("caf\u00E9.txt", cd("attachment; filename=\"=?ISO-8859-1?Q?caf=E9.txt?=\""))
        assertEquals("a b.txt", cd("attachment; filename=\"=?UTF-8?Q?a_b.txt?=\""))
        assertEquals("\u20AC\u20AC.txt", cd("attachment; filename=\"=?UTF-8?B?4oKs?= =?UTF-8?B?4oKsLnR4dA==?=\""))
    }

    @Test fun percentOnlyWhenItDecodesToValidUtf8() {
        assertEquals("a b.txt", cd("attachment; filename=\"a%20b.txt\""))
        assertEquals("100%.txt", cd("attachment; filename=\"100%.txt\""))
        assertEquals("%E9.txt", cd("attachment; filename=\"%E9.txt\""))
    }

    @Test fun utf8ReadAsLatin1IsRepaired() {
        assertEquals("caf\u00E9.txt", cd("attachment; filename=\"caf\u00C3\u00A9.txt\""))
        assertEquals("caf\u00E9.txt", cd("attachment; filename=\"caf\u00E9.txt\"")) // already right
    }

    // ── Links ────────────────────────────────────────────────────────────

    @Test fun nameFromLink() {
        assertEquals("a.zip", Names.fromUrl("https://h/p/a.zip?x=1#f"))
        assertEquals("my file (1).bin", Names.fromUrl("https://h/my%20file%20(1).bin")) // NM-16
        assertEquals("\u00E9.txt", Names.fromUrl("https://h/%C3%A9.txt"))
        assertEquals("\u00E9.txt", Names.fromUrl("https://h/%E9.txt"))
        assertEquals("100%.bin", Names.fromUrl("https://h/100%.bin"))
        assertEquals("f;v=1.zip", Names.fromUrl("https://h/f;v=1.zip"))
        assertNull(Names.fromUrl("https://h/dir/"))
        assertNull(Names.fromUrl("https://h"))
        assertNull(Names.fromUrl(null))
    }

    @Test fun orderOfSources() {
        assertEquals("h.bin", Names.resolve("attachment; filename=h.bin", "https://h/u.bin", "https://h/o.bin").value)
        assertEquals("u.bin", Names.resolve(null, "https://h/u.bin", "https://h/o.bin").value)
        assertEquals("o.bin", Names.resolve(null, "https://h/dir/", "https://h/o.bin").value)
        assertEquals("u.bin", Names.resolve("attachment", "https://h/u.bin", null).value)
    }

    @Test fun noNameAtAll() { // NM-01, NM-02
        assertEquals("download.php", resolve(url = "https://h/download.php?id=7").value)
        val none = resolve(url = "https://h/dir/")
        assertEquals("download", none.value)
        assertTrue(none.guessed)
        assertFalse(resolve(url = "https://h/a.bin").guessed)
    }

    // ── Sanitising ───────────────────────────────────────────────────────

    @Test fun unsafeNames() {
        assertEquals("_.._etc_passwd", Names.sanitise("../../etc/passwd")) // NM-06
        assertEquals("_windows_win.ini", Names.sanitise("..\\windows\\win.ini")) // NM-07
        assertEquals("a_b_c_.txt", Names.sanitise("a:b*c?.txt")) // NM-08
        assertEquals("_CON.txt", Names.sanitise("CON.txt")) // NM-09
        assertEquals("_nul", Names.sanitise("nul"))
        assertEquals("_com1.tar.gz", Names.sanitise("com1.tar.gz"))
        assertEquals("CONSOLE.txt", Names.sanitise("CONSOLE.txt"))
        assertEquals("hidden", Names.sanitise(".hidden")) // NM-10
        assertEquals("trailing", Names.sanitise("trailing. . ")) // NM-11
        assertEquals("bad_name.txt", Names.sanitise("bad\u0001name.txt")) // NM-12
        assertEquals("a_b.txt", Names.sanitise("a\u007Fb.txt"))
        assertEquals("download", Names.sanitise(""))
        assertEquals("download", Names.sanitise("..."))
        assertEquals("a_b", Names.sanitise("a\"b"))
        assertEquals("video.mp4.exe", Names.sanitise("video.mp4.exe")) // NM-15
        assertEquals("a;b.txt", Names.sanitise("a;b.txt"))
    }

    @Test fun bidiControlsCannotDisguiseTheExtension() {
        val n = Names.sanitise("evil\u202Egpj.exe\u200F")
        assertEquals("evilgpj.exe", n)
    }

    @Test fun unicodeIsComposed() {
        assertEquals("caf\u00E9.txt", Names.sanitise("cafe\u0301.txt"))
    }

    @Test fun emojiSetting() { // NM-04
        assertEquals("a\uD83D\uDE00b.txt", Names.sanitise("a\uD83D\uDE00b.txt", keepEmoji = true))
        assertEquals("a_b.txt", Names.sanitise("a\uD83D\uDE00b.txt", keepEmoji = false))
        assertEquals("\u65E5\u672C.txt", Names.sanitise("\u65E5\u672C.txt", keepEmoji = false))
        assertEquals("a_b", Names.sanitise("a\u2764b", keepEmoji = false))
    }

    @Test fun longNamesKeepTheirExtension() { // NM-03
        val n = Names.sanitise("a".repeat(300) + ".bin")
        assertEquals(200, n.toByteArray().size)
        assertTrue(n.endsWith(".bin"))
        val m = Names.sanitise("\u00E9".repeat(150) + ".mkv")
        assertTrue(m.toByteArray().size <= 200)
        assertTrue(m.endsWith(".mkv"))
        assertEquals(m, String(m.toByteArray()))
        val cjk = Names.sanitise("\u65E5".repeat(100) + ".txt") // three bytes each: 65 characters fit with the extension
        assertEquals(65, cjk.removeSuffix(".txt").length)
        val noExt = Names.sanitise("b".repeat(250) + "." + "x".repeat(30))
        assertTrue(noExt.toByteArray().size <= 200)
        assertEquals(200, Names.sanitise("x".repeat(250)).toByteArray().size)
    }

    @Test fun cuttingNeverLeavesATrailingDotOrSpace() {
        val n = Names.sanitise("a".repeat(195) + ". . . . .txt")
        assertFalse(n.removeSuffix(".txt").endsWith(" ") || n.removeSuffix(".txt").endsWith("."))
        assertTrue(n.toByteArray().size <= 200)
    }

    // ── Extensions ───────────────────────────────────────────────────────

    @Test fun extensionOnlyWhenMissing() { // NM-14
        assertEquals("README", resolve(url = "https://h/README").value)
        assertEquals("README", resolve(url = "https://h/README", mime = "application/octet-stream", head = byteArrayOf(1, 2)).value)
        assertEquals("README.zip", resolve(url = "https://h/README", head = "PK\u0003\u0004rest".toByteArray(Charsets.ISO_8859_1)).value)
        assertEquals("README.pdf", resolve(url = "https://h/README", mime = "application/pdf; charset=binary").value)
        assertEquals("download.zip", resolve(url = "https://h/download.php?id=7", head = "PK\u0003\u0004".toByteArray(Charsets.ISO_8859_1)).value)
        assertEquals("wrongtype.zip", resolve(url = "https://h/wrongtype.zip", mime = "video/mp4").value) // R-PROBE-5.2
        assertEquals("wrongtype.zip", resolve(url = "https://h/wrongtype.zip", head = "%PDF-1".toByteArray()).value)
    }

    @Test fun sniffing() {
        fun s(vararg b: Int) = Kinds.sniff(ByteArray(b.size) { b[it].toByte() })
        assertEquals("gz", s(0x1f, 0x8b, 8))
        assertEquals("jpg", s(0xff, 0xd8, 0xff, 0xe0))
        assertEquals("mkv", s(0x1a, 0x45, 0xdf, 0xa3))
        assertEquals("mp4", Kinds.sniff("\u0000\u0000\u0000\u0018ftypisom".toByteArray(Charsets.ISO_8859_1)))
        assertEquals("heic", Kinds.sniff("\u0000\u0000\u0000\u0018ftypheic".toByteArray(Charsets.ISO_8859_1)))
        assertEquals("7z", s(0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c))
        assertNull(s(1, 2, 3))
        assertNull(Kinds.sniff(ByteArray(0)))
    }

    // ── Duplicates ───────────────────────────────────────────────────────

    @Test fun numbering() {
        assertEquals("a.bin", Names.numbered("a.bin", 0))
        assertEquals("a (1).bin", Names.numbered("a.bin", 1))
        assertEquals("a (12).tar.gz", Names.numbered("a.tar.gz", 12))
        assertEquals("README (2)", Names.numbered("README", 2))
        assertEquals(".bashrc (1)", Names.numbered(".bashrc", 1))
        val long = Names.numbered("a".repeat(196) + ".bin", 3)
        assertTrue(long.toByteArray().size <= 200)
        assertTrue(long.endsWith(" (3).bin") || long.endsWith(".bin"))
    }

    @Test fun smallestFreeNumber() {
        val used = setOf("a.bin", "a (1).bin", "a (3).bin")
        assertEquals("a (2).bin", Names.freeName("a.bin") { it in used })
        assertEquals("b.bin", Names.freeName("b.bin") { it in used })
    }

    // ── Fuzz ─────────────────────────────────────────────────────────────

    @Test fun randomTextNeverGivesAnUnsafeName() {
        val rnd = Random(20261221)
        val pool = listOf(
            "/", "\\", ":", "*", "?", "\"", "<", ">", "|", ".", "..", " ", "\t", "\n", "\u0000", "\u007F", "\u0085", "\u202E", "\u200F",
            "\uFEFF", "\u2028", "CON", "nul", "COM3", "LPT9", "a", "Z", "9", "\u00E9", "e\u0301", "\u65E5", "\uD83D\uDE00", "\uD83D", "\uDE00",
            "\uFFFF", "\uE000", "%", "%41", ";", ".txt", ".tar.gz", "\u0627\u0644", "\u2764\uFE0F", "\u200D", "a".repeat(80), "\u00E9".repeat(60),
        )
        val reserved = setOf("CON", "PRN", "AUX", "NUL") + (1..9).flatMap { listOf("COM$it", "LPT$it") }
        repeat(30000) {
            val raw = buildString { repeat(rnd.nextInt(0, 12)) { append(pool[rnd.nextInt(pool.size)]) } }
            for (emoji in listOf(true, false)) {
                val n = Names.sanitise(raw, emoji)
                val why = "from ${raw.map { it.code.toString(16) }} -> ${n.map { it.code.toString(16) }}"
                assertTrue(why, n.isNotEmpty())
                assertTrue(why, n.toByteArray().size <= Names.MAX_BYTES)
                assertEquals(why, n, String(n.toByteArray())) // no lone surrogates
                assertTrue(why, n.none { it in "/\\:*?\"<>|" || it.code < 0x20 || it.code == 0x7F || it.code in 0x80..0x9F })
                assertTrue(why, n.none { it.code in setOf(0x202E, 0x200F, 0xFEFF, 0x2028) })
                assertFalse(why, n.startsWith(".") || n.startsWith(" ") || n.endsWith(".") || n.endsWith(" "))
                assertTrue(why, n.substringBefore('.').uppercase() !in reserved)
                assertEquals(why, n, Normalizer.normalize(n, Normalizer.Form.NFC))
                if (!emoji) assertTrue(why, n.codePoints().noneMatch { it >= 0x10000 })
                assertEquals(why, n, Names.sanitise(n, emoji))
            }
        }
    }

    @Test fun randomHeadersNeverCrash() {
        val rnd = Random(7)
        val bits = listOf("attachment", "inline", ";", "=", "\"", "filename", "filename*", "UTF-8''", "%", "%E2%82", "=?", "?=", "?B?", "?Q?", "\\", " ", "x", "\u00C3\u00A9")
        repeat(20000) {
            val h = buildString { repeat(rnd.nextInt(0, 14)) { append(bits[rnd.nextInt(bits.size)]) } }
            val n = Names.resolve(h, "https://h/$h", null).value
            assertTrue(n.isNotEmpty() && n.toByteArray().size <= Names.MAX_BYTES)
        }
    }
}
