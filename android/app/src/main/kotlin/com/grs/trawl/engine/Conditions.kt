package com.grs.trawl.engine

import com.grs.trawl.data.Download

/** What the phone is doing. The system package fills it from ConnectivityManager and the battery; the engine only reads it. */
data class Conditions(
    val online: Boolean = true,
    val validated: Boolean = true,
    val unmetered: Boolean = true,
    val roaming: Boolean = false,
    val batteryPercent: Int = 100,
    val charging: Boolean = false,
    val powerSave: Boolean = false,
    /** `net.dataLimit.*` reached, worked out by whoever counts the data. */
    val dataLimitReached: Boolean = false,
    /** Changes when the default network changes (Wi-Fi to mobile), so running downloads can reconnect (R-NET-1). */
    val networkId: Long = 0,
)

/** Why a download may not run now. [reason] is a wait reason (OFFLINE, NOT_VALIDATED, WIFI_ONLY, ROAMING, POLICY) or ASK_MOBILE. */
data class Block(val reason: String, val why: String? = null)

object Constraints {
    const val DUPLICATE = "dup="

    /** `fs.duplicate`, or what the person chose for this download. */
    fun duplicate(d: Download, s: Settings): String =
        overrides(d).firstOrNull { it.startsWith(DUPLICATE) }?.removePrefix(DUPLICATE) ?: s.string("fs.duplicate")

    /** The override "Start now" leaves: the schedule window no longer holds this download. */
    const val NOW = "now"

    fun without(d: Download, token: String): String? = (overrides(d) - token).joinToString(",").ifEmpty { null }

    fun overrides(d: Download): Set<String> = d.overrides?.split(',')?.filter { it.isNotBlank() }?.toSet() ?: emptySet()

    /** R-Q-2, before a slot is taken. [windowOpen] is false while a schedule keeps this download waiting. */
    fun check(d: Download, c: Conditions, s: Settings): Block? {
        val o = overrides(d)
        if (!c.online) return Block("OFFLINE")
        if (!c.validated) return Block("NOT_VALIDATED")
        val wifiOnly = d.wifiOnly ?: s.bool("net.wifiOnly")
        if (("mobileData" !in o) && !c.unmetered) {
            if (wifiOnly || (d.scheduled && s.bool("q.schedule.enabled") && s.bool("q.schedule.wifiOnly"))) return Block("WIFI_ONLY")
            if (c.roaming && !s.bool("net.roaming")) return Block("ROAMING")
        }
        if ("battery" !in o) {
            val stop = s.int("bg.batteryStop")
            if (stop > 0 && c.batteryPercent < stop && !c.charging) return Block("POLICY", "battery")
            if (s.bool("bg.saverPause") && c.powerSave) return Block("POLICY", "saver")
            if (s.bool("bg.chargingOnly") && !c.charging) return Block("POLICY", "charging")
        }
        if (s.bool("net.dataLimit.enabled") && c.dataLimitReached && !c.unmetered) return Block("POLICY", "dataLimit")
        return null
    }

    /** E-47: a big file on a metered network asks first. Needs the size, so it is asked again after the probe. */
    fun asksMobile(d: Download, c: Conditions, s: Settings): Boolean {
        val limit = s.long("net.mobileAsk")
        return limit > 0 && !c.unmetered && "mobileData" !in overrides(d) && d.totalSize >= limit
    }
}
