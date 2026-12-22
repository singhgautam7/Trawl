package com.grs.trawl.browser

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

    @Test fun anotherAppOpensUnaskedOnlyForATapOnAPlainLink() {
        assertTrue(opensUnasked("allow", tapped = true, namesComponent = false))
        assertFalse(opensUnasked("ask", tapped = true, namesComponent = false))
        assertFalse(opensUnasked("allow", tapped = false, namesComponent = false))
        assertFalse(opensUnasked("allow", tapped = true, namesComponent = true))
    }
}
