package com.grs.trawl.system

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.channel.QueueChannel
import com.grs.trawl.channel.batteryUnrestricted
import com.grs.trawl.channel.exactAllowed
import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.Schedule
import java.time.ZonedDateTime
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.launch

/** Wakes the app for the next scheduled start: a window opening, or one download's own start time. */
object Schedules {
    private const val WORK = "schedule"
    private var armed: Pair<Long, Policy.Path>? = null

    /** The next moment a waiting row may start, or null. */
    fun nextStart(rows: List<Download>, enabled: Boolean, start: Int, stop: Int, days: Set<Int>, onlyMarked: Boolean, now: ZonedDateTime): Long? {
        val waiting = rows.filter { it.state == State.SCHEDULED }
        val at = now.toInstant().toEpochMilli()
        val own = waiting.mapNotNull { it.startAt }.filter { it > at }.minOrNull()
        val held = enabled && rows.any { it.state.isActive && it.state != State.PAUSED && it.state != State.NEEDS_ACTION && (it.scheduled || !onlyMarked) }
        val window = if (held) QueueChannel.nextOpening(now, start, stop, days) else null
        return listOfNotNull(own, window).minOrNull()
    }

    @Synchronized
    fun arm(context: Context, core: Core, force: Boolean = false) {
        val s = core.settings
        val next = nextStart(
            core.engine.snapshot(), s.bool("q.schedule.enabled"), s.int("q.schedule.start"), s.int("q.schedule.stop"),
            Schedule.days(s.list("q.schedule.days")), s.bool("q.schedule.onlyMarked"), ZonedDateTime.now(),
        )
        val path = Policy.schedulePath(exactAllowed(context), s.bool("q.schedule.exact"), batteryUnrestricted(context))
        val want = next?.let { it to path }
        if (want == armed && !force) return
        val alarms = context.getSystemService(AlarmManager::class.java)
        val alarm = PendingIntent.getBroadcast(
            context, 0, Intent(context, AlarmReceiver::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // Nothing was ever armed by this process: leave WorkManager's stored request alone.
        if (want == null && armed == null) return
        armed = want
        val work = WorkManager.getInstance(context)
        when {
            want == null -> { alarms.cancel(alarm); work.cancelUniqueWork(WORK) }
            path == Policy.Path.ALARM -> {
                work.cancelUniqueWork(WORK)
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, want.first, alarm)
            }
            else -> {
                alarms.cancel(alarm)
                val delay = (want.first - System.currentTimeMillis()).coerceAtLeast(0)
                work.enqueueUniqueWork(
                    WORK, ExistingWorkPolicy.REPLACE,
                    OneTimeWorkRequestBuilder<ScheduleWorker>().setInitialDelay(delay, TimeUnit.MILLISECONDS).build(),
                )
            }
        }
    }

    /** The time has come. A service holds the process; a refusal leaves the rows Scheduled behind a "Tap to start". */
    fun fire() {
        if (!Hosting.startService()) Hosting.hold("E-46")
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Schedules.fire()
}

class ScheduleWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        // At once: the app's own start re-arms the work, which would cancel this run.
        Schedules.fire()
        return Result.success()
    }
}

/** Restart, a changed clock or an update: alarms are set again. Nothing downloads by itself after a restart. */
class SystemReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val done = goAsync()
        Graph.scope.launch {
            try {
                val core = Graph.core()
                Schedules.arm(context.applicationContext, core, force = true)
                val mode = core.settings.string("bg.resumeAfterReboot")
                if (action == Intent.ACTION_BOOT_COMPLETED && mode == "remind") {
                    val count = core.engine.snapshot().count { Policy.wants(it) || it.state == State.WAITING_NETWORK }
                    if (count > 0) Hosting.notifier.manager.notify("restart", 0, Hosting.notifier.build(Notices.restarted(count), core.settings))
                }
                // An update is allowed to start the service again, so what was running carries on.
                if (action == Intent.ACTION_MY_PACKAGE_REPLACED && core.engine.snapshot().any(Policy::wants)) Hosting.startService()
            } finally {
                done.finish()
            }
        }
    }
}
