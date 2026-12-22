package com.grs.trawl.engine

import com.grs.trawl.data.State
import com.grs.trawl.data.State.*

/** One event per row of the transition table, study 04 section 1.1. The number is the row number. */
enum class Event(val row: Int) {
    Enqueue(1), EnqueueScheduled(2), ConstraintsFail(3), NoSlot(4), SlotFree(5), WindowOpens(6), WindowCloses(7),
    ProbeOk(8), ProbeHtml(9), ProbeRejected(10), Probe404(11), ProbeTransient(12), ProbeNoSpace(13),
    PartTransient(14), RetryTimer(15), RetryExhausted(16), ConstraintLost(17), RejectedMid(18), FileChanged(19),
    NonResumablePause(20), DiskFull(21), FolderLost(22), WriteError(23), UserPause(24), UserStart(25),
    DoneNoChecksum(26), DoneChecksum(27), VerifyOk(28), VerifyMismatch(29), StreamAllOk(30), StreamMissing(31),
    MergeOk(32), MergeFail(33), UserRemove(34), ProcessDeath(35), RecoverRunning(36), RecoverPhase(37),
}

/** [from] null means "no row yet". A row with several targets lets the caller choose one of [to]. */
class Transition(val event: Event, val from: Set<State?>, val to: Set<State>)

/**
 * The state table as a pure function. Rulings from plan.md section 9 applied: a wrong checksum ends as Failed
 * (E-15), not NeedsUserAction. Row 5 also starts from Queued, as the diagram shows.
 */
object StateMachine {
    private fun t(e: Event, from: Set<State?>, vararg to: State) = Transition(e, from, to.toSet())

    val table: List<Transition> = listOf(
        t(Event.Enqueue, setOf(null), QUEUED),
        t(Event.EnqueueScheduled, setOf(null), SCHEDULED),
        t(Event.ConstraintsFail, setOf(QUEUED, SCHEDULED, WAITING_SLOT, RETRYING, PAUSED), WAITING_NETWORK),
        // Start now (R-Q-1) bumps a running download to WaitingForSlot, so NoSlot also starts from PROBING and DOWNLOADING.
        t(Event.NoSlot, setOf(QUEUED, WAITING_NETWORK, RETRYING, PROBING, DOWNLOADING), WAITING_SLOT),
        t(Event.SlotFree, setOf(QUEUED, WAITING_SLOT, WAITING_NETWORK), PROBING, DOWNLOADING),
        t(Event.WindowOpens, setOf(SCHEDULED), QUEUED),
        // A held download that has not started yet (Queued, WaitingForNetwork) also goes back to Scheduled.
        t(Event.WindowCloses, setOf(DOWNLOADING, PROBING, RETRYING, WAITING_SLOT, QUEUED, WAITING_NETWORK), SCHEDULED),
        t(Event.ProbeOk, setOf(PROBING), DOWNLOADING),
        t(Event.ProbeHtml, setOf(PROBING), NEEDS_ACTION),
        t(Event.ProbeRejected, setOf(PROBING), NEEDS_ACTION),
        t(Event.Probe404, setOf(PROBING), FAILED),
        t(Event.ProbeTransient, setOf(PROBING), RETRYING),
        t(Event.ProbeNoSpace, setOf(PROBING), NEEDS_ACTION),
        t(Event.PartTransient, setOf(DOWNLOADING), RETRYING, DOWNLOADING),
        t(Event.RetryTimer, setOf(RETRYING), WAITING_SLOT, PROBING, DOWNLOADING),
        t(Event.RetryExhausted, setOf(RETRYING), FAILED),
        t(Event.ConstraintLost, setOf(DOWNLOADING, PROBING, RETRYING), WAITING_NETWORK),
        t(Event.RejectedMid, setOf(DOWNLOADING), NEEDS_ACTION),
        t(Event.FileChanged, setOf(DOWNLOADING, PROBING), NEEDS_ACTION),
        t(Event.NonResumablePause, setOf(DOWNLOADING), PAUSED),
        t(Event.DiskFull, setOf(DOWNLOADING), NEEDS_ACTION),
        t(Event.FolderLost, setOf(DOWNLOADING), NEEDS_ACTION),
        t(Event.WriteError, setOf(DOWNLOADING), PAUSED),
        // Also from the two last phases (not in the study): they can take minutes, and resume runs them again.
        t(Event.UserPause, setOf(DOWNLOADING, PROBING, RETRYING, WAITING_SLOT, WAITING_NETWORK, QUEUED, SCHEDULED, VERIFYING, MERGING), PAUSED),
        t(Event.UserStart, setOf(PAUSED, FAILED, NEEDS_ACTION), QUEUED),
        t(Event.DoneNoChecksum, setOf(DOWNLOADING), MERGING),
        // A torrent is also checked against the files it already has, before or during a download.
        t(Event.DoneChecksum, setOf(DOWNLOADING, PROBING), VERIFYING),
        t(Event.VerifyOk, setOf(VERIFYING), MERGING, DOWNLOADING),
        t(Event.VerifyMismatch, setOf(VERIFYING), FAILED),
        t(Event.StreamAllOk, setOf(DOWNLOADING), MERGING),
        t(Event.StreamMissing, setOf(DOWNLOADING), NEEDS_ACTION, FAILED),
        t(Event.MergeOk, setOf(MERGING), COMPLETED),
        t(Event.MergeFail, setOf(MERGING), NEEDS_ACTION, FAILED, COMPLETED),
        t(Event.UserRemove, State.entries.filter { it != REMOVED }.toSet(), REMOVED),
        t(Event.ProcessDeath, setOf(PROBING, DOWNLOADING, RETRYING, VERIFYING, MERGING), PROBING, DOWNLOADING, RETRYING, VERIFYING, MERGING),
        t(Event.RecoverRunning, setOf(PROBING, DOWNLOADING, RETRYING), QUEUED),
        t(Event.RecoverPhase, setOf(VERIFYING, MERGING), VERIFYING, MERGING),
    )

    private val byEvent = table.associateBy { it.event }

    /**
     * The state after [event] from [from], or null when the table forbids it. [choice] picks the target of a row
     * with several; without it a row with one target is taken, and a row with several is refused.
     * Process death and the verify/merge recovery stay in the same state.
     */
    fun next(from: State?, event: Event, choice: State? = null): State? {
        val row = byEvent.getValue(event)
        if (from !in row.from) return null
        if (event == Event.ProcessDeath || event == Event.RecoverPhase) return from
        if (choice != null) return choice.takeIf { it in row.to }
        return row.to.singleOrNull()
    }

    fun allowed(from: State?, event: Event, to: State?): Boolean =
        to != null && next(from, event, to) == to

    /** Is there any row of the table that leads from [from] to [to]? The same state is always fine. */
    fun canGo(from: State?, to: State): Boolean = from == to || table.any { from in it.from && to in it.to && it.event != Event.ProcessDeath && it.event != Event.RecoverPhase } ||
        (from in setOf(VERIFYING, MERGING) && to in setOf(VERIFYING, MERGING))
}
