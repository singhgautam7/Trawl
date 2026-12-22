package com.grs.trawl.channel

import com.grs.trawl.engine.Live
import com.grs.trawl.engine.LiveParts
import com.grs.trawl.torrent.TorrentStates

/**
 * What goes into the next `ProgressEvent`. [tick] runs every [TICK_MS]: rows on screen go out each time,
 * the others every fourth time, and nothing goes while the app is not in front.
 */
class ProgressBatcher {
    private val latest = HashMap<Long, Live>()
    private val pending = HashSet<Long>()
    private var visible = emptySet<Long>()
    private var ticks = 0

    var foreground = true
        @Synchronized get
        private set

    @Synchronized
    fun setVisible(ids: Collection<Long>, foreground: Boolean) {
        visible = ids.toHashSet()
        this.foreground = foreground
    }

    @Synchronized
    fun offer(live: Live) {
        latest[live.id] = live
        pending += live.id
    }

    /** The row stopped running: its numbers are over. */
    @Synchronized
    fun forget(id: Long) {
        latest -= id
        pending -= id
    }

    @Synchronized fun live(id: Long): Live? = latest[id]
    @Synchronized fun totalSpeed(): Long = latest.values.sumOf { it.speed }
    @Synchronized fun hasWork(): Boolean = foreground && pending.isNotEmpty()

    @Synchronized
    fun tick(): ProgressEvent? {
        if (!foreground) return null
        val all = ++ticks % SLOW == 0
        val due = pending.filter { all || it in visible }
        if (due.isEmpty()) return null
        pending -= due.toSet()
        val items = due.sorted().mapNotNull { latest[it] }
            .map { DlProgress(it.id, it.doneBytes, it.speed, it.etaSec, it.permille.toLong(), TorrentStates.live[it.id], LiveParts.fill(it.id)) }
        return ProgressEvent(items, latest.values.sumOf { it.speed })
    }

    companion object {
        const val TICK_MS = 250L
        private const val SLOW = 4
    }
}
