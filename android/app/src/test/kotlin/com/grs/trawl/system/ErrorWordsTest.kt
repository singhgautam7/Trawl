package com.grs.trawl.system

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Test

/** `ErrorWords.kt` must say what `lib/core/errors/error_table.dart` says. */
class ErrorWordsTest {
    private val literal = """'((?:[^'\\]|\\.)*)'"""

    private fun dart(): Map<String, Triple<String, String, Map<String, String>>> {
        val file = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { File(it, "lib/core/errors/error_table.dart") }.first { it.exists() }
        val table = file.readText().substringAfter("const errorTable").substringBefore("final _byId")
        fun String.plain() = replace("\\'", "'")
        return table.split("ErrorDef(").drop(1).associate { chunk ->
            val (id, title, message) = Regex(literal).findAll(chunk.substringBefore('[')).map { it.groupValues[1].plain() }.toList()
            val block = Regex("""variants:\s*\{(.*?)\}\s*,?\s*\)""", RegexOption.DOT_MATCHES_ALL).find(chunk)?.groupValues?.get(1).orEmpty()
            val variants = Regex("$literal\\s*:\\s*$literal").findAll(block).associate { it.groupValues[1].plain() to it.groupValues[2].plain() }
            id to Triple(title, message, variants)
        }
    }

    @Test fun `same ids, titles, messages and variants`() {
        assertEquals(dart(), ErrorWords.table.mapValues { Triple(it.value.title, it.value.message, it.value.variants) })
    }
}
