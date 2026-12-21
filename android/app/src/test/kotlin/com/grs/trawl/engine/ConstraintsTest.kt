package com.grs.trawl.engine

import org.junit.Assert.*
import org.junit.Test

/** R-Q-2 */
class ConstraintsTest {
    private val s = TestSettings()
    private val d = newDownload("http://x/a")

    @Test fun `all clear`() = assertNull(Constraints.check(d, Conditions(), s))
    @Test fun `offline and not validated`() {
        assertEquals("OFFLINE", Constraints.check(d, Conditions(online = false), s)?.reason)
        assertEquals("NOT_VALIDATED", Constraints.check(d, Conditions(validated = false), s)?.reason)
    }
    @Test fun `wifi only per setting and per download, and the one-time override`() {
        val metered = Conditions(unmetered = false)
        assertNull(Constraints.check(d, metered, s))
        s.set("net.wifiOnly", true)
        assertEquals("WIFI_ONLY", Constraints.check(d, metered, s)?.reason)
        assertNull(Constraints.check(d.copy(wifiOnly = false), metered, s))
        assertNull(Constraints.check(d.copy(overrides = "mobileData"), metered, s))
    }
    @Test fun `roaming`() = assertEquals("ROAMING", Constraints.check(d, Conditions(unmetered = false, roaming = true), s)?.reason)
    @Test fun `battery, saver, charging and data limit are policy waits`() {
        s.set("bg.batteryStop", 20)
        assertEquals("battery", Constraints.check(d, Conditions(batteryPercent = 10), s)?.why)
        assertNull(Constraints.check(d, Conditions(batteryPercent = 10, charging = true), s))
        assertNull(Constraints.check(d.copy(overrides = "battery"), Conditions(batteryPercent = 10), s))
        s.set("bg.saverPause", true)
        assertEquals("saver", Constraints.check(d, Conditions(powerSave = true), s)?.why)
        s.set("bg.chargingOnly", true)
        assertEquals("charging", Constraints.check(d, Conditions(), s)?.why)
        s.set("net.dataLimit.enabled", true)
        assertEquals("dataLimit", Constraints.check(d, Conditions(charging = true, unmetered = false, dataLimitReached = true), TestSettings().also { it.set("net.dataLimit.enabled", true) })?.why)
    }
    @Test fun `ask before a big file on mobile data`() {
        s.set("net.mobileAsk", 50_000_000)
        val big = d.copy(totalSize = 80_000_000)
        assertTrue(Constraints.asksMobile(big, Conditions(unmetered = false), s))
        assertFalse(Constraints.asksMobile(big, Conditions(), s))
        assertFalse(Constraints.asksMobile(big.copy(overrides = "mobileData"), Conditions(unmetered = false), s))
        assertFalse(Constraints.asksMobile(d.copy(totalSize = 10), Conditions(unmetered = false), s))
    }
}
