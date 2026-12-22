package com.grs.trawl.system

import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.Constraints
import com.grs.trawl.engine.Settings
import com.grs.trawl.torrent.TorrentStates

/** Which downloads keep the process alive, how, and with which locks. Plain functions. */
object Policy {
    /** Rows that run now or will without anyone's help, so they need a host. */
    fun wants(d: Download): Boolean = downloading(d) || TorrentStates.isSharing(d)

    /** [wants] without torrents that only share. */
    fun downloading(d: Download): Boolean =
        d.state.holdsSlot || d.state == State.QUEUED || d.state == State.WAITING_SLOT || d.state == State.RETRYING

    /** A host stays for a row that waits for the network: the job's network rule brings the process back. */
    fun keeps(d: Download): Boolean = wants(d) || d.state == State.WAITING_NETWORK

    /** `q.finishAction`, once nothing downloads any more. Never from the screen, never while a torrent is sharing. */
    fun closes(rows: List<Download>, s: Settings, onScreen: Boolean): Boolean =
        s.string("q.finishAction") == "close" && !onScreen && rows.none { keeps(it) }

    /** Transfer jobs from Android 14; the dataSync service before that, and when a job is refused. */
    fun useJobs(sdk: Int, refused: Boolean): Boolean = sdk >= 34 && !refused

    data class JobNet(val unmetered: Boolean, val notRoaming: Boolean)

    /** The job's network rule, the same as the engine's own (`Constraints.check`). */
    fun jobNet(d: Download, s: Settings): JobNet {
        if (TorrentStates.isSharing(d)) return JobNet(unmetered = TorrentStates.sharing[d.id] == true, notRoaming = !s.bool("net.roaming"))
        val anyNetwork = "mobileData" in Constraints.overrides(d)
        val wifi = !anyNetwork && ((d.wifiOnly ?: s.bool("net.wifiOnly")) ||
            (d.scheduled && s.bool("q.schedule.enabled") && s.bool("q.schedule.wifiOnly")))
        return JobNet(unmetered = wifi, notRoaming = !anyNetwork && !s.bool("net.roaming"))
    }

    data class Locks(val cpu: Boolean, val wifi: Boolean)

    /** Held only while bytes move: from the network, or on disk while a file is checked or joined. */
    fun locks(rows: List<Download>, lastByteAt: Long, now: Long, keepAwake: Boolean): Locks {
        val receiving = now - lastByteAt < IDLE_MS && rows.any { it.state == State.DOWNLOADING || it.state == State.PROBING || TorrentStates.isSharing(it) }
        val disk = rows.any { it.state == State.VERIFYING || it.state == State.MERGING }
        return Locks(cpu = keepAwake && (receiving || disk), wifi = keepAwake && receiving)
    }

    const val IDLE_MS = 5000L

    enum class Path { ALARM, WORK }

    /** An exact alarm when Android allows it and it is wanted or nothing else is sure to start; else WorkManager. */
    fun schedulePath(exactAllowed: Boolean, exactWanted: Boolean, batteryUnrestricted: Boolean): Path =
        if (exactAllowed && (exactWanted || !batteryUnrestricted)) Path.ALARM else Path.WORK
}
