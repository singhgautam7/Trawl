package com.grs.trawl.files

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FolderIdTest {
    @Test fun `a media folder has a Files app id, others have none`() {
        assertEquals("primary:Download/Trawl/Videos", mediaDocumentId("media:Download/Trawl/Videos"))
        assertEquals("primary:Download/Trawl", mediaDocumentId("media:Download/Trawl/"))
        assertNull(mediaDocumentId("content://com.android.externalstorage.documents/tree/primary%3AMovies"))
        assertNull(mediaDocumentId("/tmp/x"))
    }
}
