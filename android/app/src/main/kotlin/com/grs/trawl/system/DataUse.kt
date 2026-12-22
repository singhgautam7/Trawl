package com.grs.trawl.system

import android.content.Context
import android.net.TrafficStats
import com.grs.trawl.engine.Settings
import java.time.LocalDate

/** `net.dataLimit.*`: bytes on metered networks since midnight, Trawl's own or the whole phone's mobile data. */
class DataUse(context: Context) {
    private val prefs = context.getSharedPreferences("data_use", Context.MODE_PRIVATE)
    private val seen = HashMap<Long, Long>()

    private fun phone(): Long = TrafficStats.getMobileRxBytes().coerceAtLeast(0) + TrafficStats.getMobileTxBytes().coerceAtLeast(0)

    /** [done] is bytes per running download. Returns true once today's limit is used up. */
    fun reached(done: Map<Long, Long>, metered: Boolean, s: Settings, today: Long = LocalDate.now().toEpochDay()): Boolean {
        var mine = prefs.getLong("bytes", 0)
        var base = prefs.getLong("base", -1)
        if (prefs.getLong("day", -1) != today) {
            mine = 0
            base = -1
        }
        var added = 0L
        for ((id, bytes) in done) seen.put(id, bytes)?.let { added += (bytes - it).coerceAtLeast(0) }
        seen.keys.retainAll(done.keys)
        if (metered) mine += added
        val now = phone()
        // Counters start over at a reboot.
        if (base < 0 || base > now) base = now
        prefs.edit().putLong("day", today).putLong("bytes", mine).putLong("base", base).apply()
        if (!s.bool("net.dataLimit.enabled")) return false
        val used = if (s.string("net.dataLimit.scope") == "device") now - base else mine
        return used >= s.long("net.dataLimit.amount")
    }
}
