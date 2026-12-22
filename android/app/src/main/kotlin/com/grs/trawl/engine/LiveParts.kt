package com.grs.trawl.engine

import com.grs.trawl.data.Part
import java.util.concurrent.ConcurrentHashMap

/** One part as it is right now. [end] is inclusive, [speed] is bytes per second. */
class Slice(val idx: Int, val start: Long, val end: Long, val pos: Long, val done: Boolean, val speed: Long = 0)

/** Where every part of a download is, for the tint behind its row and the Parts list. Never saved: [Part] is the record. */
object LiveParts {
    const val WHOLE = 10_000L
    private val slices = ConcurrentHashMap<Long, List<Slice>>()
    private val fills = ConcurrentHashMap<Long, IntArray>()

    fun put(id: Long, size: Long, parts: List<Slice>) {
        val sorted = parts.sortedBy { it.start }
        slices[id] = sorted
        val fill = ranges(size, sorted)
        if (fill == null) fills.remove(id) else fills[id] = fill
    }

    fun putSaved(id: Long, size: Long, parts: List<Part>) = put(id, size, parts.map { Slice(it.idx, it.start, it.end, it.offset, it.done) })

    /** A torrent's pieces, as cells of 0 to 100. */
    fun putCells(id: Long, cells: ByteArray) {
        if (cells.all { it.toInt() == 0 }) fills.remove(id) else fills[id] = IntArray(cells.size) { cells[it].toInt() }
    }

    fun of(id: Long): List<Slice>? = slices[id]
    fun fill(id: Long): IntArray? = fills[id]

    fun forget(id: Long) {
        slices.remove(id)
        fills.remove(id)
    }

    /**
     * Finished ranges as from, to, from, to in 1/[WHOLE] of the file, touching ones joined.
     * Null for a single part, an unknown size, or nothing finished. [parts] are in file order.
     */
    fun ranges(size: Long, parts: List<Slice>): IntArray? {
        if (size <= 0 || parts.size < 2) return null
        val joined = ArrayList<LongArray>()
        for (p in parts) {
            if (p.pos <= p.start) continue
            val last = joined.lastOrNull()
            if (last != null && p.start <= last[1]) last[1] = maxOf(last[1], p.pos) else joined += longArrayOf(p.start, p.pos)
        }
        val out = joined.flatMap { (a, b) -> listOf((a.toDouble() / size * WHOLE).toInt(), (b.toDouble() / size * WHOLE).toInt().coerceAtMost(WHOLE.toInt())) }
        return out.toIntArray().takeIf { it.isNotEmpty() }
    }
}
