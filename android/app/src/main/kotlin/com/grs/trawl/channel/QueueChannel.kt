package com.grs.trawl.channel

import android.content.Context
import com.grs.trawl.Core
import com.grs.trawl.data.State
import com.grs.trawl.engine.Schedule
import java.time.ZonedDateTime
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class QueueChannel(private val context: Context, private val core: suspend () -> Core) : QueueApi {
    override suspend fun schedule(): ScheduleState = withContext(Dispatchers.IO) {
        val s = core().settings
        val enabled = s.bool("q.schedule.enabled")
        ScheduleState(
            enabled = enabled, exactAllowed = exactAllowed(context), batteryUnrestricted = batteryUnrestricted(context),
            nextStart = if (enabled) {
                nextOpening(ZonedDateTime.now(), s.int("q.schedule.start"), s.int("q.schedule.stop"), Schedule.days(s.list("q.schedule.days")))
            } else null,
        )
    }

    override suspend fun whyNotRunning(): List<BlockReason> = withContext(Dispatchers.IO) {
        val c = core()
        val rows = c.engine.snapshot()
        val waits = rows.mapNotNull { Rows.row(it, null, null).waitReason }
        fun reason(id: String, count: Int, ok: Boolean = count == 0) = BlockReason(id, ok, count.toLong())
        val battery = waits.count { it == "battery" || it == "saver" || it == "charging" }
        val late = c.settings.bool("q.schedule.enabled") && !exactAllowed(context) && !batteryUnrestricted(context)
        listOf(
            reason("offline", waits.count { it == "offline" }, c.conditions.state.value.online),
            reason("wifiOnly", waits.count { it == "wifi" }),
            reason("battery", battery, battery == 0 && batteryUnrestricted(context)),
            reason("exactAlarm", 0, !late),
            reason("notifications", 0, notificationsOn(context)),
            reason("space", rows.count { it.state == State.NEEDS_ACTION && it.subState == "STORAGE_FULL" }),
            reason("dataLimit", waits.count { it == "dataLimit" }),
            reason("paused", rows.count { it.state == State.PAUSED }),
            reason("slots", rows.count { it.state == State.WAITING_SLOT }),
        )
    }

    companion object {
        /** When the schedule window next opens, epoch ms. */
        fun nextOpening(now: ZonedDateTime, start: Int, stop: Int, days: Set<Int>): Long? {
            var t = Schedule.nextChange(now, start, stop, days)
            repeat(16) {
                val at = t ?: return null
                if (Schedule.isOpen(at, start, stop, days)) return at.toInstant().toEpochMilli()
                t = Schedule.nextChange(at, start, stop, days)
            }
            return null
        }
    }
}
