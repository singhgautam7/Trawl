package com.grs.trawl.system

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.engine.TestSettings
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class DataUseTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test fun `only metered bytes count, and the day starts over`() {
        val s = TestSettings().also { it.set("net.dataLimit.enabled", true) }
        val use = DataUse(context)
        assertFalse(use.reached(mapOf(1L to 0L), true, s, today = 1))
        assertFalse(use.reached(mapOf(1L to 5000L), false, s, today = 1))
        assertFalse(use.reached(mapOf(1L to 5999L), true, s, today = 1))
        assertTrue(use.reached(mapOf(1L to 6000L), true, s, today = 1))
        assertTrue("kept after a restart", DataUse(context).reached(emptyMap(), true, s, today = 1))
        assertFalse(use.reached(emptyMap(), true, s, today = 2))
    }
}
