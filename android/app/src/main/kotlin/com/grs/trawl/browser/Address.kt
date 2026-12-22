package com.grs.trawl.browser

import java.net.URLEncoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

/** What was typed into the address bar: an address, or words to search for. */
object Address {
    private val HOST = Regex("""^(localhost|(\d{1,3}\.){3}\d{1,3}|\[[0-9a-fA-F:]+]|([\p{L}\p{N}_-]+\.)+(\p{L}{2,}|xn--[a-z0-9-]+))(:\d{1,5})?([/?#].*)?$""")

    /** The address to open, or null when [input] is words. Only http and https come out of typed text. */
    fun url(input: String): String? {
        val s = input.trim()
        if (s.isEmpty() || s.any { it.isWhitespace() }) return null
        if (s.equals("about:blank", true)) return "about:blank"
        val full = when {
            s.startsWith("http://", true) || s.startsWith("https://", true) -> s
            !HOST.matches(s) -> return null
            s.startsWith("localhost") || s.first() == '[' || s.substringBefore('/').substringBefore(':').all { it.isDigit() || it == '.' } -> "http://$s"
            else -> "https://$s"
        }
        return full.toHttpUrlOrNull()?.toString()
    }

    private val ENGINES = mapOf(
        "google" to "https://www.google.com/search?q=%s",
        "bing" to "https://www.bing.com/search?q=%s",
        "duckduckgo" to "https://duckduckgo.com/?q=%s",
        "brave" to "https://search.brave.com/search?q=%s",
        "yandex" to "https://yandex.com/search/?text=%s",
        "baidu" to "https://www.baidu.com/s?wd=%s",
        "startpage" to "https://www.startpage.com/sp/search?query=%s",
    )

    fun search(words: String, engine: String, custom: String): String {
        val template = ENGINES[engine]
            ?: custom.takeIf { "%s" in it && url(it.replace("%s", "x")) != null }
            ?: ENGINES.getValue("google")
        return template.replace("%s", URLEncoder.encode(words.trim(), "UTF-8"))
    }

    fun resolve(input: String, engine: String, custom: String) = url(input) ?: search(input, engine, custom)

    /** Where each engine lists suggestions. All answer `["typed", ["one", "two"]]`. Others have none. */
    val SUGGEST = mapOf(
        "google" to "https://suggestqueries.google.com/complete/search?client=firefox&q=",
        "bing" to "https://api.bing.com/osjson.aspx?query=",
        "duckduckgo" to "https://duckduckgo.com/ac/?type=list&q=",
        "brave" to "https://search.brave.com/api/suggest?q=",
        "yandex" to "https://suggest.yandex.com/suggest-ff.cgi?part=",
    )

    /** Blocking. Empty on any problem: suggestions are never worth an error. */
    fun suggestions(client: OkHttpClient, base: String, words: String): List<String> = runCatching {
        client.newCall(Request.Builder().url(base + URLEncoder.encode(words, "UTF-8")).build()).execute().use { r ->
            if (!r.isSuccessful) return emptyList()
            val body = r.peekBody(64 * 1024L).string()
            Json.parseToJsonElement(body).jsonArray[1].jsonArray.map { it.jsonPrimitive.content }.take(8)
        }
    }.getOrDefault(emptyList())
}
