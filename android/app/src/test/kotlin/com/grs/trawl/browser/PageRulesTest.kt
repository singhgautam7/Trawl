package com.grs.trawl.browser

import androidx.webkit.UserAgentMetadata
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PageRulesTest {
    @Test fun refererGivesOtherSitesOnlyTheOrigin() {
        val page = "https://u:p@a.test/watch?id=1#t"
        assertEquals("https://a.test/watch?id=1", Browser.referer(page, "https://a.test/v.mp4"))
        assertEquals("https://a.test/", Browser.referer(page, "https://cdn.test/v.mp4"))
        assertNull(Browser.referer(page, "http://a.test/v.mp4"))
        assertNull(Browser.referer("", "https://a.test/v.mp4"))
    }

    @Test fun sitePermissionsAreKeptOneByOne() {
        val saved = SitePermissions.set(SitePermissions.set(null, "camera", true), "location", false)
        assertEquals("camera=allow,location=block", saved)
        assertEquals(true, SitePermissions.get(saved, "camera"))
        assertEquals(false, SitePermissions.get(saved, "location"))
        assertNull(SitePermissions.get(saved, "microphone"))
        assertNull(SitePermissions.get("rubbish", "camera"))
    }

    @Test fun onlyAPullFromTheTopOfAPageThatRanOutReloads() {
        fun pull(atTop: Boolean = true, ranOut: Boolean = true, toX: Float = 0f, toY: Float = 200f): Boolean {
            val p = Pull(100f)
            p.down(0f, 0f, atTop)
            if (ranOut) p.overscrolled(0, true)
            return p.up(toX, toY)
        }
        assertTrue(pull())
        assertFalse(pull(atTop = false)) // scrolled down when the finger landed
        assertFalse(pull(ranOut = false)) // the page scrolled something, or took the touch
        assertFalse(pull(toY = 50f))
        assertFalse(pull(toY = -200f))
        assertFalse(pull(toX = 150f)) // sideways
        val pinch = Pull(100f)
        pinch.down(0f, 0f, true)
        pinch.overscrolled(0, true)
        pinch.cancel()
        assertFalse(pinch.up(0f, 200f))
    }

    @Test fun thePullIsCountedFromWhereThePageRanOut() {
        val p = Pull(100f)
        p.down(0f, 0f, true)
        assertEquals(0f, p.move(0f, 300f)) // a list in the page scrolls
        p.overscrolled(0, true)
        assertEquals(0.5f, p.move(0f, 350f))
        assertFalse(p.up(0f, 350f))
        p.down(0f, 0f, true)
        p.overscrolled(0, true)
        assertEquals(1.2f, p.move(0f, 120f))
        assertEquals(0f, p.move(0f, -10f)) // back up again
    }

    @Test fun anotherAppOpensUnaskedOnlyForATapOnAPlainLink() {
        assertTrue(opensUnasked("allow", tapped = true, namesComponent = false))
        assertFalse(opensUnasked("ask", tapped = true, namesComponent = false))
        assertFalse(opensUnasked("allow", tapped = false, namesComponent = false))
        assertFalse(opensUnasked("allow", tapped = true, namesComponent = true))
    }

    @Test fun `a robot check is known by its header`() {
        assertTrue(isRobotCheck(mapOf("Server" to "cloudflare", "Cf-Mitigated" to "challenge")))
        assertFalse(isRobotCheck(mapOf("Server" to "cloudflare")))
        assertFalse(isRobotCheck(emptyMap()))
    }

    @Test fun `client hints say the same as the user agent`() {
        fun brand(name: String) = UserAgentMetadata.BrandVersion.Builder().setBrand(name).setMajorVersion("159").setFullVersion("159.0.1.2").build()
        val own = UserAgentMetadata.Builder().setBrandVersionList(listOf(brand("Android WebView"), brand("Chromium")))
            .setFullVersion("159.0.1.2").setPlatform("Android").setPlatformVersion("17.0.0").setModel("Phone").setMobile(true).build()

        val phone = hintsFor("Mozilla/5.0 (Linux; Android 17; Phone) Chrome/159.0.1.2 Mobile Safari/537.36", own)
        assertEquals(listOf("Chromium"), phone.brandVersionList.map { it.brand })
        assertEquals("159.0.1.2", phone.brandVersionList.single().fullVersion)
        assertEquals(listOf("Android", "17.0.0", "Phone", true), listOf(phone.platform, phone.platformVersion, phone.model, phone.isMobile))

        val computer = hintsFor("Mozilla/5.0 (X11; Linux x86_64) Chrome/159.0.0.0 Safari/537.36", own, formFactors = false) // needs a real WebView
        assertEquals(listOf("Linux", "", false), listOf(computer.platform, computer.model, computer.isMobile))
        assertEquals(listOf("x86", 64), listOf(computer.architecture, computer.bitness))
    }
}
