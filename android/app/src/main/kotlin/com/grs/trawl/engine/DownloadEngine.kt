package com.grs.trawl.engine

import com.grs.trawl.channel.FixAction
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.Part
import com.grs.trawl.data.State
import com.grs.trawl.torrent.TorrentStates
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.ConcurrentHashMap
import kotlin.random.Random

/** Started when the first download runs and stopped when the last one ends. The system package turns it into a service or job. */
interface KeepAlive {
    fun started()
    fun stopped()

    object None : KeepAlive {
        override fun started() {}
        override fun stopped() {}
    }
}

/** What the person (or a link intent) asks to add. Everything but [url] has a default that follows the settings. */
class AddRequest(
    val url: String,
    val name: String? = null,
    val folderUri: String? = null,
    val kind: String = "other",
    val type: DownloadType = DownloadType.HTTP,
    val pageUrl: String? = null,
    val headers: List<Pair<String, String>> = emptyList(),
    /** (host, `a=b; c=d`) */
    val cookies: List<Pair<String, String>> = emptyList(),
    val userAgent: String? = null,
    val username: String? = null,
    val password: String? = null,
    val saveCredentialForHost: Boolean = false,
    val maxParts: Int? = null,
    val speedLimit: Long? = null,
    val wifiOnly: Boolean? = null,
    val priority: Int = PRIORITY_NORMAL,
    /** Starts at this time (epoch ms). */
    val startAt: Long? = null,
    /** Marked for the schedule window. */
    val scheduled: Boolean = false,
    val expectedHashType: String? = null,
    val expectedHash: String? = null,
    val autoStart: Boolean? = null,
    val allowHtml: Boolean = false,
    val allowBadCert: Boolean = false,
    val batchId: Long? = null,
    val mimeType: String? = null,
    /** The person's choice for this file when the name is taken: replace, number or skip. Null follows `fs.duplicate`. */
    val duplicate: String? = null,
)

const val PRIORITY_HIGH = 1
const val PRIORITY_NORMAL = 0
const val PRIORITY_LOW = -1

/** Row counts for the tabs and the notification. */
data class Counts(val running: Int, val waiting: Int, val paused: Int, val needsAction: Int, val failed: Int, val completed: Int)

/** A short message for the person, by catalogue id (05). */
class EngineMessage(val id: Long, val errorId: String, val args: Map<String, String> = emptyMap())

/**
 * The download engine (study 04 sections 1, 9 and 11). Process singleton with an injectable constructor.
 *
 * State lives in [rows] (memory) and is written through one writer coroutine, so writes reach the store in the order
 * they were made and the engine never holds a lock across a store call. [rowLock] makes each decision about a row one
 * step: whether it has a job ([jobs] changes only under it) and what its state becomes. The dispatcher is one coroutine woken by events
 * (a command, a condition change, a timer). Every running download is one job that calls a [Runner].
 *
 * Priority is an int: [PRIORITY_HIGH] 1, [PRIORITY_NORMAL] 0, [PRIORITY_LOW] -1. Order is priority, then `sortIndex`, then `queuedAt`.
 */
class DownloadEngine(
    private val store: EngineStore,
    private val files: FileStore,
    private val settings: Settings,
    private val scope: CoroutineScope,
    private val conditions: StateFlow<Conditions>,
    private val clients: HttpClients,
    private val namePicker: NamePicker,
    private val keepAlive: KeepAlive = KeepAlive.None,
    private val clock: () -> Long = System::currentTimeMillis,
    private val zone: () -> ZoneId = { ZoneId.systemDefault() },
    private val tuning: RunnerTuning = RunnerTuning(),
    /** Longer than the message with Undo stays up (7 s, `timed_snackbar.dart`): a shown Undo always works. */
    private val undoMs: Long = 8000,
    private val networkDebounceMs: Long = 2000,
    private val rng: Random = Random.Default,
    /** Where HLS and DASH plug in. Null means the HTTP runner. */
    private val runnerFor: (DownloadType) -> Runner? = { null },
) {
    private val gate = HostGate(store, settings, clock)
    private val http = HttpRunner(store, files, settings, clients, gate, Prober(namePicker, clock), clock, { conditions.value }, tuning = tuning, rng = rng)

    private val rows = ConcurrentHashMap<Long, Download>()
    private val rowLock = Any()
    private val jobs = ConcurrentHashMap<Long, RunningJob>()
    private val before = ConcurrentHashMap<Long, State>()

    private val writes = Channel<suspend () -> Unit>(Channel.UNLIMITED)
    private val wake = Channel<Unit>(Channel.CONFLATED)
    private val ready = CompletableDeferred<Unit>()

    // Big enough that a restore can't push out rows nobody has read yet.
    private val _changed = MutableSharedFlow<Download>(extraBufferCapacity = 1 shl 16, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    private val _removed = MutableSharedFlow<Long>(extraBufferCapacity = 1 shl 16, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    private val _live = MutableSharedFlow<Live>(extraBufferCapacity = 64, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    private val _messages = MutableSharedFlow<EngineMessage>(extraBufferCapacity = 64, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    private val _counts = MutableStateFlow(Counts(0, 0, 0, 0, 0, 0))

    /** A row was added or changed. */
    val rowsChanged: SharedFlow<Download> = _changed.asSharedFlow()
    val rowsRemoved: SharedFlow<Long> = _removed.asSharedFlow()
    /** About every 250 ms per running download. Never saved. */
    val live: SharedFlow<Live> = _live.asSharedFlow()
    val messages: SharedFlow<EngineMessage> = _messages.asSharedFlow()
    val counts: StateFlow<Counts> = _counts.asStateFlow()

    private val globalBucket = TokenBucket({ settings.long("dl.speedLimit") }, clock)
    private val buckets = ConcurrentHashMap<Long, TokenBucket>()

    private class RunningJob {
        lateinit var job: Job
        @Volatile var stop: Stop? = null
    }

    private enum class StopKind { PAUSE, CONSTRAINT, BUMP, SCHEDULE, NETWORK, REMOVE, HOLD }
    private class Stop(val kind: StopKind, val block: Block? = null)

    // ── start and recovery ───────────────────────────────────────────────────

    /** Recovers rows (R-REC-1), then runs the dispatcher. Returns at once; [awaitReady] tells when recovery is done. */
    fun start(): Job = scope.launch {
        launch { for (w in writes) runCatching { w() } }
        recover()
        launch { conditions.collect { onConditions(it) } }
        launch { settings.changes.collect { wake.trySend(Unit) } }
        ready.complete(Unit)
        loop()
    }

    suspend fun awaitReady() = ready.await()

    /** R-REC-1: running rows go back to the queue with their saved positions; nothing is truncated here. */
    suspend fun recover() {
        for (d in store.loadAll()) rows[d.id] = d
        // A kill during a move on finish can leave the source behind.
        runCatching { files.settleCopies(rows.values.mapNotNullTo(HashSet()) { it.fileUri }) }
        for (d in rows.values.toList()) {
            val n = when (d.state) {
                State.PROBING, State.DOWNLOADING, State.RETRYING -> d.copy(state = State.QUEUED, subState = null, recovered = true, retryAt = null)
                State.VERIFYING, State.MERGING -> d.copy(recovered = true)
                else -> null
            } ?: continue
            rows[d.id] = n
            persist(d.id)
        }
        // A paused row shows its finished ranges before anything runs.
        for (d in rows.values) if (d.type == DownloadType.HTTP && d.state == State.PAUSED) LiveParts.putSaved(d.id, d.totalSize, store.parts(d.id))
        publishAll()
        wake.trySend(Unit)
    }

    /** Waits until every write so far has reached the store. */
    suspend fun drain() = write { }

    private suspend fun <T> write(op: suspend () -> T): T {
        val r = CompletableDeferred<T>()
        writes.send { try { r.complete(op()) } catch (e: Throwable) { r.completeExceptionally(e) } }
        return r.await()
    }

    // ── rows ─────────────────────────────────────────────────────────────────

    fun row(id: Long): Download? = rows[id]
    fun snapshot(): List<Download> = rows.values.filter { it.state != State.REMOVED }.sortedBy { it.id }

    private fun mutateMem(id: Long, f: (Download) -> Download): Download? = synchronized(rowLock) {
        val cur = rows[id] ?: return null
        f(cur).also { rows[id] = it }
    }

    private fun persist(id: Long) {
        writes.trySend { rows[id]?.let { store.update(it) } }
    }

    private fun publish(d: Download) {
        _changed.tryEmit(d)
        _counts.value = computeCounts()
    }

    private fun publishAll() { rows.values.forEach { _changed.tryEmit(it) }; _counts.value = computeCounts() }

    private fun computeCounts(): Counts {
        val l = rows.values.filter { it.state != State.REMOVED }
        return Counts(
            running = l.count { it.state.holdsSlot }, paused = l.count { it.state == State.PAUSED },
            waiting = l.count { it.state in WAITING },
            needsAction = l.count { it.state == State.NEEDS_ACTION }, failed = l.count { it.state == State.FAILED },
            completed = l.count { it.state == State.COMPLETED },
        )
    }

    /** Changes a row in memory and writes it. Null when the row is gone. */
    suspend fun edit(id: Long, f: (Download) -> Download): Download? = change(id, f)

    private fun change(id: Long, f: (Download) -> Download): Download? {
        val n = mutateMem(id, f) ?: return null
        persist(id)
        publish(n)
        return n
    }

    /**
     * Null when the row is gone, has been removed (only [revive] brings it back), or is no longer in [from]:
     * something else decided first.
     */
    private fun transition(
        id: Long, to: State, sub: String? = null, args: Map<String, String>? = null, force: Boolean = false,
        from: State? = null, revive: Boolean = false, f: (Download) -> Download = { it },
    ): Download? = synchronized(rowLock) {
        val cur = rows[id] ?: return null
        if (from != null && cur.state != from) return null
        if (cur.state == State.REMOVED && to != State.REMOVED && !revive) return null
        check(force || StateMachine.canGo(cur.state, to)) { "illegal transition ${cur.state} to $to" }
        change(id) { f(it).copy(state = to, subState = sub, errorArgs = args?.let(::json), activeName = if (to.isActive) it.activeName else null) }
            .also { wake.trySend(Unit) }
    }

    private fun tempName(name: String) = if (settings.bool("dl.partSuffix")) "$name.trawlpart" else name
    private fun key(folder: String, name: String) = "$folder/$name".lowercase()

    // ── commands ─────────────────────────────────────────────────────────────

    /** Adds a download. Null when `fs.duplicate` is Skip and the name is taken. */
    suspend fun add(r: AddRequest): Download? {
        val now = clock()
        val raw = r.name?.takeIf { it.isNotBlank() } ?: namePicker(NameInput(emptyList(), r.url, r.url, r.mimeType, null))
        val folder = r.folderUri ?: files.folderFor(r.kind)
        val dup = r.duplicate ?: settings.string("fs.duplicate")
        val auto = r.autoStart ?: settings.bool("dl.autoStart")
        val top = settings.string("q.addPosition") == "top"
        val order = rows.values.map { it.sortIndex }.let { if (top) (it.minOrNull() ?: 0) - 1 else (it.maxOrNull() ?: 0) + 1 }
        val state = when {
            r.startAt != null -> State.SCHEDULED
            !auto -> State.PAUSED
            else -> State.QUEUED
        }
        var skipped = false
        val row = write {
            store.insert(folder) { taken ->
                val name = if (dup == "replace" && key(folder, raw) !in taken) raw else files.freeName(folder, raw, taken)
                if (dup == "skip" && name != raw) skipped = true
                Download(
                    type = r.type, url = r.url, pageUrl = r.pageUrl, state = state, folderUri = folder, finalName = name, tempName = tempName(name),
                    activeName = key(folder, name), mimeType = r.mimeType, kind = r.kind, expectedHashType = r.expectedHashType, expectedHash = r.expectedHash,
                    priority = r.priority, sortIndex = order, queuedAt = now, addedAt = now, lastProgressAt = now, userAgent = r.userAgent,
                    maxParts = r.maxParts, speedLimit = r.speedLimit, wifiOnly = r.wifiOnly, scheduled = r.scheduled, startAt = r.startAt,
                    allowHtml = r.allowHtml, allowBadCert = r.allowBadCert, batchId = r.batchId, overrides = listOfNotNull("name".takeIf { r.name != null }, "hash".takeIf { r.expectedHash != null }, r.duplicate?.let { Constraints.DUPLICATE + it }).joinToString(",").ifEmpty { null },
                )
            }
        }
        if (skipped) { write { store.delete(row.id) }; return null }
        rows[row.id] = row
        write {
            if (r.headers.isNotEmpty()) store.saveHeaders(row.id, r.headers)
            if (r.cookies.isNotEmpty()) store.saveCookies(row.id, r.cookies)
            if (r.username != null) store.saveCredential(row.id, runCatching { java.net.URI(r.url).host }.getOrDefault(""), r.username, r.password.orEmpty(), r.saveCredentialForHost)
        }
        publish(row)
        wake.trySend(Unit)
        return row
    }

    /** Start, resume or retry. */
    suspend fun start(id: Long) {
        val d = rows[id] ?: return
        if (d.state !in setOf(State.PAUSED, State.FAILED, State.NEEDS_ACTION)) return
        requeue(id)
    }

    suspend fun startAll() = rows.values.filter { it.state == State.PAUSED }.forEach { requeue(it.id) }

    /** A running download turns Paused once its job has saved its place; [settle] waits for that. */
    suspend fun pause(id: Long) = synchronized(rowLock) {
        val d = rows[id] ?: return
        if (jobs[id] != null) stopJob(id, Stop(StopKind.PAUSE))
        else if (d.state in PAUSABLE) transition(id, State.PAUSED)
    }

    /** Waits until every download told to stop has, and its row is stored: for a process that may die right after. */
    suspend fun settle() {
        for (running in jobs.values.filter { it.stop != null }) running.job.join()
        drain()
    }

    suspend fun pauseAll() = rows.values.filter { it.state.isActive && it.state != State.PAUSED && it.state != State.NEEDS_ACTION }.forEach { pause(it.id) }

    /** "Start now" (R-Q-1): High priority, and when every slot is taken the lowest running download steps aside. */
    suspend fun startNow(id: Long) {
        val d = rows[id] ?: return
        if (d.state == State.REMOVED || d.state == State.COMPLETED) return
        // "Now" also means not at the set time, not after the retry wait and not in the window.
        val now = { x: Download ->
            x.copy(priority = PRIORITY_HIGH, startAt = null, retryAt = null, overrides = (Constraints.overrides(x) + Constraints.NOW).joinToString(","))
        }
        if (d.state in setOf(State.PAUSED, State.FAILED, State.NEEDS_ACTION)) requeue(id, change = now)
        else edit(id, now)
        synchronized(rowLock) {
            if (jobs[id] == null && jobs.size >= settings.int("dl.maxConcurrent")) {
                val victim = jobs.keys.mapNotNull { rows[it] }.filter { it.id != id }.minWithOrNull(compareBy<Download> { it.priority }.thenByDescending { it.queuedAt })
                if (victim != null) stopJob(victim.id, Stop(StopKind.BUMP))
            }
        }
        wake.trySend(Unit)
    }

    /** Hides the row now and deletes it after the undo time (or at once when undo is 0). */
    suspend fun remove(id: Long, deleteFile: Boolean = false, undo: Long = undoMs) {
        synchronized(rowLock) {
            val d = rows[id] ?: return
            if (d.state == State.REMOVED) return
            before[id] = d.state
            stopJob(id, Stop(StopKind.REMOVE))
            transition(id, State.REMOVED) { it.copy(removeAt = clock() + undo, removeFile = deleteFile) }
        }
    }

    /** Brings a removed row back while the undo time lasts. */
    suspend fun undoRemove(id: Long): Boolean {
        val d = rows[id] ?: return false
        if (d.state != State.REMOVED || (d.removeAt ?: 0) <= clock()) return false
        val prior = before.remove(id)?.takeIf { it != State.REMOVED } ?: State.PAUSED
        val back = if (prior.holdsSlot || prior == State.RETRYING) State.QUEUED else prior
        reactivate(id)
        return transition(id, back, force = true, from = State.REMOVED, revive = true) { it.copy(removeAt = null, removeFile = false) } != null
    }

    suspend fun retry(id: Long) = start(id)

    suspend fun setPriority(id: Long, priority: Int) { edit(id) { it.copy(priority = priority) }; wake.trySend(Unit) }

    /** The person's choice on a Fix button. False when the button doesn't apply to this row. */
    suspend fun fix(id: Long, action: FixAction): Boolean {
        val d = rows[id] ?: return false
        val stuck = d.state in setOf(State.NEEDS_ACTION, State.FAILED, State.PAUSED)
        fun with(token: String) = { x: Download -> x.copy(overrides = (Constraints.overrides(x) + token).joinToString(",")) }
        when (action) {
            FixAction.RETRY, FixAction.RETRY_MISSING_PIECES -> if (stuck) requeue(id) else return false
            FixAction.START_OVER -> if (stuck) { reset(id); requeue(id) } else return false
            FixAction.DOWNLOAD_AGAIN -> if (stuck || d.state == State.COMPLETED) { reset(id, deleteFinished = true); requeue(id, force = true) } else return false
            FixAction.KEEP_WAITING -> if (d.state == State.NEEDS_ACTION) transition(id, State.PAUSED, from = State.NEEDS_ACTION) else return false
            FixAction.KEEP_OLD_SAVE_NEW -> if (d.state == State.NEEDS_ACTION) { keepOld(d); reset(id); requeue(id) } else return false
            FixAction.KEEP_FILE_ANYWAY -> if (d.state == State.FAILED && d.subState == "E-15") requeue(id) { x -> x.copy(warnings = listOfNotNull(x.warnings, "checksumIgnored").joinToString(",")) } else return false
            FixAction.SAVE_WEB_PAGE -> if (stuck) requeue(id) { it.copy(allowHtml = true) } else return false
            FixAction.ALLOW_CERT_ONCE -> if (stuck) requeue(id) { it.copy(allowBadCert = true) } else return false
            FixAction.USE_MOBILE_DATA_ONCE -> if (stuck || d.state == State.WAITING_NETWORK) requeue(id, force = true, change = with("mobileData")) else return false
            FixAction.RESUME_ANYWAY -> if (stuck || d.state == State.WAITING_NETWORK) requeue(id, force = true, change = with("battery")) else return false
            FixAction.IGNORE_SPACE_CHECK -> if (stuck) requeue(id, change = with("space")) else return false
            FixAction.USE_ONE_CONNECTION -> if (stuck) requeue(id) { it.copy(maxParts = 1) } else return false
            FixAction.KEEP_PARTIAL -> if (stuck && d.fileUri != null) requeue(id, change = with("keepPartial")) else return false
            FixAction.MERGE_WHAT_WE_HAVE -> if (stuck) requeue(id, change = with("mergePartial")) else return false
            FixAction.SAVE_AS_TS -> if (stuck) requeue(id, change = with("saveAsTs")) else return false
            FixAction.SAVE_TRACKS_SEPARATELY -> if (stuck) requeue(id, change = with("saveTracksSeparately")) else return false
        }
        return true
    }

    /** [own] is the row's running job asking; anyone else finds a running row left alone. */
    private suspend fun requeue(id: Long, force: Boolean = false, own: Boolean = false, change: (Download) -> Download = { it }) {
        reactivate(id)
        synchronized(rowLock) {
            if (!own && rows[id]?.state?.holdsSlot == true) return
            transition(id, State.QUEUED, force = force) {
                change(it).copy(retryCount = 0, retryAt = null, httpCode = null, recovered = false, lastProgressAt = clock())
            }
        }
    }

    /** A row that ended (Failed) gave its name back; taking it up again needs a name check (R-NAME-3). */
    private suspend fun reactivate(id: Long) {
        val d = rows[id] ?: return
        if (d.activeName != null) return
        val r = write {
            store.rename(id) { taken, cur ->
                val n = if (key(cur.folderUri, cur.finalName) in taken) files.freeName(cur.folderUri, cur.finalName, taken) else cur.finalName
                cur.copy(finalName = n, activeName = key(cur.folderUri, n), tempName = if (cur.fileUri == null) tempName(n) else cur.tempName)
            }
        }
        if (r != null) { rows[id] = rows[id]!!.copy(finalName = r.finalName, activeName = r.activeName, tempName = r.tempName); publish(rows.getValue(id)) }
    }

    /** Start over: forget the work file and the parts. */
    private suspend fun reset(id: Long, deleteFinished: Boolean = false) {
        val d = rows[id] ?: return
        d.fileUri?.let { files.delete(it) }
        val n = mutateMem(id) {
            it.copy(
                fileUri = null, downloadedBytes = 0, totalSize = -1, resumable = null, etag = null, lastModified = null, finalUrl = null,
                actualHash = null, warnings = null, completedAt = null,
            ).let { c -> // A hash the server announced goes with the old file; one the person gave stays.
                if ("hash" in Constraints.overrides(c)) c else c.copy(expectedHashType = null, expectedHash = null)
            }
        } ?: return
        write { store.checkpoint(n, emptyList()) }
        LiveParts.forget(id)
        publish(n)
    }

    /** E-06 "keep old copy": a finished download is saved as `name (old).ext`, a partial one is dropped. */
    private suspend fun keepOld(d: Download) {
        if (d.fileUri == null || d.totalSize <= 0 || d.downloadedBytes != d.totalSize) return
        val dot = d.finalName.lastIndexOf('.').takeIf { it > 0 } ?: d.finalName.length
        val old = "${d.finalName.substring(0, dot)} (old)${d.finalName.substring(dot)}"
        runCatching { files.finish(d.copy(finalName = files.freeName(d.folderUri, old, emptySet())), false) }
    }

    @Volatile private var held = false
    val isHeld get() = held

    /**
     * Android will not keep the process working (refused foreground start, `onTimeout`, a start in the background):
     * running downloads go back to waiting with their progress, and nothing starts until [release].
     */
    fun hold() {
        synchronized(rowLock) {
            held = true
            for (id in jobs.keys.toList()) stopJob(id, Stop(StopKind.HOLD))
        }
    }

    /** The app is on screen, a job or service is up, or the person tapped Continue. */
    fun release() {
        held = false
        wake.trySend(Unit)
    }

    private var freezes = 0

    /**
     * Stops running downloads (they wait in the queue with their progress) and starts none while [block] runs.
     * For a restore and the speed test. Unlike [hold], [release] does not end it.
     */
    suspend fun <T> frozen(block: suspend () -> T): T {
        synchronized(rowLock) {
            freezes++
            for (id in jobs.keys.toList()) stopJob(id, Stop(StopKind.HOLD))
        }
        try {
            settle()
            return block()
        } finally {
            synchronized(rowLock) { freezes-- }
            wake.trySend(Unit)
        }
    }

    /** After a restore wrote to the store itself: drops the rows the store no longer has and takes up the new ones. */
    suspend fun reload() {
        val known = rows.keys.toSet()
        val stored = write { store.loadAll() }
        synchronized(rowLock) {
            for (id in known - stored.mapTo(HashSet()) { it.id }) if (jobs[id] == null && rows.remove(id) != null) _removed.tryEmit(id)
            for (d in stored) if (rows.putIfAbsent(d.id, d) == null) _changed.tryEmit(d)
        }
        _counts.value = computeCounts()
        wake.trySend(Unit)
    }

    /** Deletes a work file whose row is already gone. */
    fun discardFile(uri: String) {
        runCatching { files.delete(uri) }
    }

    /**
     * `dl.cleanupDays`: finished entries (and failed ones with `dl.cleanupFailed`) older than that leave the list.
     * A finished file stays; the unfinished part of a failed one goes, as when it is removed by hand. [keep] spares a row, for a torrent that is sharing.
     */
    suspend fun cleanUp(keep: (Download) -> Boolean = { false }) {
        val days = settings.long("dl.cleanupDays")
        if (days <= 0) return
        val oldest = clock() - days * DAY_MS
        val failed = settings.bool("dl.cleanupFailed")
        for (d in rows.values.toList()) {
            val ended = when (d.state) {
                State.COMPLETED -> d.completedAt
                State.FAILED -> if (failed) maxOf(d.lastProgressAt, d.addedAt) else null
                else -> null
            } ?: continue
            if (ended >= oldest || keep(d)) continue
            remove(d.id, deleteFile = false, undo = 0)
        }
    }

    /** `fs.moveOnFinish`: runs while the row is still unfinished. A folder that refuses leaves the file where it is. */
    private suspend fun moveFinished(id: Long) {
        if (!settings.bool("fs.moveOnFinish.enabled")) return
        val target = settings.string("fs.moveOnFinish.target")
        val d = rows[id] ?: return
        val uri = d.fileUri ?: return
        if (target.isEmpty() || target == d.folderUri) return
        withContext(Dispatchers.IO) {
            try {
                // The row points at the new file before the old one goes.
                val saved = files.copy(uri, target)
                mutateMem(id) { it.copy(fileUri = saved.uri, finalName = saved.name, folderUri = target, activeName = null) }
                write { rows[id]?.let { store.update(it) } }
                files.dropSource(uri)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                log(id, "error") { "move failed ${(e as? TrawlError)?.id ?: e.javaClass.simpleName}" }
                _messages.tryEmit(EngineMessage(id, "E-42", mapOf("move" to "1")))
            }
        }
    }

    /** `pv.diagLog`. Never a query, cookie, header or password. 5,000 rows of this length stay under 2 MiB. */
    private fun log(id: Long, kind: String, text: () -> String) {
        if (!settings.bool("pv.diagLog")) return
        val at = clock()
        val line = text().take(LOG_CHARS)
        writes.trySend { store.log(id, at, kind, line) }
    }

    // ── dispatcher ───────────────────────────────────────────────────────────

    private suspend fun loop() {
        while (true) {
            val next = try { tick() } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
            if (next == null) wake.receive() else withTimeoutOrNull((next - clock()).coerceAtLeast(1)) { wake.receive() }
        }
    }

    private fun scheduleOpen(now: Long): Boolean? {
        if (!settings.bool("q.schedule.enabled")) return null
        return Schedule.isOpen(Instant.ofEpochMilli(now).atZone(zone()), settings.int("q.schedule.start"), settings.int("q.schedule.stop"), Schedule.days(settings.list("q.schedule.days")))
    }

    private fun scheduleHeld(d: Download, open: Boolean?): Boolean =
        open == false && (d.scheduled || !settings.bool("q.schedule.onlyMarked")) && Constraints.NOW !in Constraints.overrides(d)

    /** One pass of the dispatcher. Returns the time it needs to run again, or null. */
    private suspend fun tick(): Long? {
        val now = clock()
        val c = conditions.value
        var next: Long? = null
        fun at(t: Long?) { if (t != null) next = minOf(next ?: t, t) }

        for (d in rows.values.filter { it.state == State.REMOVED }) {
            val due = d.removeAt ?: now
            if (due <= now && jobs[d.id] == null) finalizeRemove(d.id, now) else if (due > now) at(due)
        }

        val open = scheduleOpen(now)
        if (open != null) {
            val z = Instant.ofEpochMilli(now).atZone(zone())
            at(Schedule.nextChange(z, settings.int("q.schedule.start"), settings.int("q.schedule.stop"), Schedule.days(settings.list("q.schedule.days")))?.toInstant()?.toEpochMilli())
        }

        // Running downloads that may not go on.
        for ((id, rj) in jobs) {
            val d = rows[id] ?: continue
            if (rj.stop != null) continue
            val block = Constraints.check(d, c, settings)
            when {
                block != null -> stopJob(id, Stop(StopKind.CONSTRAINT, block))
                scheduleHeld(d, open) -> stopJob(id, Stop(StopKind.SCHEDULE))
            }
        }

        val max = settings.int("dl.maxConcurrent")
        var free = max - jobs.size
        val cands = rows.values.filter { it.state in CANDIDATES && jobs[it.id] == null }
            .sortedWith(compareByDescending<Download> { it.priority }.thenBy { it.sortIndex }.thenBy { it.queuedAt }.thenBy { it.id })
        for (d0 in cands) {
            var d = d0
            if (held || freezes > 0) continue
            // Every byte is here: putting the file in place needs no network and no schedule window.
            if (d.state == State.VERIFYING || d.state == State.MERGING) {
                if (free > 0 && launchJob(d)) free--
                continue
            }
            val startAt = d.startAt
            if (startAt != null && startAt > now) {
                if (d.state != State.SCHEDULED) d = transition(d.id, State.SCHEDULED, from = d.state) ?: continue
                at(startAt); continue
            }
            if (scheduleHeld(d, open)) {
                if (d.state != State.SCHEDULED) transition(d.id, State.SCHEDULED, from = d.state)
                continue
            }
            if (d.state == State.SCHEDULED) d = transition(d.id, State.QUEUED, from = d.state, f = { it.copy(startAt = null) }) ?: continue
            if (d.state == State.RETRYING && (d.retryAt ?: 0) > now) { at(d.retryAt); continue }
            val block = Constraints.check(d, c, settings)
            if (block != null) {
                if (d.state != State.WAITING_NETWORK || d.subState != block.reason || (d.errorArgs != null) != (block.why != null))
                    transition(d.id, State.WAITING_NETWORK, block.reason, block.why?.let { mapOf("why" to it) }, from = d.state)
                continue
            }
            if (free <= 0) {
                if (d.state != State.WAITING_SLOT) transition(d.id, State.WAITING_SLOT, from = d.state)
                continue
            }
            if (launchJob(d)) free--
        }
        return next
    }

    private fun stopJob(id: Long, s: Stop) = synchronized(rowLock) {
        val rj = jobs[id] ?: return
        // What the person asks for wins over a stop already on its way.
        if (rj.stop != null && s.kind != StopKind.PAUSE && s.kind != StopKind.REMOVE) return
        // Checking and joining need no network, slot or window: only the person or the system stops them.
        if (rows[id]?.state.isLastPhase && s.kind !in setOf(StopKind.PAUSE, StopKind.REMOVE, StopKind.HOLD)) return
        rj.stop = s
        rj.job.cancel()
    }

    @Volatile private var netSeen = conditions.value.networkId

    /** R-NET-1: a changed default network cuts every connection and starts again from the saved positions. */
    private suspend fun onConditions(c: Conditions) {
        wake.trySend(Unit)
        if (c.networkId == netSeen || !c.online || !c.validated) return
        delay(networkDebounceMs)
        val now = conditions.value
        if (now.networkId == netSeen || !now.online || !now.validated) return
        netSeen = now.networkId
        clients.evictAll()
        for (id in jobs.keys.toList()) stopJob(id, Stop(StopKind.NETWORK))
    }

    /**
     * Registers the job and takes the state in one step, or does nothing when a command has changed the row since [seen].
     * ATOMIC: the body, and with it the clean-up, runs even when the job is cancelled before it starts.
     */
    @OptIn(ExperimentalCoroutinesApi::class, DelicateCoroutinesApi::class)
    private fun launchJob(seen: Download): Boolean = synchronized(rowLock) {
        val id = seen.id
        if (held || freezes > 0 || jobs[id] != null || rows[id]?.state != seen.state) return false
        val first = if (seen.state.holdsSlot) seen.state else if (seen.fileUri != null) State.DOWNLOADING else State.PROBING
        val d = transition(id, first, force = true) { it.copy(startedAt = it.startedAt ?: clock(), lastProgressAt = clock(), httpCode = null) }
            ?: return false
        val rj = RunningJob()
        if (jobs.isEmpty()) keepAlive.started()
        rj.job = scope.launch(start = CoroutineStart.ATOMIC) {
            try {
                runJob(d)
            } finally {
                synchronized(rowLock) {
                    rj.stop?.let { onStopped(id, it) }
                    jobs.remove(id)
                    buckets.remove(id)
                    if (jobs.isEmpty()) keepAlive.stopped()
                }
                wake.trySend(Unit)
            }
        }
        jobs[id] = rj
        true
    }

    // ── one download ─────────────────────────────────────────────────────────

    private inner class JobHost(val id: Long) : RunnerHost {
        override suspend fun update(change: (Download) -> Download): Download {
            val old = rows[id] ?: throw CancellationException("removed")
            val n = mutateMem(id, change) ?: throw CancellationException("removed")
            if (n.finalName != old.finalName && old.fileUri == null && n.fileUri == null) {
                // The name was found out by the probe: reserve it again (R-NAME-3).
                val r = write {
                    store.rename(id) { taken, _ ->
                        val replace = Constraints.duplicate(n, settings) == "replace" && key(n.folderUri, n.finalName) !in taken
                        val name = if (replace) n.finalName else files.freeName(n.folderUri, n.finalName, taken)
                        rows.getValue(id).copy(finalName = name, tempName = tempName(name), activeName = key(n.folderUri, name))
                    }
                }
                if (r != null) mutateMem(id) { it.copy(finalName = r.finalName, tempName = r.tempName, activeName = r.activeName) }
            } else persist(id)
            return rows.getValue(id).also { publish(it) }
        }

        override suspend fun setState(state: State, subState: String?): Unit = synchronized(rowLock) {
            val cur = rows[id]?.takeIf { it.state != State.REMOVED } ?: throw CancellationException("removed")
            check(StateMachine.canGo(cur.state, state)) { "illegal transition ${cur.state} to $state" }
            if (cur.state != state || cur.subState != subState) change(id) { it.copy(state = state, subState = subState) }
            wake.trySend(Unit) // a torrent goes back to downloading after a check: constraints apply again
        }

        override fun progress(live: Live) { _live.tryEmit(live) }

        override suspend fun throttle(downloadId: Long, bytes: Int) {
            val own = buckets.getOrPut(downloadId) { TokenBucket({ rows[downloadId]?.speedLimit ?: 0 }, clock) }
            val w = maxOf(globalBucket.reserve(bytes), own.reserve(bytes))
            if (w > 0) delay(w)
        }

        override suspend fun checkpoint(parts: List<Part>, downloadedBytes: Long) {
            val now = clock()
            val n = mutateMem(id) { it.copy(downloadedBytes = downloadedBytes, lastProgressAt = if (downloadedBytes > it.downloadedBytes) now else it.lastProgressAt) } ?: return
            write { store.checkpoint(rows[id] ?: n, parts) }
            publish(n)
        }

        override fun note(errorId: String, args: Map<String, String>) { _messages.tryEmit(EngineMessage(id, errorId, args)) }
    }

    private suspend fun runJob(d: Download) {
        val id = d.id
        val start = clock()
        val bytes0 = d.downloadedBytes
        val runner = runnerFor(d.type) ?: http
        try {
            currentCoroutineContext().ensureActive()
            log(id, "start") { "${d.type} ${redact(d.url)}" }
            runner.run(d, JobHost(id))
            if (d.type != DownloadType.TORRENT) moveFinished(id) // torrents move themselves
            LiveParts.forget(id)
            val done = transition(id, State.COMPLETED, force = true) { it.copy(completedAt = clock(), retryCount = 0, recovered = false) }
            stat(id, bytes0, start, done = true, failed = false)
            if (done != null) {
                log(id, "finish") { "${done.downloadedBytes} bytes" }
                if (settings.bool("dl.removeWhenDone") && !TorrentStates.isSharing(done)) remove(id, deleteFile = false, undo = 0)
            }
        } catch (e: CancellationException) {
            withContext(NonCancellable) { stat(id, bytes0, start, done = false, failed = false) }
            throw e
        } catch (e: TrawlError) {
            withContext(NonCancellable) { onError(id, e, bytes0); stat(id, bytes0, start, done = false, failed = rows[id]?.state == State.FAILED) }
        } catch (e: Exception) {
            withContext(NonCancellable) { onError(id, TrawlError("E-60", cause = e), bytes0); stat(id, bytes0, start, done = false, failed = true) }
        }
    }

    private suspend fun stat(id: Long, bytes0: Long, start: Long, done: Boolean, failed: Boolean) {
        val d = rows[id] ?: return
        val day = Instant.ofEpochMilli(clock()).atZone(zone()).toLocalDate().toEpochDay().toInt()
        val host = runCatching { java.net.URI(d.url).host }.getOrNull() ?: ""
        val delta = (d.downloadedBytes - bytes0).coerceAtLeast(0)
        val ms = clock() - start
        write { store.addStat(day, host, d.kind, delta, if (done) 1 else 0, if (failed) 1 else 0, ms) }
        edit(id) { it.copy(activeMs = it.activeMs + ms) }
    }

    /** Runs under [rowLock] as the job goes. The runner may have ended the row another way first. */
    private fun onStopped(id: Long, s: Stop) {
        val d = rows[id] ?: return
        if (s.kind == StopKind.PAUSE) {
            if (d.state in PAUSABLE) transition(id, State.PAUSED)
            return
        }
        // The last two phases keep their state: recovery and the dispatcher run them again.
        if (!d.state.holdsSlot || d.state.isLastPhase) return
        when (s.kind) {
            StopKind.CONSTRAINT -> transition(id, State.WAITING_NETWORK, s.block?.reason, s.block?.why?.let { mapOf("why" to it) })
            StopKind.NETWORK -> transition(id, State.WAITING_NETWORK, "SWITCH")
            StopKind.BUMP -> transition(id, State.WAITING_SLOT)
            StopKind.SCHEDULE -> transition(id, State.SCHEDULED)
            StopKind.HOLD -> transition(id, if (d.scheduled && settings.bool("q.schedule.enabled")) State.SCHEDULED else State.QUEUED)
            StopKind.PAUSE, StopKind.REMOVE -> {}
        }
    }

    private fun backoff(n: Int): Long {
        val cap = minOf(settings.long("dl.retry.maxDelay"), settings.long("dl.retry.baseDelay") shl n.coerceAtMost(20))
        return maxOf(tuning.minRetryMs, if (cap <= 0) 0 else rng.nextLong(cap + 1))
    }

    /** Maps a runner error to a state (study 04 section 5.2 and 05). */
    private suspend fun onError(id: Long, e: TrawlError, bytes0: Long) {
        val d = rows[id] ?: return
        val args = e.args + ("errorId" to e.id)
        log(id, "error") { e.id + e.httpCode?.let { " HTTP $it" }.orEmpty() }
        suspend fun needs(reason: String) { transition(id, State.NEEDS_ACTION, reason, args) { it.copy(httpCode = e.httpCode) } }
        suspend fun fail() {
            transition(id, State.FAILED, e.id, args) { it.copy(httpCode = e.httpCode) }
            _messages.tryEmit(EngineMessage(id, e.id, e.args))
        }
        when (e.id) {
            "E-09" -> needs("HTML_RECEIVED")
            "E-06" -> when (settings.string("dl.changedFile")) {
                "restart" -> { reset(id); requeue(id, force = true, own = true) }
                "keepBoth" -> { keepOld(d); reset(id); requeue(id, force = true, own = true) }
                else -> needs("FILE_CHANGED")
            }
            "E-05" -> needs("LINK_EXPIRED")
            "E-08", "E-24" -> needs("AUTH_NEEDED")
            "E-03" -> needs("STORAGE_FULL")
            "E-04" -> needs("FAT32_TOO_SMALL")
            "E-14" -> needs("FOLDER_LOST")
            "E-40" -> needs("FILE_MISSING")
            "E-42" -> needs("CANNOT_CREATE")
            "E-23" -> needs("CERTIFICATE")
            "E-47" -> needs("MOBILE_ASK")
            "E-07" -> needs("NON_RESUMABLE_PAUSED")
            "E-12" -> needs("MISSING_SEGMENTS")
            "E-17b" -> if (e.args["policy"] == "ask") needs("HOST_BLOCKED_REDIRECT") else fail()
            "E-60" -> transition(id, State.PAUSED, "E-60", args)
            else -> if (isTransient(e)) retryLater(id, e, bytes0) else fail()
        }
    }

    private fun isTransient(e: TrawlError) = e.id in setOf("E-10", "E-27", "E-16a", "E-16b", "E-21", "E-22", "E-31") ||
        (settings.bool("dl.retry.hardErrors") && e.id in setOf("E-05", "E-25"))

    /** R-RETRY: back-off without progress, give up after N attempts or a long silence. */
    private suspend fun retryLater(id: Long, e: TrawlError, bytes0: Long) {
        val d = rows[id] ?: return
        val c = conditions.value
        if (settings.bool("dl.retry.waitForNetwork") && (!c.online || !c.validated)) {
            transition(id, State.WAITING_NETWORK, if (!c.online) "OFFLINE" else "NOT_VALIDATED", null); return
        }
        val now = clock()
        val n = if (d.downloadedBytes > bytes0) 0 else d.retryCount
        val limit = if (e.id == "E-21") 3 else settings.int("dl.retry.jobAttempts")
        val giveUp = settings.long("dl.retry.giveUpAfter")
        val silent = giveUp > 0 && now - d.lastProgressAt >= giveUp
        if (!settings.bool("dl.retry.enabled") || n + 1 >= limit || silent) {
            transition(id, State.FAILED, e.id, e.args + ("errorId" to e.id)) { it.copy(httpCode = e.httpCode) }
            _messages.tryEmit(EngineMessage(id, e.id, e.args))
            return
        }
        val wait = maxOf(backoff(n), e.args["retryAfterMs"]?.toLongOrNull() ?: 0)
        log(id, "retry") { "${e.id} attempt ${n + 1} in $wait ms" }
        transition(id, State.RETRYING, e.id, e.args + ("errorId" to e.id)) { it.copy(retryCount = n + 1, retryAt = now + wait, httpCode = e.httpCode) }
    }

    private suspend fun finalizeRemove(id: Long, now: Long) {
        // Undo may have got there first.
        val d = synchronized(rowLock) {
            val cur = rows[id]?.takeIf { it.state == State.REMOVED && (it.removeAt ?: now) <= now && jobs[id] == null } ?: return
            rows.remove(id)
            cur
        }
        d.fileUri?.let { if (d.completedAt == null || d.removeFile) runCatching { files.delete(it) } }
        before.remove(d.id)
        LiveParts.forget(d.id)
        write { store.delete(d.id) }
        _removed.tryEmit(d.id)
        _counts.value = computeCounts()
    }

    private fun json(m: Map<String, String>) = m.entries.joinToString(",", "{", "}") { (k, v) -> "\"${esc(k)}\":\"${esc(v)}\"" }
    private fun esc(s: String) = s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ")

    private val State?.isLastPhase get() = this == State.VERIFYING || this == State.MERGING

    private companion object {
        const val DAY_MS = 86_400_000L
        const val LOG_CHARS = 350
        fun redact(url: String) = url.substringBefore('?').substringBefore('#').replace(Regex("(://)[^/]*@"), "$1")

        val PAUSABLE = setOf(
            State.QUEUED, State.SCHEDULED, State.WAITING_NETWORK, State.WAITING_SLOT, State.RETRYING,
            State.PROBING, State.DOWNLOADING, State.VERIFYING, State.MERGING,
        )
        val WAITING = setOf(State.QUEUED, State.SCHEDULED, State.WAITING_NETWORK, State.WAITING_SLOT, State.RETRYING)
        val CANDIDATES = setOf(State.QUEUED, State.SCHEDULED, State.WAITING_NETWORK, State.WAITING_SLOT, State.RETRYING, State.VERIFYING, State.MERGING, State.PROBING, State.DOWNLOADING)
    }
}
