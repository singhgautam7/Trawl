package com.grs.trawl.engine

import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * `q.schedule.*` as pure functions. Times are minutes after midnight. [days] are ISO numbers, 1 Monday to 7 Sunday,
 * and name the day the window starts on. A stop at or before the start means the window ends the next day.
 */
object Schedule {
    private fun window(day: LocalDate, startMin: Int, stopMin: Int, zone: ZoneId): Pair<ZonedDateTime, ZonedDateTime> {
        val s = day.atStartOfDay(zone).plusMinutes(startMin.toLong())
        val e = day.atStartOfDay(zone).plusDays(if (stopMin > startMin) 0 else 1).plusMinutes(stopMin.toLong())
        return s to e
    }

    fun isOpen(at: ZonedDateTime, startMin: Int, stopMin: Int, days: Set<Int>): Boolean =
        (0L..1L).any { back ->
            val d = at.toLocalDate().minusDays(back)
            d.dayOfWeek.value in days && window(d, startMin, stopMin, at.zone).let { (s, e) -> !at.isBefore(s) && at.isBefore(e) }
        }

    /** The next moment the window opens or closes after [at], or null when no day is allowed. */
    fun nextChange(at: ZonedDateTime, startMin: Int, stopMin: Int, days: Set<Int>): ZonedDateTime? =
        (-1L..8L).map { at.toLocalDate().plusDays(it) }
            .filter { it.dayOfWeek.value in days }
            .flatMap { window(it, startMin, stopMin, at.zone).toList() }
            .filter { it.isAfter(at) }
            .minOrNull()

    fun days(raw: List<String>): Set<Int> = raw.mapNotNull { it.toIntOrNull() }.filter { it in 1..7 }.toSet()
}
