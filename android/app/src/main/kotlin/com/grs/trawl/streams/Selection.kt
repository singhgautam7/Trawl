package com.grs.trawl.streams

import com.grs.trawl.engine.Settings
import java.util.Locale

/** R-STR-2: which tracks to take when the person didn't say. */
object Selection {
    /** A saved id, else the closest thing to it in a playlist that has changed. */
    fun video(options: List<Option>, savedId: String?, settings: Settings): Option {
        options.firstOrNull { it.id == savedId }?.let { return it }
        val saved = savedId?.split('|')?.getOrNull(1)?.toIntOrNull()
        val quality = saved?.toString() ?: settings.string("st.quality")
        val byRank = options.sortedWith(compareBy({ it.height ?: 0 }, { it.bandwidth ?: 0 }))
        return when (val height = quality.toIntOrNull()) {
            null -> if (quality == "lowest") byRank.first() else byRank.last() // "ask" with no answer takes the best
            else -> byRank.lastOrNull { (it.height ?: 0) <= height } ?: byRank.first()
        }
    }

    fun audio(options: List<Option>, savedId: String?, settings: Settings, language: String = Locale.getDefault().language): Option? {
        if (options.isEmpty()) return null
        options.firstOrNull { it.id == savedId }?.let { return it }
        val lang = savedId?.split('|')?.getOrNull(1)?.takeIf { it.isNotEmpty() }
            ?: language.takeIf { settings.string("st.audioLang") == "device" }
        val original = options.firstOrNull { it.isDefault } ?: options.first()
        return lang?.let { l -> options.filter { sameLanguage(it.language, l) }.let { m -> m.firstOrNull { it.isDefault } ?: m.firstOrNull() } } ?: original
    }

    /** [savedIds] null means no choice was made; empty means the person ticked none. */
    fun subtitles(options: List<Option>, savedIds: List<String>?, settings: Settings, language: String = Locale.getDefault().language): List<Option> {
        if (savedIds != null) return options.filter { it.id in savedIds }
        return when (settings.string("st.subtitles")) {
            "all" -> options
            "device" -> options.filter { sameLanguage(it.language, language) }.take(1)
            else -> emptyList()
        }
    }

    private fun sameLanguage(a: String?, b: String) = a != null && Locale.forLanguageTag(a).language == Locale.forLanguageTag(b).language
}
