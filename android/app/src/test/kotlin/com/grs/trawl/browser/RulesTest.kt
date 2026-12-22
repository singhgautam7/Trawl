package com.grs.trawl.browser

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import androidx.test.core.app.ApplicationProvider
import okhttp3.OkHttp
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class RulesTest {
    // In the app, androidx.startup does this; the public suffix list is an asset.
    @Before fun suffixList() = OkHttp.initialize(ApplicationProvider.getApplicationContext())

    private fun rules(vararg lines: String) = RuleSet().add(sequenceOf("[Adblock Plus 2.0]", *lines))

    private fun RuleSet.blocks(url: String, page: String = "news.example", type: Int = ReqType.SCRIPT) =
        verdict(Req(url, url.substringAfter("://").substringBefore('/').substringBefore(':'), page, type)) == true

    @Test fun hostsFilesBlockNamesAndTheirSubdomains() {
        val set = RuleSet().add(sequenceOf("# comment", "0.0.0.0 ads.example # why", "127.0.0.1 localhost", "tracker.net"))
        assertTrue(set.blocks("https://ads.example/x"))
        assertTrue(set.blocks("https://cdn.ads.example/x"))
        assertTrue(set.blocks("https://tracker.net/"))
        assertFalse(set.blocks("https://badads.example/x"))
        assertFalse(set.blocks("http://localhost/x"))
        assertEquals(2, set.size)
    }

    @Test fun anchorsWildcardsAndSeparators() {
        val set = rules("||cdn.test^*banner", "|https://start.test/", "-ad-unit.", "/promo^", "swf|")
        assertTrue(set.blocks("https://a.cdn.test/x/banner.png"))
        assertFalse(set.blocks("https://nocdn.test/banner.png"))
        assertFalse(set.blocks("https://other.test/?u=cdn.test/banner"))
        assertTrue(set.blocks("https://start.test/a"))
        assertFalse(set.blocks("https://x.test/?https://start.test/"))
        assertTrue(set.blocks("https://x.test/big-ad-unit.js"))
        assertTrue(set.blocks("https://x.test/promo?1"))
        assertTrue(set.blocks("https://x.test/promo"))
        assertFalse(set.blocks("https://x.test/promotion"))
        assertTrue(set.blocks("https://x.test/movie.swf"))
        assertFalse(set.blocks("https://x.test/swf/a"))
    }

    @Test fun typePartyAndDomainOptions() {
        val set = rules(
            "||third.test^\$third-party", "||img.test^\$image", "||notimg.test^\$~image",
            "||on.test^\$domain=a.example|~b.a.example",
        )
        assertTrue(set.blocks("https://third.test/x"))
        assertFalse(set.blocks("https://third.test/x", page = "www.third.test"))
        assertTrue(set.blocks("https://img.test/x", type = ReqType.IMAGE))
        assertFalse(set.blocks("https://img.test/x", type = ReqType.SCRIPT))
        assertFalse(set.blocks("https://notimg.test/x", type = ReqType.IMAGE))
        assertTrue(set.blocks("https://on.test/x", page = "www.a.example"))
        assertFalse(set.blocks("https://on.test/x", page = "b.a.example"))
        assertFalse(set.blocks("https://on.test/x", page = "c.example"))
    }

    @Test fun exceptionsWinAndUnknownOptionsLeaveTheRuleOut() {
        val set = rules(
            "||ads.test^", "@@||ads.test/ok.js", "@@||friend.example^\$document",
            "||x.test^\$redirect=noop", "||y.test^\$popup", "/regex[0-9]+/", "*",
        )
        assertTrue(set.blocks("https://ads.test/bad.js"))
        assertFalse(set.blocks("https://ads.test/ok.js"))
        assertFalse(set.blocks("https://ads.test/bad.js", page = "friend.example"))
        assertFalse(set.blocks("https://x.test/a"))
        assertFalse(set.blocks("https://y.test/a"))
        assertFalse(set.blocks("https://anything.test/regex1"))
    }

    @Test fun elementHiding() {
        val set = rules(
            "##.ad", "##.banner", "site.example##.box", "~quiet.example##.loud", "ok.example#@#.ad",
            "bad.example##a{}body{background:url(//x)}", "x.example#?#div:has-text(Ad)", "@@||calm.example^\$elemhide",
        )
        assertEquals(listOf(".ad", ".banner", ".loud", ".box"), set.hidden("www.site.example"))
        assertEquals(listOf(".banner", ".loud"), set.hidden("ok.example"))
        assertEquals(listOf(".ad", ".banner"), set.hidden("quiet.example"))
        assertEquals(listOf(".ad", ".banner", ".loud"), set.hidden("bad.example"))
        assertTrue(set.hidden("calm.example").isEmpty())
    }

    @Test fun fiftyThousandRulesAnswerWellUnderAMillisecond() {
        val lines = sequence {
            yield("[Adblock Plus 2.0]")
            for (i in 0 until 50_000) {
                yield(
                    when (i % 5) {
                        0 -> "||host$i.adnet.test^"
                        1 -> "||cdn.test/path$i/*.js\$script,third-party"
                        2 -> "/banner$i-"
                        3 -> "@@||allowed$i.test^\$image"
                        else -> "-advert-$i."
                    },
                )
            }
        }
        val set = RuleSet().add(lines)
        assertTrue(set.size > 49_000)
        val urls = (0 until 2000).map { "https://static$it.site.example/assets/js/app.$it.min.js?v=123&ref=home" }
        fun run() = urls.count { set.blocks(it) }
        repeat(3) { run() } // warm up
        val start = System.nanoTime()
        assertEquals(0, run())
        val perRequestMs = (System.nanoTime() - start) / 1e6 / urls.size
        println("matcher: $perRequestMs ms per request with ${set.size} rules")
        assertTrue("$perRequestMs ms", perRequestMs < 0.2)
        assertTrue(set.blocks("https://cdn.test/path11/a.js"))
        assertTrue(set.blocks("https://x.test/banner12-a.gif"))
    }
}
