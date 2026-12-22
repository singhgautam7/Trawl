package com.grs.trawl.browser

import com.grs.trawl.files.Kinds
import java.io.IOException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.Dispatchers
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

data class GrabRequest(
    val urls: List<String>,
    val kinds: Set<String>,
    val depth: Int,
    val sameSite: Boolean,
    val maxFiles: Int,
    val maxBytes: Long? = null,
    val filter: String? = null,
)

data class Grabbed(val url: String, val name: String, val kind: String, val size: Long)

data class GrabProgress(val files: Int, val pagesRead: Int, val pagesTotal: Int)

/** What a site's robots.txt says to us. */
class Robots private constructor(private val rules: List<Pair<Regex, Pair<Boolean, Int>>>, val delayMs: Long) {
    /** The longest matching path wins; a tie goes to allow. */
    fun allows(path: String): Boolean =
        rules.filter { it.first.containsMatchIn(path) }
            .maxWithOrNull(compareBy<Pair<Regex, Pair<Boolean, Int>>> { it.second.second }.thenBy { it.second.first })
            ?.second?.first ?: true

    companion object {
        val OPEN = Robots(emptyList(), 0)
        val CLOSED = parse("User-agent: *\nDisallow: /")

        /** The group naming [agent], else the `*` group. */
        fun parse(text: String, agent: String = "trawl"): Robots {
            class Group { val agents = ArrayList<String>(); val rules = ArrayList<Pair<Regex, Pair<Boolean, Int>>>(); var delay = 0L }
            val groups = ArrayList<Group>()
            var open: Group? = null
            var naming = false
            for (raw in text.lineSequence().take(5000)) {
                val line = raw.substringBefore('#').trim()
                val key = line.substringBefore(':', "").trim().lowercase()
                val value = line.substringAfter(':').trim()
                if (key == "user-agent") {
                    if (!naming) open = Group().also { groups += it }
                    open!!.agents += value.lowercase()
                    naming = true
                    continue
                }
                if (key.isEmpty()) continue
                naming = false
                val g = open ?: continue
                when (key) {
                    "allow", "disallow" -> if (value.isNotEmpty() && value.length < 500) {
                        val end = value.endsWith("$")
                        val pattern = value.removeSuffix("$").split('*').joinToString(".*") { Regex.escape(it) }
                        g.rules += Regex("^" + pattern + if (end) "$" else "") to (( key == "allow") to value.length)
                    }
                    "crawl-delay" -> g.delay = ((value.toDoubleOrNull() ?: 0.0) * 1000).toLong().coerceIn(0, MAX_DELAY_MS)
                }
            }
            val mine = groups.filter { g -> g.agents.any { it != "*" && agent.startsWith(it) } }
                .ifEmpty { groups.filter { "*" in it.agents } }
            return Robots(mine.flatMap { it.rules }, mine.maxOfOrNull { it.delay } ?: 0)
        }

        private const val MAX_DELAY_MS = 10_000L
    }
}

/**
 * Reads pages for files to download, one request at a time, never faster than one a [paceMs] to a host, and
 * only where robots.txt lets it. Results stay in memory. Stops at its depth, count, size and page limits.
 */
class Grabber(
    client: OkHttpClient,
    private val userAgent: String,
    private val paceMs: Long = 700,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
    private val sleep: suspend (Long) -> Unit = { delay(it) },
    private val maxPages: Int = 200,
) {
    private val client = client.newBuilder().followRedirects(false).followSslRedirects(false).build()
    private val robots = HashMap<String, Robots>()
    private val lastAt = HashMap<String, Long>()

    /** Why the last request got no answer. Null after [fetch] means robots.txt said no. */
    private var failure: ListProblem? = null

    /** Null when a start page was read, else why the first one was not. */
    suspend fun run(spec: GrabRequest, found: (Grabbed) -> Unit, progress: (GrabProgress) -> Unit): ListProblem? {
        val given = spec.urls.mapNotNull { Address.url(it)?.toHttpUrlOrNull() }
        val starts = given.filterNot { Finder.unsupported(it.host) }
        if (starts.isEmpty()) {
            return if (given.isEmpty()) ListProblem("E-35") else ListProblem("E-35", mapOf("scheme" to "YouTube"))
        }
        var opened = false
        var problem: ListProblem? = null
        val sites = starts.map { Domains.site(it.host) }.toSet()
        val filter = spec.filter?.takeIf { it.isNotBlank() }?.let { f ->
            runCatching { Regex(f, RegexOption.IGNORE_CASE) }.getOrElse { Regex(Regex.escape(f), RegexOption.IGNORE_CASE) }
        }
        val seen = HashSet<HttpUrl>()
        val pages = ArrayDeque<Triple<HttpUrl, Int, Int>>() // address, depth, redirects so far
        starts.forEach { if (seen.add(it)) pages += Triple(it, 0, 0) }
        var total = pages.size
        var read = 0
        var files = 0
        fun report() = progress(GrabProgress(files, read, total))
        report()
        while (pages.isNotEmpty() && files < spec.maxFiles && read < maxPages) {
            currentCoroutineContext().ensureActive()
            val (url, depth, hops) = pages.removeFirst()
            failure = null
            var why: ListProblem? = null
            var moved = false
            val links = fetch(url, head = false) { r ->
                if (r.isRedirect) {
                    val to = r.header("Location")?.let(url::resolve)
                    if (to != null && hops < MAX_HOPS && (!spec.sameSite || Domains.site(to.host) in sites) && seen.add(to)) {
                        pages.addFirst(Triple(to, depth, hops + 1))
                        total++
                        moved = true
                    } else {
                        why = if (hops >= MAX_HOPS) ListProblem("E-17a") else unusable(r.code)
                    }
                    null
                } else if (r.isSuccessful && r.body.contentType()?.subtype?.contains("html") == true) {
                    links(url, r.peekBody(MAX_PAGE).string())
                } else {
                    why = if (r.isSuccessful) ListProblem("E-67") else status(r.code)
                    null
                }
            }
            if (depth == 0) {
                if (links != null) opened = true
                // No answer and no failure: robots.txt said no.
                else if (!moved) problem = problem ?: why ?: failure ?: ListProblem("E-66")
            }
            read++
            report()
            for (link in links.orEmpty()) {
                if (files >= spec.maxFiles) break
                if (Finder.unsupported(link.host) || !seen.add(link)) continue
                if (spec.sameSite && Domains.site(link.host) !in sites) continue
                val name = link.pathSegments.lastOrNull().orEmpty()
                val ext = name.substringAfterLast('.', "").lowercase()
                if (ext.isEmpty() || ext in PAGES) {
                    if (depth < spec.depth && total < maxPages) {
                        pages += Triple(link, depth + 1, 0)
                        total++
                    }
                    continue
                }
                if (ext in ASSETS) continue
                val kind = Kinds.of(name)
                if (spec.kinds.isNotEmpty() && kind !in spec.kinds) continue
                if (filter != null && !filter.containsMatchIn(link.toString())) continue
                if (!allowed(link)) continue
                val size = fetch(link, head = true) { r -> r.header("Content-Length")?.toLongOrNull().takeIf { r.isSuccessful } } ?: -1
                if (spec.maxBytes != null && size > spec.maxBytes) continue
                files++
                found(Grabbed(link.toString(), name, kind, size))
                report()
            }
        }
        report()
        return problem.takeUnless { opened }
    }

    private fun unusable(code: Int) = ListProblem("E-28", mapOf("code" to code.toString()))

    /** A page that answered, but not with one we can read. */
    private fun status(code: Int) = when (code) {
        401, 407 -> ListProblem("E-08")
        403 -> ListProblem("E-05")
        404, 410 -> ListProblem("E-25")
        in 500..599, 429 -> ListProblem("E-27")
        else -> unusable(code)
    }

    private fun network(e: IOException) = ListProblem(
        when (e) {
            is java.net.UnknownHostException, is java.net.ConnectException -> "E-21"
            is javax.net.ssl.SSLException -> "E-23"
            is java.net.SocketTimeoutException -> "E-16a"
            else -> "E-22"
        },
    )

    private suspend fun <T> fetch(url: HttpUrl, head: Boolean, read: (Response) -> T?): T? {
        if (!allowed(url)) return null
        return call(url, head, robots[origin(url)]?.delayMs ?: 0, read)
    }

    private suspend fun <T> call(url: HttpUrl, head: Boolean, delayMs: Long, read: (Response) -> T?): T? {
        val wait = (lastAt[url.host] ?: Long.MIN_VALUE / 2) + maxOf(paceMs, delayMs) - now()
        if (wait > 0) sleep(wait)
        lastAt[url.host] = now()
        val request = Request.Builder().url(url).header("User-Agent", userAgent).apply { if (head) head() }.build()
        return try {
            runInterruptible(Dispatchers.IO) { client.newCall(request).execute().use(read) }
        } catch (e: IOException) {
            failure = network(e)
            null
        }
    }

    private suspend fun allowed(url: HttpUrl): Boolean {
        val origin = origin(url)
        val rules = robots[origin] ?: run {
            var at = url.resolve("/robots.txt")!!
            var result: Robots? = null
            var hops = 0
            while (result == null) {
                var moved: HttpUrl? = null
                val got = call(at, head = false, 0) { r ->
                    when {
                        r.isSuccessful -> Robots.parse(r.peekBody(MAX_ROBOTS).string())
                        r.isRedirect -> { moved = r.header("Location")?.let(at::resolve); null }
                        r.code in 400..499 && r.code != 429 -> Robots.OPEN
                        else -> { failure = status(r.code); Robots.CLOSED }
                    }
                }
                val to = moved
                if (to != null && hops++ < MAX_HOPS) at = to else result = got ?: Robots.CLOSED
            }
            result.also { robots[origin] = it }
        }
        return rules.allows(url.encodedPath + (url.encodedQuery?.let { "?$it" } ?: ""))
    }

    private fun origin(url: HttpUrl) = "${url.scheme}://${url.host}:${url.port}"

    private fun links(page: HttpUrl, html: String): List<HttpUrl> {
        val base = BASE.find(html)?.value()?.let(page::resolve) ?: page
        return LINK.findAll(html).mapNotNull { m ->
            val raw = m.value().trim().replace("&amp;", "&")
            raw.takeIf { it.length < Finder.MAX_URL && !it.startsWith("#") }?.let(base::resolve)?.newBuilder()?.fragment(null)?.build()
        }.distinct().take(MAX_LINKS).toList()
    }

    /** The one of the three value groups that matched: double quoted, single quoted or bare. */
    private fun MatchResult.value() = groupValues.drop(1).firstOrNull { it.isNotEmpty() }.orEmpty()

    private companion object {
        const val MAX_PAGE = 2L * 1024 * 1024
        const val MAX_ROBOTS = 500L * 1024
        const val MAX_LINKS = 3000
        const val MAX_HOPS = 5
        /** An attribute's value; HTML allows it without quotes when it holds no space. */
        const val VALUE = """\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"""
        val LINK = Regex("""<(?:a|area|source|video|audio|img|iframe|track|embed)\b[^>]*?\s(?:href|src)$VALUE""", RegexOption.IGNORE_CASE)
        val BASE = Regex("""<base\b[^>]*?\shref$VALUE""", RegexOption.IGNORE_CASE)
        val PAGES = setOf("html", "htm", "php", "asp", "aspx", "jsp", "cgi", "shtml")
        val ASSETS = setOf("css", "js", "ico", "woff", "woff2", "ttf")
    }
}
