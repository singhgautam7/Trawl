package com.grs.trawl.channel

import android.content.Context
import com.grs.trawl.Core
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.onSubscription
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The one way events reach Flutter. The browser, grabber and speed test call [publish];
 * rows, progress and engine messages are gathered here.
 */
class EventHub(private val scope: CoroutineScope) {
    private val out = MutableSharedFlow<TrawlEvent>(extraBufferCapacity = 256, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val progress = ProgressBatcher()
    private val progressWake = Channel<Unit>(Channel.CONFLATED)
    private val systemWake = Channel<Unit>(Channel.CONFLATED)
    private val bound = CompletableDeferred<Pair<Context, Core>>()

    private val touched = MutableSharedFlow<Long>(extraBufferCapacity = 256, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /** Something a row shows changed outside the engine: a torrent sharing. */
    fun touch(id: Long) {
        touched.tryEmit(id)
    }

    /** Ids of finished rows whose file was gone at the last look. */
    @Volatile var missing: Set<Long> = emptySet()

    /** What each row looked like when last sent, without the numbers `ProgressEvent` carries. */
    private val sent = ConcurrentHashMap<Long, DlRow>()

    fun publish(event: TrawlEvent) {
        out.tryEmit(event)
    }

    fun setVisible(ids: Collection<Long>, foreground: Boolean) {
        progress.setVisible(ids, foreground)
        progressWake.trySend(Unit)
    }

    /** Something in `SystemState` may have changed. */
    fun systemChanged() {
        systemWake.trySend(Unit)
    }

    /** Starts gathering. Call before the engine starts. */
    fun bind(context: Context, core: Core) {
        val engine = core.engine
        val dirty = ConcurrentHashMap.newKeySet<Long>()
        val rowsWake = Channel<Unit>(Channel.CONFLATED)
        scope.launch {
            merge(engine.rowsChanged.map { it.id }, engine.rowsRemoved, touched).collect {
                dirty += it
                rowsWake.trySend(Unit)
            }
        }
        scope.launch {
            for (u in rowsWake) {
                delay(GATHER_MS)
                val ids = dirty.toList().also { dirty.removeAll(it.toSet()) }
                rows(core, ids)?.let(::publish)
            }
        }
        scope.launch {
            engine.live.collect {
                progress.offer(it)
                progressWake.trySend(Unit)
            }
        }
        // Ticks only while there is something to send, so an idle app does not wake.
        scope.launch {
            for (u in progressWake) while (progress.hasWork()) {
                delay(ProgressBatcher.TICK_MS)
                progress.tick()?.let(::publish)
            }
        }
        scope.launch { engine.messages.collect { publish(MessageEvent(it.errorId, it.args, it.id)) } }
        scope.launch { core.conditions.state.map { Triple(it.online, it.unmetered, it.networkId) }.collect { systemChanged() } }
        scope.launch { core.settings.changes.filter { it.startsWith("fs.") }.collect { systemChanged() } }
        scope.launch {
            for (u in systemWake) publish(SystemEvent(systemState(context, core)))
        }
        bound.complete(context to core)
    }

    private fun rows(core: Core, ids: List<Long>): RowsEvent? {
        val all = core.engine.snapshot()
        val byId = all.associateBy { it.id }
        val positions = Rows.queuePositions(all)
        val removed = ArrayList<Long>()
        val changed = ArrayList<DlRow>()
        for (id in ids) {
            val d = byId[id]
            if (d == null) {
                progress.forget(id)
                sent -= id
                removed += id
                continue
            }
            if (!d.state.holdsSlot) progress.forget(id)
            val row = Rows.row(d, progress.live(id), positions[id])
            // While it runs, a checkpoint changes only the numbers: that is progress, not a changed row.
            val shape = if (!d.state.holdsSlot) row else row.copy(
                doneBytes = 0, speed = 0, etaSec = 0, percent = 0, fill = null, torrent = row.torrent?.copy(peers = 0, seeds = 0, upSpeed = 0, ratio = 0.0),
            )
            if (sent.put(id, shape) != shape) changed += row
        }
        if (changed.isEmpty() && removed.isEmpty()) return null
        return RowsEvent(changed, removed, Rows.counts(all, progress.totalSpeed(), missing))
    }

    private var toldReset = false

    /** Live events, after one `RowsEvent` with every active row and one `SystemEvent`. */
    fun events(): Flow<TrawlEvent> = flow {
        val (context, core) = bound.await()
        core.engine.awaitReady()
        emitAll(
            out.onSubscription {
                val all = core.engine.snapshot()
                val positions = Rows.queuePositions(all)
                val active = all.filter { it.state.isActive }.map { Rows.row(it, progress.live(it.id), positions[it.id]) }
                emit(RowsEvent(active, emptyList(), Rows.counts(all, progress.totalSpeed(), missing)))
                emit(SystemEvent(withContext(Dispatchers.IO) { systemState(context, core) }))
                if (core.db.wasReset && !toldReset) {
                    toldReset = true
                    emit(MessageEvent("E-61", emptyMap()))
                }
            },
        )
    }

    private companion object {
        const val GATHER_MS = 100L
    }
}
