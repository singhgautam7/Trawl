package com.grs.trawl.system

import android.app.usage.NetworkStatsManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.TrafficStats
import com.grs.trawl.engine.Settings
import java.time.LocalDate
import java.time.ZoneId

/** `net.dataLimit.*`: bytes on metered networks since midnight, Trawl's own or the whole phone's mobile data. */
class DataUse(
    context: Context,
    /** All mobile data since [day] began, by Android's own count. Null without usage access. */
    private val counted: (day: Long) -> Long? = { androidCount(context, it) },
) {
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
        // Without usage access, only what passed since Trawl first looked today is known.
        val used = if (s.string("net.dataLimit.scope") == "device") counted(today) ?: (now - base) else mine
        return used >= s.long("net.dataLimit.amount")
    }

    private companion object {
        fun androidCount(context: Context, day: Long): Long? = runCatching {
            val from = LocalDate.ofEpochDay(day).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
            val b = context.getSystemService(NetworkStatsManager::class.java)
                .querySummaryForDevice(ConnectivityManager.TYPE_MOBILE, null, from, System.currentTimeMillis())
            b.rxBytes + b.txBytes
        }.getOrNull()
    }
}
