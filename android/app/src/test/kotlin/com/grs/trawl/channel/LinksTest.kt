package com.grs.trawl.channel

import org.junit.Assert.assertEquals
import org.junit.Test

class LinksTest {
    @Test fun findsLinksAndWritesOutPatterns() {
        assertEquals(listOf("https://a.org/x.zip", "http://b.org/y"), Links.parse("Get https://a.org/x.zip, and (http://b.org/y). Also https://a.org/x.zip"))
        assertEquals(
            listOf("http://a.org/f08.zip", "http://a.org/f09.zip", "http://a.org/f10.zip"),
            Links.parse("http://a.org/f[08-10].zip"),
        )
        assertEquals(emptyList<String>(), Links.parse("no links here"))
    }
}
