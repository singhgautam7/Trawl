package com.grs.trawl.browser

import androidx.webkit.UserAgentMetadata
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.util.concurrent.ConcurrentHashMap

/** What a request is for, as bits, so a rule's type options are one `and`. */
object ReqType {
    const val SCRIPT = 1
    const val IMAGE = 2
    const val STYLESHEET = 4
    const val FONT = 8
    const val MEDIA = 16
    const val XHR = 32
    const val SUBDOCUMENT = 64
    const val WEBSOCKET = 128
    const val PING = 256
    const val OTHER = 512
    const val ALL = 1023

    /** WebView doesn't say what a request is for, so guess from the Accept header and the extension. */
    fun guess(url: String, accept: String?): Int {
        if (accept != null) {
            if (accept.startsWith("text/css")) return STYLESHEET
            if (accept.startsWith("image/")) return IMAGE
            if (accept.startsWith("text/html")) return SUBDOCUMENT
        }
        val path = url.substringBefore('?').substringBefore('#')
        return when (path.substringAfterLast('/').substringAfterLast('.', "").lowercase()) {
            "js", "mjs" -> SCRIPT
            "css" -> STYLESHEET
            "png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "avif" -> IMAGE
            "woff", "woff2", "ttf", "otf" -> FONT
            "mp4", "webm", "mp3", "m4a", "m3u8", "mpd", "ts", "m4s" -> MEDIA
            else -> XHR or OTHER
        }
    }
}

/** One request to judge. [url] is the whole address; [pageHost] is the page that made it. */
class Req(url: String, host: String, pageHost: String, val type: Int) {
    val url = url.lowercase()
    val host = host.lowercase()
    val pageHost = pageHost.lowercase()
    val thirdParty: Boolean by lazy {
        val page = this.pageHost
        val own = this.host
        // A parent or child of the page is its own without asking the suffix list.
        page.isNotEmpty() && page != own && !page.endsWith(".$own") && !own.endsWith(".$page") && Domains.site(own) != Domains.site(page)
    }
}

object Domains {
    private val cache = ConcurrentHashMap<String, String>()

    /** The part of a host that one owner holds: `a.b.example.co.uk` is `example.co.uk`. */
    fun site(host: String): String {
        if (cache.size > 2000) cache.clear()
        // The suffix list is an asset; without it a host is its own site, which only makes more requests third-party.
        return cache.getOrPut(host) { runCatching { "http://$host/".toHttpUrlOrNull()?.topPrivateDomain() }.getOrNull() ?: host }
    }

    /** [host] and each of its parents. */
    fun suffixes(host: String): Sequence<String> = generateSequence(host) { h -> h.substringAfter('.', "").ifEmpty { null } }

    fun within(host: String, domains: Collection<String>) = suffixes(host).any { it in domains }
}

/** One network rule that isn't a plain domain. */
internal class NetRule(
    private val body: String,
    private val domainAnchor: Boolean,
    private val startAnchor: Boolean,
    private val endAnchor: Boolean,
    private val types: Int,
    private val third: Boolean?,
    private val on: List<String>,
    private val notOn: List<String>,
) {
    fun matches(r: Req): Boolean {
        if (types and r.type == 0) return false
        if (third != null && third != r.thirdParty) return false
        if (on.isNotEmpty() && !Domains.within(r.pageHost, on)) return false
        if (notOn.isNotEmpty() && Domains.within(r.pageHost, notOn)) return false
        val url = r.url
        return when {
            startAnchor -> at(url, 0)
            domainAnchor -> {
                var i = url.indexOf("://") + 3
                val end = i + r.host.length
                while (i < end) {
                    if (at(url, i)) return true
                    val dot = url.indexOf('.', i)
                    if (dot < 0) break
                    i = dot + 1
                }
                false
            }
            else -> (0..url.length).any { at(url, it) }
        }
    }

    /** Glob match from [from]: `*` is anything, `^` is a separator or the end. */
    private fun at(url: String, from: Int): Boolean {
        var p = 0
        var u = from
        var star = -1
        var mark = 0
        while (true) {
            if (p == body.length) {
                if (!endAnchor || u == url.length) return true
            } else {
                val c = body[p]
                if (c == '*') { star = p++; mark = u; continue }
                if (u < url.length && (c == url[u] || (c == '^' && separator(url[u])))) { p++; u++; continue }
                if (c == '^' && u == url.length) { p++; continue }
            }
            if (star < 0 || mark >= url.length) return false
            p = star + 1
            u = ++mark
        }
    }

    private fun separator(c: Char) = !(c.isLetterOrDigit() || c == '_' || c == '-' || c == '.' || c == '%')
}

/** Rules that either block or allow, found by one word of the address. */
internal class RuleIndex {
    val domains = HashSet<String>()
    private val byToken = HashMap<String, ArrayList<NetRule>>()

    // ponytail: rules with no usable word are tried on every request; lists have few of them.
    private val rest = ArrayList<NetRule>()

    fun add(token: List<String>, rule: NetRule) {
        val best = token.minByOrNull { byToken[it]?.size ?: 0 }
        if (best == null) rest += rule else byToken.getOrPut(best) { ArrayList(1) } += rule
    }

    fun matches(r: Req): Boolean {
        if (Domains.within(r.host, domains)) return true
        val url = r.url
        var i = 0
        while (i < url.length) {
            if (!word(url[i])) { i++; continue }
            var j = i + 1
            while (j < url.length && word(url[j])) j++
            if (j - i >= MIN_TOKEN) byToken[url.substring(i, j)]?.let { list -> if (list.any { it.matches(r) }) return true }
            i = j
        }
        return rest.any { it.matches(r) }
    }

    companion object {
        const val MIN_TOKEN = 3
        fun word(c: Char) = c in 'a'..'z' || c in '0'..'9' || c == '%'
    }
}

/**
 * Adblock and hosts syntax: network rules, exceptions, third-party, types, domains and simple element hiding.
 * A rule with anything this doesn't understand is left out, so a list never blocks more than it says.
 * Fill with [add] before sharing across threads; after that it is read only.
 */
class RuleSet {
    private val block = RuleIndex()
    private val allow = RuleIndex()
    private val pageAllow = HashSet<String>()
    private val noHide = HashSet<String>()
    private val generic = LinkedHashSet<String>()
    private val genericOff = HashSet<String>()
    private val onHost = HashMap<String, MutableList<String>>()
    private val notOnHost = HashMap<String, MutableSet<String>>()

    var size = 0
        private set

    fun add(lines: Sequence<String>): RuleSet {
        var adblock = false
        var first = true
        for (raw in lines) {
            val line = raw.trim()
            if (first && line.isNotEmpty()) {
                adblock = line.startsWith("[Adblock") || line.startsWith("!")
                first = false
            }
            if (line.isNotEmpty() && parse(line, adblock)) size++
        }
        return this
    }

    /** True to block, false to allow, null when no rule says anything. */
    fun verdict(r: Req): Boolean? = when {
        block.matches(r) -> !allow.matches(r) && !(pageAllow.isNotEmpty() && Domains.within(r.pageHost, pageAllow))
        allow.matches(r) -> false
        else -> null
    }

    /** Selectors to hide on [host]. */
    fun hidden(host: String): List<String> {
        if (Domains.within(host, pageAllow) || Domains.within(host, noHide)) return emptyList()
        val off = HashSet<String>()
        val extra = ArrayList<String>()
        for (d in Domains.suffixes(host)) {
            onHost[d]?.let(extra::addAll)
            notOnHost[d]?.let(off::addAll)
        }
        return (generic.asSequence().filter { it !in genericOff } + extra).filter { it !in off }.toList()
    }

    private fun parse(line: String, adblock: Boolean): Boolean {
        if (line.startsWith("!") || line.startsWith("[")) return false
        val hash = line.indexOf('#')
        if (hash >= 0) {
            val mark = COSMETIC.find(line)
            if (mark != null) return cosmetic(line, mark)
            if (hash == 0) return false // a comment
        }
        val hosts = HOSTS.matchEntire(line.substringBefore('#').trim())
        if (hosts != null) {
            val names = hosts.groupValues[1].lowercase().split(SPACES).filter { it !in LOCAL && HOSTNAME.matches(it) }
            block.domains += names
            return names.isNotEmpty()
        }
        var s = line
        val exception = s.startsWith("@@")
        if (exception) s = s.substring(2)
        if (!adblock && HOSTNAME.matches(s.lowercase())) {
            (if (exception) allow else block).domains += s.lowercase()
            return true
        }
        return network(s, exception)
    }

    private fun cosmetic(line: String, mark: MatchResult): Boolean {
        val selector = line.substring(mark.range.last + 1).trim()
        // Braces would let a list write its own CSS; the rest are extensions a browser can't read.
        if (selector.isEmpty() || selector.startsWith("+") || selector.startsWith("^") || UNSAFE.containsMatchIn(selector)) return false
        val exception = mark.value == "#@#"
        val domains = line.substring(0, mark.range.first).lowercase().split(',').filter { it.isNotEmpty() }
        val on = domains.filter { !it.startsWith("~") }
        val not = domains.filter { it.startsWith("~") }.map { it.substring(1) }
        if (exception) {
            if (on.isEmpty()) genericOff += selector else on.forEach { notOnHost.getOrPut(it) { HashSet() } += selector }
        } else {
            if (on.isEmpty()) generic += selector else on.forEach { onHost.getOrPut(it) { ArrayList(1) } += selector }
            not.forEach { notOnHost.getOrPut(it) { HashSet() } += selector }
        }
        return true
    }

    private fun network(line: String, exception: Boolean): Boolean {
        var s = line
        var include = 0
        var exclude = 0
        var third: Boolean? = null
        var on = emptyList<String>()
        var notOn = emptyList<String>()
        var document = false
        var elemhide = false
        if (s.length > 1 && s.startsWith("/") && (s.endsWith("/") || "/$" in s)) return false // a regular expression
        val dollar = s.lastIndexOf('$')
        if (dollar >= 0) {
            for (option in s.substring(dollar + 1).lowercase().split(',')) {
                val negated = option.startsWith("~")
                val name = option.removePrefix("~")
                val type = TYPES[name]
                when {
                    type != null -> if (negated) exclude = exclude or type else include = include or type
                    name == "third-party" || name == "3p" -> third = !negated
                    name == "first-party" || name == "1p" -> third = negated
                    name.startsWith("domain=") -> {
                        val d = name.substring(7).split('|').filter { it.isNotEmpty() }
                        on = d.filter { !it.startsWith("~") }
                        notOn = d.filter { it.startsWith("~") }.map { it.substring(1) }
                    }
                    name == "document" && exception -> document = true
                    (name == "elemhide" || name == "generichide") && exception -> elemhide = true
                    name == "important" || name == "all" -> Unit
                    else -> return false
                }
            }
            s = s.substring(0, dollar)
        }
        s = s.lowercase()
        val domainAnchor = s.startsWith("||")
        if (domainAnchor) s = s.substring(2)
        val startAnchor = !domainAnchor && s.startsWith("|")
        if (startAnchor) s = s.substring(1)
        val endAnchor = s.endsWith("|")
        if (endAnchor) s = s.dropLast(1)

        val bare = s.removeSuffix("^")
        if (document || elemhide) {
            if (!domainAnchor || !HOSTNAME.matches(bare)) return false
            (if (document) pageAllow else noHide) += bare
            return true
        }
        val types = (if (include != 0) include else ReqType.ALL) and exclude.inv()
        val plain = types == ReqType.ALL && third == null && on.isEmpty() && notOn.isEmpty()
        val index = if (exception) allow else block
        if (domainAnchor && plain && !endAnchor && s.endsWith("^") && HOSTNAME.matches(bare)) {
            index.domains += bare
            return true
        }
        // Something this short with nothing to narrow it would block half the web.
        if (s.count { it != '*' && it != '^' } < 3 && on.isEmpty()) return false
        val tokens = tokens(s, domainAnchor || startAnchor, endAnchor)
        // A leading or trailing star makes the matching anchor meaningless.
        val body = s.trim('*')
        index.add(tokens, NetRule(body, domainAnchor && !s.startsWith("*"), startAnchor && !s.startsWith("*"), endAnchor && !s.endsWith("*"), types, third, on, notOn))
        return true
    }

    /** Words of the pattern that must appear whole in any address it matches. */
    private fun tokens(s: String, leftAnchored: Boolean, rightAnchored: Boolean): List<String> {
        val out = ArrayList<String>()
        var i = 0
        while (i < s.length) {
            if (!RuleIndex.word(s[i])) { i++; continue }
            var j = i + 1
            while (j < s.length && RuleIndex.word(s[j])) j++
            val left = if (i == 0) leftAnchored else s[i - 1] != '*'
            val right = if (j == s.length) rightAnchored else s[j] != '*'
            if (left && right && j - i >= RuleIndex.MIN_TOKEN) {
                val t = s.substring(i, j)
                if (t !in COMMON) out += t
            }
            i = j
        }
        return out
    }

    private companion object {
        val COSMETIC = Regex("#@?[?$]?#")
        val UNSAFE = Regex("""[{}]|:-abp-|:has-text|:contains\(|:xpath\(|:style\(|:remove\(|:matches-|:upward\(""")
        val HOSTS = Regex("""^(?:0\.0\.0\.0|127\.0\.0\.1|::1?|::)\s+(.+)$""")
        val SPACES = Regex("\\s+")
        val HOSTNAME = Regex("""^(?=.{4,253}$)([a-z0-9_]([a-z0-9_-]*[a-z0-9_])?\.)+[a-z][a-z0-9-]*[a-z0-9]$""")
        val LOCAL = setOf("localhost", "localhost.localdomain", "local", "broadcasthost", "ip6-localhost", "ip6-loopback", "0.0.0.0")
        val COMMON = setOf("http", "https", "www", "com")
        val TYPES = mapOf(
            "script" to ReqType.SCRIPT, "image" to ReqType.IMAGE, "stylesheet" to ReqType.STYLESHEET, "css" to ReqType.STYLESHEET,
            "font" to ReqType.FONT, "media" to ReqType.MEDIA, "xmlhttprequest" to ReqType.XHR, "xhr" to ReqType.XHR,
            "subdocument" to ReqType.SUBDOCUMENT, "frame" to ReqType.SUBDOCUMENT, "websocket" to ReqType.WEBSOCKET,
            "ping" to ReqType.PING, "other" to ReqType.OTHER, "object" to ReqType.OTHER,
        )
    }
}

/** Whether an answer is Cloudflare's "verify you are human" page, which it marks with this header. */
internal fun isRobotCheck(headers: Map<String, String>) =
    headers.any { (name, value) -> name.equals("cf-mitigated", ignoreCase = true) && value.equals("challenge", ignoreCase = true) }

/** Client hints that say the same as [agent]: no WebView, and a computer when it names one. */
internal fun hintsFor(agent: String, own: UserAgentMetadata, formFactors: Boolean = true): UserAgentMetadata {
    val b = UserAgentMetadata.Builder(own)
    val brands = own.brandVersionList.filterNot { it.brand == "Android WebView" }
    if (brands.isNotEmpty()) b.setBrandVersionList(brands)
    if ("Android" !in agent) {
        b.setMobile(false).setPlatform("Linux").setPlatformVersion("").setModel("").setArchitecture("x86").setBitness(64)
        if (formFactors) b.setFormFactors(listOf(UserAgentMetadata.FORM_FACTOR_DESKTOP))
    }
    return b.build()
}
