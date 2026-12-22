package com.grs.trawl.system

import android.app.Notification
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.MainActivity
import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.DownloadEngine
import com.grs.trawl.engine.Live
import com.grs.trawl.torrent.TorrentStates
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel as Wake
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Keeps the process alive while downloads need it, and says what happens in notifications. One loop looks at the
 * engine's rows after every change and makes the jobs, the service, the locks and the notifications match them.
 * Nothing here needs Flutter.
 *
 * The engine starts held (see [Graph]): downloads run only once something here can keep them running, so a process
 * started for a restart notice or a time change downloads nothing by itself.
 */
object Hosting {
    private const val JOB_BASE = 1_000_000_000
    private const val MAX_JOBS = 100
    private const val GATHER_MS = 150L
    private const val DAY_MS = 86_400_000L
    private const val PROGRESS_MS = 1000L

    private lateinit var app: Context
    lateinit var notifier: Notifier
        private set
    private val wake = Wake<Unit>(Wake.CONFLATED)

    @Volatile private var core: Core? = null
    @Volatile private var service: TransferService? = null
    /** A running job per download id, so it can be finished. */
    private val running = ConcurrentHashMap<Long, Pair<TransferJob, JobParameters>>()
    private val scheduled = ConcurrentHashMap<Long, Policy.JobNet>()
    @Volatile private var jobsRefused = false
    /** The loop releases the engine itself, so a host that has just appeared is never judged while it is still held. */
    @Volatile private var releaseAsked = false
    private var serviceAt = 0L
    private const val GRACE_MS = 3000L

    private val live = ConcurrentHashMap<Long, Live>()
    @Volatile private var lastByteAt = 0L
    private val pausedHere: MutableSet<Long> = ConcurrentHashMap.newKeySet()

    private val states = HashMap<Long, State>()
    private var primed = false
    private val finished = ConcurrentHashMap<Long, Download>()
    /** Finished and taken off the list by `dl.removeWhenDone`: their notification stays. */
    private val leftList = HashSet<Long>()
    private var batchFiles = 0
    /** A download finished or failed since the last time nothing was downloading. */
    private var ended = false
    private var batchBytes = 0L
    private var progressAt = 0L
    private var shown = emptySet<Int>()
    private var shownPaused = emptySet<Int>()
    private var groupNotices = HashMap<String, Notice>()

    private lateinit var cpuLock: PowerManager.WakeLock
    private lateinit var wifiLock: WifiManager.WifiLock
    private lateinit var data: DataUse

    /** Call from `Application.onCreate`, after `Graph.start`. */
    fun start(context: Context) {
        app = context.applicationContext
        notifier = Notifier(app)
        Graph.scope.launch(Dispatchers.Default) {
            val c = Graph.core()
            data = DataUse(app)
            cpuLock = app.getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "trawl:transfer").apply { setReferenceCounted(false) }
            @Suppress("DEPRECATION") // The low-latency mode only works with the app on screen.
            wifiLock = app.getSystemService(WifiManager::class.java)
                .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "trawl:transfer").apply { setReferenceCounted(false) }
            adopt()
            core = c
            Incoming.claimLinks(app, c.settings)
            launch { c.settings.changes.filter { it.startsWith("au.handle") }.collect { Incoming.claimLinks(app, c.settings) } }
            // `dl.cleanupDays`: at start and once a day. A torrent that is sharing stays.
            launch {
                while (true) {
                    val sharing = c.db.torrents().sharing().map { it.downloadId }.toSet()
                    c.engine.cleanUp { it.id in sharing || TorrentStates.isSharing(it) }
                    delay(DAY_MS)
                }
            }
            launch {
                // `dl.removeWhenDone`: the row is gone before the loop looks, so it is kept here for its notification.
                val changed = c.engine.rowsChanged.map {
                    if (it.state == State.COMPLETED && c.settings.bool("dl.removeWhenDone")) finished[it.id] = it
                }
                merge(changed, c.engine.rowsRemoved.map { }, c.settings.changes.map { }, c.conditions.state.map { }).collect { poke() }
            }
            launch {
                c.engine.live.collect {
                    val old = live.put(it.id, it)
                    if (it.speed > 0 || (old != null && it.doneBytes > old.doneBytes)) lastByteAt = SystemClock.elapsedRealtime()
                    poke()
                }
            }
            while (true) {
                // Looks again by itself only while there is something to let go of.
                if (cpuLock.isHeld || wifiLock.isHeld) withTimeoutOrNull(Policy.IDLE_MS) { wake.receive() } else wake.receive()
                delay(GATHER_MS)
                // A fault in a notification must not take the downloads down with the process.
                try {
                    reconcile(c)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w("Trawl", "Hosting: ${e.javaClass.simpleName}")
                }
            }
        }
    }

    private lateinit var prefs: SharedPreferences
    private const val PAUSED_IDS = "paused"

    /** Notifications outlive the process: what an earlier one put up is still ours to take down. */
    private fun adopt() {
        prefs = app.getSharedPreferences("notices", Context.MODE_PRIVATE)
        pausedHere += prefs.getStringSet(PAUSED_IDS, emptySet()).orEmpty().mapNotNull { it.toLongOrNull() }
        val up = notifier.manager.activeNotifications
        shownPaused = up.filter { it.tag == "paused" }.map { it.id }.toSet()
        for (n in up) if (n.tag == "battery" || n.tag == "space") groupNotices[n.tag] = Notice(Channel.WAITING, "")
    }

    /** A torrent is sharing: the locks stay while bytes move. */
    fun bytesMoved() {
        lastByteAt = SystemClock.elapsedRealtime()
    }

    fun poke() {
        wake.trySend(Unit)
    }

    /** Lets downloads run: the app is on screen, a job or service is up, or the person tapped Continue. */
    fun resume() {
        jobsRefused = false
        releaseAsked = true
        notifier.manager.cancel("held", 0)
        notifier.manager.cancel("restart", 0)
        poke()
    }

    /** For widgets, tiles and shortcuts: lets downloads run, then carries out a command. */
    fun command(block: suspend (DownloadEngine) -> Unit) {
        Graph.scope.launch {
            val engine = Graph.core().engine
            resume()
            block(engine)
            poke()
        }
    }

    /** Android refused or ended the background work. Downloads go back to waiting with their progress. */
    fun hold(error: String) {
        releaseAsked = false
        core?.engine?.hold()
        notifier.manager.notify("held", 0, notifier.build(Notices.held(error), core?.settings))
        poke()
    }

    fun pausedFromNotification(ids: Collection<Long>) {
        pausedHere += ids
        poke()
    }

    fun forgetPaused(ids: Collection<Long>? = null) {
        if (ids == null) pausedHere.clear() else pausedHere -= ids.toSet()
        poke()
    }

    // ── hosts ───────────────────────────────────────────────────────────────

    /** What a job or service shows before the loop has drawn the real thing. */
    fun placeholder(): Notification =
        notifier.build(Notice(Channel.PROGRESS, "Downloading"), core?.settings, ongoing = true)

    fun jobStarted(job: TransferJob, params: JobParameters) {
        val id = (params.jobId - JOB_BASE).toLong()
        running[id] = job to params
        val each = core?.settings?.string("nt.style") == "each"
        job.setNotification(params, if (each) Notifier.perDownload(id) else Notifier.SUMMARY, placeholder(), JobService.JOB_END_NOTIFICATION_POLICY_REMOVE)
        progressAt = 0
        resume()
    }

    /** True asks for the job again. */
    fun jobStopped(params: JobParameters): Boolean {
        val id = (params.jobId - JOB_BASE).toLong()
        running.remove(id)
        if (params.stopReason == JobParameters.STOP_REASON_USER) {
            command { it.pause(id) }
            TorrentStates.onStop(id)
            return false
        }
        val again = core?.engine?.row(id)?.let(Policy::keeps) != false
        if (!again) scheduled.remove(id)
        return again
    }

    fun serviceStarted(s: TransferService) {
        service = s
        serviceAt = SystemClock.elapsedRealtime()
        progressAt = 0
        resume()
    }

    fun serviceGone(s: TransferService) {
        if (service === s) service = null
    }

    fun startService(): Boolean = try {
        app.startForegroundService(Intent(app, TransferService::class.java))
        true
    } catch (e: Exception) {
        // ForegroundServiceStartNotAllowedException, from the background on Android 12+.
        false
    }

    private var serviceAsked = false

    private fun host(c: Core, rows: List<Download>) {
        val engine = c.engine
        val js = app.getSystemService(JobScheduler::class.java)
        val jobs = Policy.useJobs(android.os.Build.VERSION.SDK_INT, jobsRefused)
        // A waiting row gets its job too: the job's network rule is what brings the process back.
        val wanted = if (engine.isHeld) emptyList() else rows.filter(Policy::keeps)

        // Jobs for rows that are done, paused or gone.
        val keep = if (engine.isHeld) emptySet() else rows.filter(Policy::keeps).map { it.id }.toSet()
        for (id in scheduled.keys + running.keys) if (id !in keep) {
            running.remove(id)?.let { (job, params) -> job.jobFinished(params, false) } ?: js.cancel(JOB_BASE + id.toInt())
            scheduled.remove(id)
        }

        if (jobs) for (d in wanted.take(MAX_JOBS)) {
            val net = Policy.jobNet(d, c.settings)
            if (scheduled[d.id] == net) continue
            // Left by an earlier process: asking again from the background would stop it or be refused.
            if (scheduled[d.id] == null && js.getPendingJob(JOB_BASE + d.id.toInt()) != null) {
                scheduled[d.id] = net
                continue
            }
            if (schedule(js, d, net)) scheduled[d.id] = net else { jobsRefused = true; break }
        }

        val viaService = wanted.isNotEmpty() && !Policy.useJobs(android.os.Build.VERSION.SDK_INT, jobsRefused)
        val keepService = service != null && !engine.isHeld && rows.any(Policy::keeps) && (scheduled.isEmpty() || viaService)
        if (viaService && service == null && !serviceAsked) {
            serviceAsked = true
            // Refused and nothing else holds the process: stop cleanly rather than be killed half way.
            if (!startService() && running.isEmpty() && rows.any(Policy::wants)) hold("E-46")
        }
        if (service != null) serviceAsked = false
        if (!viaService && !keepService) {
            serviceAsked = false
            // A service just started for a schedule stays until the engine has had the time to begin.
            val early = serviceAt + GRACE_MS - SystemClock.elapsedRealtime()
            if (early > 0 && !engine.isHeld) Graph.scope.launch { delay(early); poke() }
            else service?.let { it.end(); service = null }
        }
    }

    private fun schedule(js: JobScheduler, d: Download, net: Policy.JobNet): Boolean = try {
        val request = NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (net.unmetered) request.addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        if (net.notRoaming) request.addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)
        val left = if (d.totalSize > 0) (d.totalSize - d.downloadedBytes).coerceAtLeast(0) else JobInfo.NETWORK_BYTES_UNKNOWN.toLong()
        val job = JobInfo.Builder(JOB_BASE + d.id.toInt(), ComponentName(app, TransferJob::class.java))
            .setUserInitiated(true)
            .setRequiredNetwork(request.build())
            .setEstimatedNetworkBytes(left, JobInfo.NETWORK_BYTES_UNKNOWN.toLong())
            .build()
        js.schedule(job) == JobScheduler.RESULT_SUCCESS
    } catch (e: RuntimeException) {
        false // Not visible any more, or the system's job limit.
    }

    // ── the loop ────────────────────────────────────────────────────────────

    private suspend fun reconcile(c: Core) {
        if (releaseAsked) {
            releaseAsked = false
            c.engine.release()
        }
        val rows = c.engine.snapshot()
        val byId = rows.associateBy { it.id }
        live.keys.retainAll { byId[it]?.state?.holdsSlot == true }
        results(c, rows, byId)
        dataLimit(c, rows)
        locks(c, rows)
        Schedules.arm(app, c)
        // Before the hosts go: a process swiped from recents is killed as soon as the last one ends.
        paused(rows, c.settings.string("nt.style") == "each", c.settings)
        c.engine.drain()
        withContext(Dispatchers.Main) { host(c, rows) }
        progress(c, rows)
    }

    private fun results(c: Core, rows: List<Download>, byId: Map<Long, Download>) {
        val s = c.settings
        val manager = notifier.manager
        val gone = finished.keys.toList().mapNotNull { finished.remove(it) }.filter { !TorrentStates.isSharing(it) }
        leftList += gone.map { it.id }
        for (d in rows + gone.filter { it.id !in byId }) {
            val before = states.put(d.id, d.state)
            if (before == d.state) continue
            // A row an earlier process told about and that has since moved on.
            if (before != null || d.state.isActive && d.state != State.NEEDS_ACTION) manager.cancel("result", d.id.toInt())
            if (before == null && !primed) continue
            val notice = Notices.result(d, s)
            // A full disk has one notice for all of its downloads, below.
            if (notice != null && !(d.state == State.NEEDS_ACTION && d.subState == "STORAGE_FULL")) {
                manager.notify("result", d.id.toInt(), notifier.build(notice, s, d))
            }
            if (d.state == State.COMPLETED || d.state == State.FAILED) ended = true
            if (d.state == State.COMPLETED) {
                batchFiles++
                batchBytes += d.totalSize.coerceAtLeast(0)
            }
        }
        primed = true
        for (id in states.keys - byId.keys) {
            states.remove(id)
            if (id !in leftList) manager.cancel("result", id.toInt())
        }
        group("battery", Notices.battery(rows, s), s)
        group("space", Notices.noSpace(rows, s), s)
        if (rows.none(Policy::downloading) && rows.none { it.state == State.WAITING_NETWORK }) {
            Notices.allDone(batchFiles, batchBytes, s)?.let { manager.notify("done", 0, notifier.build(it, s)) }
            batchFiles = 0
            batchBytes = 0
            if (ended && Policy.closes(rows, s, MainActivity.onScreen)) MainActivity.close()
            ended = false
        }
    }

    private fun group(tag: String, notice: Notice?, s: com.grs.trawl.engine.Settings) {
        if (groupNotices[tag] == notice) return
        if (notice == null) {
            groupNotices.remove(tag)
            notifier.manager.cancel(tag, 0)
        } else {
            groupNotices[tag] = notice
            notifier.manager.notify(tag, 0, notifier.build(notice, s))
        }
    }

    private var midnight: kotlinx.coroutines.Job? = null

    private fun dataLimit(c: Core, rows: List<Download>) {
        val done = rows.filter { it.state.holdsSlot }.associate { it.id to (live[it.id]?.doneBytes ?: it.downloadedBytes) }
        val reached = data.reached(done, !c.conditions.state.value.unmetered, c.settings)
        c.conditions.setDataLimitReached(reached)
        // ponytail: only while the process lives; after a kill the next start looks again.
        if (reached && midnight?.isActive != true) midnight = Graph.scope.launch {
            val at = LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
            delay(at - System.currentTimeMillis() + 1000)
            poke()
        }
    }

    private fun locks(c: Core, rows: List<Download>) {
        val l = Policy.locks(rows, lastByteAt, SystemClock.elapsedRealtime(), c.settings.bool("bg.keepAwake"))
        // The timeout is a backstop; the loop releases sooner.
        if (l.cpu) cpuLock.acquire(10 * 60_000L) else if (cpuLock.isHeld) cpuLock.release()
        if (l.wifi) wifiLock.acquire() else if (wifiLock.isHeld) wifiLock.release()
    }

    /** At most once a second. */
    private fun progress(c: Core, rows: List<Download>) {
        val now = SystemClock.elapsedRealtime()
        val wait = progressAt + PROGRESS_MS - now
        if (wait > 0) {
            Graph.scope.launch { delay(wait); poke() }.also { pending?.cancel(); pending = it }
            return
        }
        val s = c.settings
        val manager = notifier.manager
        val each = s.string("nt.style") == "each"
        val active = !c.engine.isHeld && rows.any(Policy::keeps) && (service != null || running.isNotEmpty())
        val next = HashMap<Int, Notification>()
        if (active) {
            val screenOff = s.bool("nt.hideWhenScreenOff") && !app.getSystemService(PowerManager::class.java).isInteractive
            val children = if (each) rows.filter { it.state.holdsSlot || TorrentStates.isSharing(it) || it.id in running.keys } else emptyList()
            // With one each, the service still needs a notification of its own; jobs carry the children.
            if (!each || service != null || screenOff) next[Notifier.SUMMARY] = notifier.build(Notices.summary(rows, live, s), s, ongoing = true)
            for (d in children) {
                if (screenOff && service != null) continue
                next[Notifier.perDownload(d.id)] = notifier.build(Notices.progress(d, live[d.id], s), s, ongoing = true)
            }
        }
        service?.let { it.show(next[Notifier.SUMMARY] ?: placeholder()) }
        for ((id, n) in next) if (service == null || id != Notifier.SUMMARY) manager.notify(id, n)
        for (id in shown - next.keys) manager.cancel(id)
        if (!active && service == null && running.isEmpty()) {
            manager.cancel(Notifier.SUMMARY)
            for (id in states.keys) manager.cancel(Notifier.perDownload(id))
        }
        if (next.keys != shown || next.isNotEmpty()) progressAt = now
        shown = next.keys.toSet()
    }

    private var pending: kotlinx.coroutines.Job? = null

    private fun paused(rows: List<Download>, each: Boolean, s: com.grs.trawl.engine.Settings) {
        pausedHere.retainAll { id -> rows.any { it.id == id && it.state.isActive } }
        val ids = pausedHere.map { it.toString() }.toSet()
        if (ids != prefs.getStringSet(PAUSED_IDS, emptySet())) prefs.edit().putStringSet(PAUSED_IDS, ids).apply()
        val paused = rows.filter { it.id in pausedHere && it.state == State.PAUSED }
        // One summary for all of them waits until nothing runs; while something does, its own summary is there.
        val show = if (!each && rows.any(Policy::wants)) emptyList() else paused
        val next = Notices.paused(show, each, s).associateBy { n -> n.id?.let(Notifier::perDownload) ?: 0 }
        for ((id, n) in next) notifier.manager.notify("paused", id, notifier.build(n, s))
        for (id in shownPaused - next.keys) notifier.manager.cancel("paused", id)
        shownPaused = next.keys.toSet()
    }
}
