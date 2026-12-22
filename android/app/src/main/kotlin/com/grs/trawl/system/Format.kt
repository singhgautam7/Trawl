package com.grs.trawl.system

import java.util.Locale

/** `lib/core/format/format.dart` for notifications: counted in 1024s, labelled KB, MB, GB. */
object Format {
    private val UNITS = arrayOf("B", "KB", "MB", "GB", "TB")

    private fun scaled(v: Double, speed: Boolean): String {
        var u = 0
        while (u < 4 && v / pow(u) >= 1023.5) u++
        val n = v / pow(u)
        val fine = u >= 3 || (speed && u == 2)
        val text = if (n >= if (fine) 99.95 else 9.95) Math.round(n).toString() else String.format(Locale.ROOT, "%.1f", n).removeSuffix(".0")
        return "$text ${UNITS[u]}"
    }

    private fun pow(u: Int) = (1L shl (10 * u)).toDouble()

    fun bytes(b: Long): String = if (b < 0) "Unknown" else scaled(b.toDouble(), false)

    fun speed(bytesPerSec: Long): String = scaled(bytesPerSec.coerceAtLeast(0).toDouble(), true) + "/s"

    fun timeLeft(sec: Long): String {
        if (sec < 0) return ""
        if (sec < 60) return "${sec.coerceAtLeast(1)} s left"
        val m = Math.round(sec / 60.0)
        fun two(a: Long, au: String, b: Long, bu: String) = if (b == 0L) "$a $au" else "$a $au $b $bu"
        return when {
            m < 60 -> "$m min"
            m < 1440 -> two(m / 60, "h", m % 60, "min")
            else -> Math.round(m / 60.0).let { h -> two(h / 24, "d", h % 24, "h") }
        } + " left"
    }
}
