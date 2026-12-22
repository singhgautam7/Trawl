package com.grs.trawl.system

import com.grs.trawl.channel.Rows
import com.grs.trawl.data.Download
import com.grs.trawl.data.State
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.Settings
import com.grs.trawl.torrent.TorrentStates

/** What a tap or a button does. [ActionReceiver] carries out all but the screen ones. */
enum class Act(val label: String) {
    PAUSE("Pause"), RESUME("Resume"), CANCEL("Cancel"), PAUSE_ALL("Pause all"), STOP_ALL("Stop all"), RESUME_ALL("Resume all"),
    RETRY("Retry"), FIX("Fix"), MOBILE_ONCE("Use mobile data once"), RESUME_ANYWAY("Resume anyway"), CONTINUE("Continue"),
    OPEN_FILE("Open"), SHARE("Share"), OPEN_APP("Open Trawl"),
}

enum class Channel { PROGRESS, RESULTS, WAITING }

/** A button, and the downloads it is for. */
data class Button(val act: Act, val ids: List<Long> = emptyList())

/** One notification, before Android gets it. [id] is the download it belongs to, when there is one. */
data class Notice(
    val channel: Channel,
    val title: String,
    val text: String = "",
    val buttons: List<Button> = emptyList(),
    val id: Long? = null,
    /** 0 to 1000; -1 is unknown size; null shows no bar. */
    val permille: Int? = null,
    /** Where a tap goes: a `LaunchAction` kind. */
    val open: String = "downloads",
)

/** What every notification says, from rows and `nt.*` settings. No Android here, so it is tested as plain code. */
object Notices {
    private val URL = Regex("""[a-z][a-z0-9+.-]*://\S+""", RegexOption.IGNORE_CASE)

    /** A link never reaches a notification (hard rule 10). */
    fun clean(s: String) = URL.replace(s, "link")

    fun running(rows: List<Download>) = rows.filter { it.state.holdsSlot }

    private fun buttons(s: Settings, vararg b: Button) = if (s.bool("nt.actions")) b.toList() else emptyList()

    private fun count(n: Int, one: String, many: String = one + "s") = "$n ${if (n == 1) one else many}"

    fun summary(rows: List<Download>, live: Map<Long, Live>, s: Settings): Notice {
        val running = running(rows)
        val queued = rows.count { it.state == State.QUEUED || it.state == State.WAITING_SLOT || it.state == State.RETRYING }
        val broken = rows.count { it.state == State.NEEDS_ACTION || it.state == State.FAILED }
        val finished = rows.count { it.state == State.COMPLETED }
        val speed = running.sumOf { live[it.id]?.speed ?: 0 }
        val shared = rows.count(TorrentStates::isSharing)
        val title = when {
            running.isEmpty() && shared > 0 -> "Sharing"
            running.isNotEmpty() -> "${running.size} downloading, ${Format.speed(speed)}"
            rows.any { it.state == State.WAITING_NETWORK } -> "Waiting to download"
            else -> "Starting downloads"
        }
        val detail = if (!s.bool("nt.detail")) "" else listOfNotNull(
            "$queued queued".takeIf { queued > 0 }, (if (broken == 1) "1 needs a fix" else "$broken need a fix").takeIf { broken > 0 }, "$finished finished".takeIf { finished > 0 },
        ).joinToString(", ")
        val ids = running.map { it.id }
        val sized = running.filter { it.totalSize > 0 }
        val total = sized.sumOf { it.totalSize }
        val done = sized.sumOf { live[it.id]?.doneBytes ?: it.downloadedBytes }
        return Notice(
            Channel.PROGRESS, title, detail,
            if (ids.isEmpty()) emptyList() else buttons(s, Button(Act.PAUSE_ALL), Button(Act.STOP_ALL)),
            permille = if (total > 0) (done * 1000 / total).toInt().coerceIn(0, 1000) else null,
        )
    }

    /** "63% · 8.4 MB/s · 4 min left". */
    fun progress(d: Download, live: Live?, s: Settings): Notice {
        if (TorrentStates.isSharing(d)) {
            val up = TorrentStates.live[d.id]?.upSpeed ?: 0
            return Notice(Channel.PROGRESS, clean(d.finalName), "Sharing · ${Format.speed(up)}", id = d.id, open = "download")
        }
        val done = live?.doneBytes ?: d.downloadedBytes
        val permille = when {
            d.totalSize > 0 -> (done * 1000 / d.totalSize).toInt().coerceIn(0, 1000)
            else -> live?.permille?.takeIf { it >= 0 } ?: -1
        }
        val pct = if (permille >= 0) "${permille / 10}%" else Format.bytes(done)
        val text = when (d.state) {
            State.PROBING -> "Connecting"
            State.VERIFYING -> "Checking the file"
            State.MERGING -> "Putting the file in place"
            else -> if (!d.state.holdsSlot) "Waiting · $pct" else listOfNotNull(pct, live?.let { Format.speed(it.speed) }, live?.let { Format.timeLeft(it.etaSec) }?.ifEmpty { null }).joinToString(" · ")
        }
        return Notice(
            Channel.PROGRESS, clean(d.finalName), text, buttons(s, Button(Act.PAUSE, listOf(d.id)), Button(Act.CANCEL, listOf(d.id))),
            id = d.id, permille = permille, open = "download",
        )
    }

    /** Paused from a notification: the way back, without the app. */
    fun paused(rows: List<Download>, each: Boolean, s: Settings): List<Notice> = when {
        rows.isEmpty() -> emptyList()
        each -> rows.map { d ->
            val pct = if (d.totalSize > 0) " · ${d.downloadedBytes * 100 / d.totalSize}%" else ""
            Notice(Channel.PROGRESS, clean(d.finalName), "Paused$pct", buttons(s, Button(Act.RESUME, listOf(d.id)), Button(Act.CANCEL, listOf(d.id))), d.id, open = "download")
        }
        else -> listOf(
            Notice(
                Channel.PROGRESS, "${rows.size} paused", if (rows.size == 1) clean(rows[0].finalName) else "",
                buttons(s, Button(Act.RESUME_ALL, rows.map { it.id }), Button(Act.STOP_ALL)),
            ),
        )
    }

    /** The notification for a row that has just changed to its state, or null when there is nothing to say. */
    fun result(d: Download, s: Settings): Notice? {
        if (!s.bool("nt.enabled")) return null
        val ids = listOf(d.id)
        val args = Rows.args(d.errorArgs)
        val name = clean(d.finalName)
        return when (d.state) {
            State.COMPLETED -> if (s.string("nt.clearFinished") == "now") null else Notice(
                Channel.RESULTS, "Finished: $name", if (d.totalSize >= 0) Format.bytes(d.totalSize) else "",
                listOf(Button(Act.OPEN_FILE, ids), Button(Act.SHARE, ids)), d.id, open = "download",
            )
            State.FAILED, State.NEEDS_ACTION -> {
                val error = args["errorId"] ?: d.subState
                val words = ErrorWords.of(if (error == "MOBILE_ASK") "E-47" else error)
                val message = clean(ErrorWords.fill(words.message, args))
                val retry = Button(Act.RETRY, ids).takeIf { d.state == State.FAILED }
                Notice(Channel.RESULTS, "Failed: $name", message, listOfNotNull(Button(Act.FIX, ids), retry), d.id, open = "fix")
            }
            State.WAITING_NETWORK -> if (d.subState != "WIFI_ONLY" && d.subState != "ROAMING") null else Notice(
                Channel.WAITING, ErrorWords.of("E-02").title, name, listOf(Button(Act.MOBILE_ONCE, ids)), d.id, open = "download",
            )
            else -> null
        }
    }

    fun allDone(files: Int, bytes: Long, s: Settings): Notice? =
        if (!s.bool("nt.enabled") || !s.bool("nt.allDone") || files < 2) null else Notice(
            Channel.RESULTS, "Everything is done", "${count(files, "download")} finished, ${Format.bytes(bytes)}", listOf(Button(Act.OPEN_APP)),
        )

    /** One notice for all downloads held back by the battery, and one for a full disk. */
    fun battery(rows: List<Download>, s: Settings): Notice? {
        val held = rows.filter { it.state == State.WAITING_NETWORK && it.subState == "POLICY" && Rows.args(it.errorArgs)["why"].let { w -> w == "battery" || w == "saver" } }
        if (held.isEmpty() || !s.bool("nt.enabled")) return null
        return Notice(Channel.WAITING, "Paused to save battery.", "Resumes when you charge.", listOf(Button(Act.RESUME_ANYWAY, held.map { it.id })))
    }

    fun noSpace(rows: List<Download>, s: Settings): Notice? {
        val full = rows.filter { it.state == State.NEEDS_ACTION && it.subState == "STORAGE_FULL" }
        if (full.isEmpty() || !s.bool("nt.enabled")) return null
        return Notice(
            Channel.RESULTS, ErrorWords.of("E-03").title, "${count(full.size, "download")} paused.",
            listOf(Button(Act.FIX, listOf(full[0].id))), full[0].id, open = "fix",
        )
    }

    /** Android would not let Trawl work in the background: [error] is E-45 (time limit) or E-46 (refused start). */
    fun held(error: String): Notice = ErrorWords.of(error).let {
        Notice(Channel.WAITING, if (error == "E-45") it.title else "Tap to start", it.message, listOf(Button(Act.CONTINUE)))
    }

    fun restarted(count: Int): Notice =
        Notice(Channel.WAITING, "${count(count, "download was", "downloads were")} interrupted", "Your phone restarted.", listOf(Button(Act.RESUME_ALL)))
}
