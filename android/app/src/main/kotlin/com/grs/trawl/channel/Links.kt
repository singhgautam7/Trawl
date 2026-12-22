package com.grs.trawl.channel

/** Web links in free text, with `file[01-20].zip` written out. */
object Links {
    private const val MAX = 1000
    private val URL = Regex("""https?://[^\s<>"']+""", RegexOption.IGNORE_CASE)
    private val RANGE = Regex("""\[(\d{1,6})-(\d{1,6})]""")

    fun parse(text: String): List<String> =
        URL.findAll(text).map { it.value.trimEnd('.', ',', ';', ':', '!', '?', ')', '}') }
            .flatMap { expand(it) }.distinct().take(MAX).toList()

    private fun expand(url: String): Sequence<String> {
        val m = RANGE.find(url) ?: return sequenceOf(url)
        val (from, to) = m.destructured
        if (from.toInt() > to.toInt()) return sequenceOf(url)
        val width = if (from.startsWith("0")) from.length else 1
        return (from.toInt()..to.toInt()).asSequence().take(MAX)
            .flatMap { expand(url.replaceRange(m.range, it.toString().padStart(width, '0'))) }
    }
}
