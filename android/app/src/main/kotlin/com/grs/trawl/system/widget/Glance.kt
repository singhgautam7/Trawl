package com.grs.trawl.system.widget

import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.Live
import com.grs.trawl.system.Format
import com.grs.trawl.system.Notices
import com.grs.trawl.system.Policy

/** What the widgets, tiles and floating window show, worked out from the engine's rows. */
data class Glance(val running: List<Item>, val waiting: List<Long>, val paused: List<Long>) {
    data class Item(val id: Long, val name: String, val permille: Int, val done: Long, val total: Long, val speed: Long, val line: String) {
        val percent get() = if (permille >= 0) "${permille / 10}%" else Format.bytes(done)
    }

    /** Running or about to run: what "Pause all" acts on. */
    val busy get() = running.isNotEmpty() || waiting.isNotEmpty()
    val speed get() = Format.speed(running.sumOf { it.speed })

    /** The one line when no bytes are moving. */
    val idleTitle get() = when {
        waiting.isNotEmpty() -> "${waiting.size} waiting"
        paused.isNotEmpty() -> "${paused.size} paused"
        else -> "Nothing running"
    }

    companion object {
        fun of(rows: List<Download>, live: Map<Long, Live>) = Glance(
            running = Notices.running(rows).map { d ->
                val l = live[d.id]
                val done = l?.doneBytes ?: d.downloadedBytes
                Item(
                    d.id, Notices.clean(d.finalName),
                    if (d.totalSize > 0) (done * 1000 / d.totalSize).toInt().coerceIn(0, 1000) else l?.permille ?: -1,
                    done, d.totalSize, l?.speed ?: 0,
                    when (d.state) {
                        State.PROBING -> "Connecting"
                        State.VERIFYING -> "Checking the file"
                        State.MERGING -> "Putting the file in place"
                        else -> Format.timeLeft(l?.etaSec ?: -1)
                    },
                )
            },
            waiting = rows.filter { !it.state.holdsSlot && Policy.wants(it) }.map { it.id },
            paused = rows.filter { it.state == State.PAUSED }.map { it.id },
        )
    }
}
