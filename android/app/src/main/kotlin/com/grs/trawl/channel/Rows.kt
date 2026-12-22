package com.grs.trawl.channel

import com.grs.trawl.data.Download
import com.grs.trawl.data.Segment
import com.grs.trawl.data.State
import com.grs.trawl.data.StreamPlan
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.LiveParts
import com.grs.trawl.torrent.TorrentStates
import java.net.URI
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Database rows to what the screens show. The only place that does it. REMOVED rows never get here. */
object Rows {
    fun state(s: State): DlState = when (s) {
        State.QUEUED -> DlState.QUEUED
        State.SCHEDULED -> DlState.SCHEDULED
        State.WAITING_NETWORK -> DlState.WAITING_FOR_NETWORK
        State.WAITING_SLOT -> DlState.WAITING_FOR_SLOT
        State.PROBING -> DlState.PROBING
        State.DOWNLOADING -> DlState.DOWNLOADING
        State.PAUSED -> DlState.PAUSED
        State.RETRYING -> DlState.RETRYING
        State.NEEDS_ACTION -> DlState.NEEDS_ACTION
        State.VERIFYING -> DlState.VERIFYING
        State.MERGING -> DlState.MERGING
        State.COMPLETED -> DlState.COMPLETED
        State.FAILED, State.REMOVED -> DlState.FAILED
    }

    fun kind(k: String): FileKind = FileKind.entries.firstOrNull { it.name.equals(k, true) } ?: FileKind.OTHER

    fun args(json: String?): Map<String, String> = json?.let { s ->
        runCatching { Json.parseToJsonElement(s).jsonObject.mapValues { it.value.jsonPrimitive.content } }.getOrNull()
    } ?: emptyMap()

    private fun waitReason(d: Download, why: String?): String? = when {
        d.state == State.NEEDS_ACTION && d.subState == "MOBILE_ASK" -> "mobileAsk"
        d.state != State.WAITING_NETWORK -> null
        else -> when (d.subState) {
            "WIFI_ONLY" -> "wifi"
            "ROAMING" -> "roaming"
            "POLICY" -> why
            else -> "offline" // offline, not validated, switching networks
        }
    }

    /** Waiting order, as the dispatcher takes them. */
    val queueOrder: Comparator<Download> = compareByDescending<Download> { it.priority }.thenBy { it.sortIndex }.thenBy { it.queuedAt }.thenBy { it.id }

    /** Place of each queued row, from 1. */
    fun queuePositions(all: List<Download>): Map<Long, Int> =
        all.filter { it.state == State.QUEUED || it.state == State.WAITING_SLOT }.sortedWith(queueOrder)
            .withIndex().associate { (i, d) -> d.id to i + 1 }

    fun row(d: Download, live: Live?, queuePos: Int?): DlRow {
        val running = d.state.holdsSlot
        val l = live?.takeIf { running }
        val args = args(d.errorArgs)
        val done = l?.doneBytes ?: d.downloadedBytes
        val errorId = args["errorId"] ?: d.subState?.takeIf { it.startsWith("E-") }
        return DlRow(
            id = d.id, type = DlType.entries[d.type.ordinal], state = state(d.state), kind = kind(d.kind), name = d.finalName,
            totalBytes = d.totalSize, doneBytes = done, speed = l?.speed ?: 0, etaSec = l?.etaSec ?: -1,
            percent = (l?.permille?.takeIf { it >= 0 } ?: when {
                d.state == State.COMPLETED -> 1000
                d.totalSize > 0 -> (done * 1000 / d.totalSize).toInt().coerceIn(0, 1000)
                else -> -1
            }).toLong(),
            addedAt = d.addedAt, host = host(d.url), canResume = d.resumable != false, wifiOnly = d.wifiOnly == true,
            scheduled = d.scheduled, errorId = errorId, errorArgs = (args - "errorId" - "why").ifEmpty { null },
            waitReason = waitReason(d, args["why"]), queuePos = queuePos?.toLong(), retryAt = d.retryAt, startAt = d.startAt,
            completedAt = d.completedAt, mime = d.mimeType, torrent = TorrentStates.of(d),
            fill = if (d.state == State.DOWNLOADING || d.state == State.PAUSED) LiveParts.fill(d.id) else null,
        )
    }

    fun host(url: String): String = runCatching { URI(url).host }.getOrNull().orEmpty()

    /** The same rule as `tabMatches` in Dart. [missing] holds the finished rows whose file is gone. */
    fun inTab(tab: ListTab, d: Download, missing: Set<Long>): Boolean = when (tab) {
        ListTab.ALL -> true
        ListTab.DOWNLOADING -> d.state.holdsSlot || d.state == State.RETRYING
        ListTab.QUEUED -> d.state in setOf(State.QUEUED, State.SCHEDULED, State.WAITING_NETWORK, State.WAITING_SLOT, State.PAUSED)
        ListTab.PAUSED -> d.state == State.PAUSED
        ListTab.FINISHED -> d.state == State.COMPLETED
        ListTab.FAILED -> d.state == State.FAILED || d.state == State.NEEDS_ACTION
        ListTab.SCHEDULED -> d.scheduled
        ListTab.MISSING -> d.id in missing
    }

    fun counts(all: List<Download>, totalSpeed: Long, missing: Set<Long>): DlCounts =
        DlCounts(ListTab.entries.associateWith { t -> all.count { inTab(t, it, missing) }.toLong() }, totalSpeed)

    /** The rows of one list, filtered and in order. */
    fun list(all: List<Download>, q: DlQuery, missing: Set<Long>): List<Download> {
        val text = q.text.orEmpty().trim()
        val order: Comparator<Download> = when (q.sort) {
            SortBy.NEWEST -> compareByDescending<Download> { it.addedAt }.thenBy { it.id }
            SortBy.OLDEST -> compareBy<Download> { it.addedAt }.thenBy { it.id }
            SortBy.NAME -> compareBy<Download> { it.finalName.lowercase() }.thenBy { it.id }
            SortBy.SIZE -> compareByDescending<Download> { it.totalSize }.thenBy { it.id }
            SortBy.CUSTOM -> queueOrder
        }
        return all.filter { d ->
            inTab(q.tab, d, missing) && (q.kinds.isEmpty() || kind(d.kind) in q.kinds) &&
                (!q.onlyErrors || d.state == State.FAILED || d.state == State.NEEDS_ACTION) &&
                (text.isEmpty() || d.finalName.contains(text, true) || d.url.contains(text, true))
        }.sortedWith(order)
    }

    /** The pieces of a stream per track, squeezed into at most 48 cells of how full each is. Init sections aren't counted. */
    fun tracks(segments: List<Segment>, plan: StreamPlan?): List<TrackInfo> =
        segments.filter { it.seq >= 0 }.groupBy { it.trackId }.toSortedMap(compareByDescending<String> { it == "video" }.thenBy { it })
            .map { (track, list) ->
                val pieces = list.sortedBy { it.seq }
                val n = minOf(48, pieces.size)
                val cells = ByteArray(n) { i ->
                    val cell = pieces.subList(i * pieces.size / n, (i + 1) * pieces.size / n)
                    (cell.count { it.status == "DONE" } * 100 / cell.size).toByte()
                }
                val role = if (track.startsWith("sub:")) "subtitle" else track
                val label = when (role) {
                    "video" -> plan?.qualityLabel
                    "audio" -> plan?.audioLabel
                    else -> track.split('|').getOrNull(1)
                }.orEmpty()
                TrackInfo(
                    role, label, pieces.sumOf { if (it.status == "DONE") it.size.coerceAtLeast(0) else it.receivedBytes },
                    pieces.count { it.status == "DONE" }.toLong(), pieces.size.toLong(), cells,
                )
            }
}
