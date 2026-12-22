package com.grs.trawl.browser

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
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
}
