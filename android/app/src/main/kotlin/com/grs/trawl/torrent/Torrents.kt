package com.grs.trawl.torrent

import android.content.Context
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.channel.TorrentLive
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.State
import com.grs.trawl.data.Torrent
import com.grs.trawl.engine.Constraints
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.RunnerHost
import com.grs.trawl.engine.SavedFile
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.engine.WorkFile
import com.grs.trawl.files.Kinds
import com.grs.trawl.files.Names
import com.grs.trawl.streams.Placing
import com.grs.trawl.system.Hosting
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Request
import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.Priority
import org.libtorrent4j.TcpEndpoint
import org.libtorrent4j.TorrentFlags
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.TorrentInfo
import org.libtorrent4j.TorrentStatus
import org.libtorrent4j.Vectors
import org.libtorrent4j.swig.error_code
import org.libtorrent4j.swig.libtorrent

/** The waits of the torrent code, so that tests need not wait them out. */
data class TorrentTimes(
    val metadataMs: Long = 120_000,
    val quietMs: Long = 600_000,
    /** A kill loses at most this much. */
    val saveMs: Long = 10_000,
    val tickMs: Long = 500,
    val shareMs: Long = 1_000,
)

/** One file of a torrent. [path] is clean and includes the torrent's folder when there are several files. */
internal class Item(val index: Int, val path: List<String>, val raw: String, val size: Long, val pad: Boolean)

/** The torrent's files with clean paths. E-58 when one of them would leave its folder. */
internal fun items(info: TorrentInfo, keepEmoji: Boolean): List<Item> = info.files().let { f ->
    (0 until f.numFiles()).map {
        val pad = f.padFileAt(it)
        val raw = f.filePath(it)
        Item(it, if (pad) emptyList() else safePath(raw, keepEmoji) ?: throw TrawlError("E-58"), raw, f.fileSize(it), pad)
    }
}

internal fun torrentName(info: TorrentInfo, files: List<Item>, keepEmoji: Boolean): String {
    val real = files.filterNot { it.pad }
    return real.singleOrNull()?.path?.last() ?: Names.sanitise(info.name(), keepEmoji)
}

/** 0, 1 or 2 per file. */
internal fun priorities(t: Torrent, files: List<Item>): IntArray {
    val saved = t.priorities.split(',').mapNotNull { it.toIntOrNull() }
    return IntArray(files.size) { if (files[it].pad) 0 else saved.getOrNull(it) ?: 1 }
}

internal fun libPriorities(p: IntArray): Array<Priority> = Array(p.size) {
    when (p[it]) { 0 -> Priority.IGNORE; 2 -> Priority.TOP_PRIORITY; else -> Priority.DEFAULT }
}

/** The running torrents: the download runner, sharing and clean-up. Nothing here needs Flutter. */
internal class Torrents(private val context: Context, val core: Core) {
    val times get() = torrentTimes

    val session = TorrentSession(core)
    private val dao = core.db.torrents()
    private val settings = core.settings
    private val rows = Mutex()

    private val sharing = Mutex()
    private val shareWake = Channel<Unit>(Channel.CONFLATED)
    private val retryMove = ConcurrentHashMap<Long, Long>()

    val enabled get() = settings.bool("tr.enabled")
    private val keepEmoji get() = settings.bool("fs.keepEmoji")
    private fun now() = System.currentTimeMillis()

    /**
     * libtorrent needs plain paths, so data is kept here until it is put in place. Internal storage: libtorrent's
     * mapped files never pass through Android's FUSE layer, and nothing here goes into a cloud backup.
     */
    fun privateDir(hash: String) = File(context.noBackupFilesDir, "torrents/$hash")

    /** What removing a row has to know after the database has forgotten it. */
    private fun notes(id: Long) = File(context.filesDir, "torrent-notes/$id")

    fun note(id: Long, hash: String) {
        File(notes(id).apply { mkdirs() }, "hash").writeText(hash)
    }

    suspend fun edit(id: Long, change: (Torrent) -> Torrent): Torrent? = rows.withLock {
        dao.get(id)?.let { old -> change(old).also { dao.update(it) } }
    }

    fun limits(t: Torrent) = Limits(
        t.seedEnabled ?: settings.bool("tr.seed"),
        t.seedRatio ?: settings.string("tr.seedRatio").toDoubleOrNull() ?: 0.0,
        t.seedMinutes ?: settings.long("tr.seedMinutes"),
        t.seedWifiOnly ?: settings.bool("tr.seedWifiOnly"),
    )

    private fun ratio(uploaded: Long, size: Long) = if (size > 0) uploaded.toDouble() / size else 0.0

    // ── adding to libtorrent ─────────────────────────────────────────────

    fun params(t: Torrent, magnet: String): AddTorrentParams {
        val resume = t.resume?.let {
            val failed = error_code()
            val read = libtorrent.read_resume_data_ex(Vectors.bytes2byte_vector(it), failed)
            AddTorrentParams(read).takeIf { failed.value() == 0 }
        }
        val atp = resume ?: AddTorrentParams.parseMagnetUri(magnet)
        if (atp.torrentInfo?.isValid != true) t.metadata?.let { atp.torrentInfo = TorrentInfo(it) }
        atp.savePath = privateDir(t.infoHash).apply { mkdirs() }.path
        val trackers = t.trackers.lines().filter { it.isNotBlank() }
        if (trackers.isNotEmpty()) {
            atp.trackers = trackers
            atp.trackerTiers = trackers.indices.toList()
        }
        var flags = atp.flags.and_(
            TorrentFlags.AUTO_MANAGED.or_(TorrentFlags.PAUSED).or_(TorrentFlags.STOP_WHEN_READY).or_(TorrentFlags.UPLOAD_MODE)
                .or_(TorrentFlags.SEQUENTIAL_DOWNLOAD).inv(),
        )
        if (t.sequential) flags = flags.or_(TorrentFlags.SEQUENTIAL_DOWNLOAD)
        if (t.isPrivate) flags = flags.or_(TorrentFlags.DISABLE_DHT).or_(TorrentFlags.DISABLE_PEX).or_(TorrentFlags.DISABLE_LSD)
        if ("pex" !in settings.list("tr.discovery")) flags = flags.or_(TorrentFlags.DISABLE_PEX)
        atp.flags = flags
        magnetPeers(magnet).mapNotNull { (host, port) -> runCatching { TcpEndpoint(host, port) }.getOrNull() }
            .takeIf { it.isNotEmpty() }?.let { atp.peers(it) }
        atp.torrentInfo?.takeIf { it.isValid && t.priorities.isNotEmpty() }?.let { info ->
            atp.filePriorities(libPriorities(priorities(t, items(info, keepEmoji))))
        }
        atp.maxConnections = settings.int("tr.maxPerTorrent")
        return atp
    }

    /** The torrent file for what libtorrent has: its info dictionary and [trackers]. */
    fun torrentFile(info: TorrentInfo, trackers: List<String>): ByteArray {
        val atp = AddTorrentParams()
        atp.torrentInfo = info
        atp.infoHashes = info.infoHashes()
        val raw = Bencode.parse(AddTorrentParams.writeResumeDataBuf(atp))?.second ?: throw TrawlError("E-58")
        return Bencode.torrentFile(raw, trackers)
    }

    /** `tr.defaultTrackers` and the fetched list, for a new torrent that is not private. */
    fun extraTrackers(): List<String> {
        val list = if (settings.string("tr.trackerListUrl").isEmpty()) "" else runCatching { listFile.readText() }.getOrDefault("")
        return trackerLines(settings.string("tr.defaultTrackers") + "\n" + list)
    }

    private val listFile get() = File(context.filesDir, "torrent-trackers.txt")

    /** Weekly, and only when an address is set. */
    fun refreshTrackerList() {
        val url = settings.string("tr.trackerListUrl")
        if (url.isEmpty() || !enabled || now() - listFile.lastModified() < WEEK_MS) return
        Graph.scope.launch(kotlinx.coroutines.Dispatchers.IO) {
            runCatching {
                core.clients.client().newBuilder().followRedirects(true).followSslRedirects(true).build()
                    .newCall(Request.Builder().url(url).header("User-Agent", core.clients.userAgent(null)).build()).execute().use { r ->
                        val body = r.body.source().apply { request(MAX_LIST + 1) }.buffer
                        if (r.isSuccessful && body.size <= MAX_LIST) listFile.writeText(trackerLines(body.readUtf8()).joinToString("\n"))
                    }
            }
        }
    }

    // ── the download ─────────────────────────────────────────────────────

    suspend fun run(download: Download, host: RunnerHost) {
        if (!enabled) throw TrawlError("E-35", mapOf("scheme" to "magnet"))
        val id = download.id
        // A row without a torrent entry (restored from a backup) starts again from its magnet link.
        val t = dao.get(id) ?: rows.withLock {
            val hash = magnetHash(download.url) ?: throw TrawlError("E-58")
            if (dao.byHash(hash) != null) throw TrawlError("E-58")
            Torrent(id, hash, sequential = settings.bool("tr.sequential"), trackers = magnetTrackers(download.url).joinToString("\n"))
                .also { dao.insert(it) }
        }
        note(id, t.infoHash)
        if (download.state != State.MERGING) download(id, t.infoHash, host)
        try {
            finish(id, host)
        } catch (e: Throwable) {
            withContext(NonCancellable) { session.release(t.infoHash, "share") }
            throw e
        }
    }

    private suspend fun download(id: Long, hash: String, host: RunnerHost) {
        session.errors.remove(hash)
        val entry = dao.get(id)!!
        val handle = session.acquire(hash, "run") { params(entry, core.engine.row(id)!!.url) }
        val started = now()
        var ready = false
        var complete = false
        var saved = now()
        var savedDone = -1L
        var seen = 0L
        var movedAt = now()
        var limit = -1L
        try {
            while (!complete) {
                session.errors[hash]?.let { throw TrawlError(it) }
                if (!handle.isValid) throw TrawlError("E-60")
                val row = core.engine.row(id) ?: throw CancellationException("removed")
                val status = handle.status()
                val own = row.speedLimit ?: 0
                if (own != limit) {
                    handle.downloadLimit = own.coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
                    limit = own
                }
                if (!status.hasMetadata()) {
                    if (now() - started >= times.metadataMs) throw TrawlError("E-55")
                    TorrentStates.live[id] = live(status, dao.get(id)!!, 0, gettingInfo = true, quiet = false)
                    host.progress(Live(id, 0, 0, -1, -1))
                    delay(times.tickMs)
                    continue
                }
                if (!ready) {
                    onMetadata(id, host, handle)
                    ready = true
                    continue
                }
                val t = dao.get(id)!!
                val info = handle.torrentFile()
                val wanted = priorities(t, items(info, keepEmoji))
                val files = info.files()
                // Whole pieces only, so a finished file is a checked file.
                val progress = handle.fileProgress(TorrentHandle.PIECE_GRANULARITY)
                var total = 0L
                var done = 0L
                for (i in wanted.indices) if (wanted[i] > 0) {
                    total += files.fileSize(i)
                    done += progress.getOrElse(i) { 0 }
                }
                val state = status.state()
                val checking = state == TorrentStatus.State.CHECKING_FILES
                val settled = !checking && state != TorrentStatus.State.CHECKING_RESUME_DATA
                complete = settled && status.isFinished && done >= total
                if (checking) host.setState(State.VERIFYING) else if (settled) host.setState(State.DOWNLOADING)
                val speed = status.downloadPayloadRate().toLong()
                if (done != seen || checking) { seen = done; movedAt = now() }
                val quiet = status.numPeers() == 0 && now() - movedAt >= times.quietMs
                TorrentStates.live[id] = live(status, t, total, gettingInfo = false, quiet = quiet)
                if (row.totalSize != total) host.update { it.copy(totalSize = total) }
                val permille = if (checking) (status.progress() * 1000).toInt() else if (total > 0) (done * 1000 / total).toInt() else 1000
                host.progress(Live(id, done, speed, if (speed > 0) (total - done) / speed else -1, permille.coerceIn(0, 1000)))
                if (!complete && now() - saved >= times.saveMs && done != savedDone && settled) {
                    save(id, handle)
                    host.checkpoint(emptyList(), done)
                    session.saveState()
                    saved = now()
                    savedDone = done
                }
                if (complete) {
                    host.checkpoint(emptyList(), done)
                    // Held for sharing before "run" lets go, so the peers stay.
                    if (!limits(t).reached(status.allTimeUpload(), total, t.sharedMs)) session.acquire(hash, "share") { params(t, row.url) }
                } else delay(times.tickMs)
            }
        } finally {
            withContext(NonCancellable) {
                if (handle.isValid) {
                    if (!complete) handle.pause()
                    save(id, handle)
                }
                session.release(hash, "run")
                TorrentStates.live.remove(id)
            }
        }
    }

    private fun live(status: TorrentStatus, t: Torrent, size: Long, gettingInfo: Boolean, quiet: Boolean) = limits(t).let {
        TorrentLive(
            status.numPeers().toLong(), status.numSeeds().toLong(), status.uploadPayloadRate().toLong(), ratio(status.allTimeUpload(), size),
            false, if (it.enabled) it.ratio else 0.0, gettingInfo, quiet,
        )
    }

    /** Writes resume data and what a paused row still shows. */
    suspend fun save(id: Long, handle: TorrentHandle) {
        val hash = dao.get(id)?.infoHash ?: return
        val data = session.resumeData(hash)
        if (!handle.isValid) return
        val status = handle.status(TorrentHandle.QUERY_PIECES)
        val done = if (status.hasMetadata()) handle.fileProgress(TorrentHandle.PIECE_GRANULARITY).joinToString(",") else ""
        val cells = if (status.hasMetadata()) {
            val pieces = status.pieces()
            val n = handle.torrentFile().numPieces()
            cells(n) { it < pieces.size() && pieces.getBit(it) }
        } else null
        edit(id) {
            it.copy(
                resume = data ?: it.resume, uploaded = maxOf(it.uploaded, status.allTimeUpload()),
                fileDone = done.ifEmpty { it.fileDone }, cells = cells ?: it.cells,
            )
        }
    }

    /** The file list is known: keeps it, names the row and checks there is room. */
    private suspend fun onMetadata(id: Long, host: RunnerHost, handle: TorrentHandle) {
        val info = handle.torrentFile()
        var t = dao.get(id)!!
        val first = t.resume == null || t.metadata == null
        val files = items(info, keepEmoji)
        val wanted = priorities(t, files)
        val private = info.isPrivate
        if (private) handle.setFlags(TorrentFlags.DISABLE_DHT.or_(TorrentFlags.DISABLE_PEX).or_(TorrentFlags.DISABLE_LSD))
        var trackers = t.trackers.lines().filter { it.isNotBlank() }.ifEmpty { handle.trackers().map { it.url() } }
        if (first && !private) {
            val extra = extraTrackers() - trackers.toSet()
            extra.forEach { handle.addTracker(org.libtorrent4j.AnnounceEntry(it)) }
            trackers = trackers + extra
        }
        val metadata = t.metadata ?: torrentFile(info, trackers)
        val learned = t.metadata == null
        t = edit(id) {
            it.copy(metadata = metadata, isPrivate = private, trackers = trackers.joinToString("\n"), priorities = wanted.joinToString(","))
        }!!
        handle.prioritizeFiles(libPriorities(wanted))
        if (settings.bool("tr.firstLast")) for (f in files) if (wanted[f.index] > 0 && f.size > 0) {
            for (at in listOf(0L, f.size - 1)) handle.piecePriority(info.mapFile(f.index, at, 1).piece(), Priority.TOP_PRIORITY)
        }
        val total = files.filter { wanted[it.index] > 0 }.sumOf { it.size }
        val row = host.update {
            val name = if (learned) torrentName(info, files, keepEmoji) else it.finalName
            it.copy(finalName = name, totalSize = total)
        }
        if (Constraints.asksMobile(row, core.conditions.state.value, settings)) throw TrawlError("E-47", mapOf("size" to total.toString()))
        if ("space" !in Constraints.overrides(row)) {
            val dir = privateDir(t.infoHash)
            val need = total - files.sumOf { File(dir, it.raw).takeIf { f -> !it.pad && f.isFile }?.length() ?: 0 }
            val free = dir.apply { mkdirs() }.usableSpace
            if (need > 0 && free < need) throw TrawlError("E-03", mapOf("need" to need.toString(), "free" to free.toString()))
            core.files.checkRoom(row.folderUri, total)
        }
    }

    // ── putting files in place ───────────────────────────────────────────

    /** `fs.moveOnFinish.*` for torrents: the folder they go to once sharing has stopped. */
    private fun moveTarget(): String? = settings.string("fs.moveOnFinish.target")
        .takeIf { it.isNotEmpty() && settings.bool("fs.moveOnFinish.enabled") && settings.bool("fs.moveOnFinish.torrents") }

    private suspend fun finish(id: Long, host: RunnerHost) {
        host.setState(State.MERGING)
        val t = dao.get(id)!!
        val row = core.engine.row(id) ?: throw CancellationException("removed")
        val info = TorrentInfo(t.metadata ?: throw TrawlError("E-40"))
        val files = items(info, keepEmoji)
        val wanted = priorities(t, files)
        val chosen = files.filter { wanted[it.index] > 0 }
        val total = chosen.sumOf { it.size }
        val dir = privateDir(t.infoHash)
        val share = !limits(t).reached(t.uploaded, total, t.sharedMs)
        if (share) session.acquire(t.infoHash, "share") { params(t, row.url) }
        val main = chosen.maxByOrNull { it.size } ?: throw TrawlError("E-58")
        val target = moveTarget()
        if (share && target != null) {
            // Moved only after sharing: until then the row points at the private copy.
            host.update { it.copy(fileUri = "file://" + File(dir, main.raw).path, mimeType = mime(main), totalSize = total, downloadedBytes = total) }
        } else {
            val placed = place(row, chosen, files, target ?: row.folderUri) { done ->
                host.progress(Live(id, total, 0, -1, if (total > 0) (done * 1000 / total).toInt() else 1000))
            }
            host.update {
                it.copy(
                    fileUri = placed.first.uri, finalName = placed.second, folderUri = target ?: it.folderUri,
                    mimeType = mime(main), totalSize = total, downloadedBytes = total,
                )
            }
        }
        val uploaded = ratio(t.uploaded, total)
        if (share) {
            edit(id) { it.copy(sharing = true, sharingSince = now()) }
            TorrentStates.sharing[id] = limits(t).wifiOnly
            TorrentStates.live[id] = TorrentStates.idle(ratio = uploaded).copy(sharing = true, seedRatio = limits(t).ratio)
            shareWake.trySend(Unit)
        } else {
            TorrentStates.live[id] = TorrentStates.idle(ratio = uploaded)
            session.release(t.infoHash, "share")
            dir.deleteRecursively()
        }
    }

    private fun mime(f: Item) = Kinds.mimeForExtension(Names.extension(f.path.last()))

    /**
     * Copies the chosen files into [folder]: one file goes straight in, several keep their folder tree. Returns the
     * biggest file and the name the row gets. A kill at any point leaves neither a second nor a half file ([Placing]).
     */
    private suspend fun place(
        row: Download, chosen: List<Item>, all: List<Item>, folder: String, progress: (Long) -> Unit,
    ): Pair<SavedFile, String> {
        val hash = dao.get(row.id)!!.infoHash
        val notes = notes(row.id).apply { mkdirs() }
        val placing = Placing(core.files, notes)
        val several = all.count { !it.pad } > 1
        var name = row.finalName
        if (several) {
            val kept = File(notes, "root")
            if (kept.exists()) name = kept.readText() else {
                var n = 1
                while (core.files.hasFiles(core.files.child(folder, name))) name = "${row.finalName} (${n++})"
                kept.writeText(name)
            }
        }
        var copied = 0L
        var main: Pair<Long, SavedFile>? = null
        for (f in chosen) {
            var into = folder
            val path = if (several) f.path.drop(1) else listOf(row.finalName)
            if (several) {
                into = core.files.child(folder, name)
                for (part in path.dropLast(1)) into = core.files.child(into, part)
            }
            val output = row.copy(
                folderUri = into, finalName = path.last(), tempName = path.last() + ".trawlpart", fileUri = null, mimeType = null, totalSize = f.size,
            )
            val from = File(privateDir(hash), f.raw)
            val placed = placing.place("f${f.index}", output) { work -> copy(from, f.size, work) { progress(copied + it) } }
            if (placed.size != f.size) {
                placing.discard("f${f.index}")
                throw TrawlError("E-60")
            }
            copied += f.size
            if (main == null || f.size > main.first) main = f.size to placed.file
        }
        val file = main!!.second
        return file to if (several) name else file.name
    }

    private suspend fun copy(from: File, size: Long, to: WorkFile, progress: (Long) -> Unit) {
        if (from.length() < size) throw TrawlError("E-40")
        val buffer = ByteArray(1 shl 18)
        var at = 0L
        from.inputStream().use { input ->
            while (at < size) {
                currentCoroutineContext().ensureActive()
                val n = input.read(buffer, 0, minOf(buffer.size.toLong(), size - at).toInt())
                if (n < 0) throw TrawlError("E-40")
                to.writeAt(at, buffer, n)
                at += n
                progress(at)
            }
        }
        to.setLength(size)
        to.flush()
    }

    // ── sharing ──────────────────────────────────────────────────────────

    fun wakeSharing() {
        shareWake.trySend(Unit)
    }

    suspend fun shareLoop() {
        var last = now()
        while (true) {
            val list = dao.sharing()
            if (list.isEmpty()) {
                if (TorrentStates.sharing.isNotEmpty()) { TorrentStates.sharing.clear(); Hosting.poke() }
                shareWake.receive()
                last = now()
                continue
            }
            val time = now()
            // A fault with one torrent must not end sharing for the rest.
            try {
                shareTick(list, time - last)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                android.util.Log.w("Trawl", "Sharing: ${e.javaClass.simpleName}")
            }
            last = time
            withTimeoutOrNull(times.shareMs) { shareWake.receive() }
        }
    }

    private suspend fun shareTick(list: List<Torrent>, passed: Long) {
        val c = core.conditions.state.value
        val on = list.mapNotNull { t -> core.engine.row(t.downloadId)?.takeIf { it.state == State.COMPLETED }?.let { t to it } }
        val over = on.filter { (t, d) -> limits(t).reached(t.uploaded, d.totalSize, t.sharedMs) || !privateDir(t.infoHash).isDirectory }
        over.forEach { stopSharing(it.first.downloadId) }
        sharing.withLock {
            val rest = (on - over.toSet()).filter { dao.get(it.first.downloadId)?.sharing == true }
            // Why a torrent may not share right now; Wi-Fi alone keeps the process waiting for it.
            fun ready() = enabled && !core.engine.isHeld && c.online && (!settings.bool("tr.seedCharging") || c.charging) &&
                (!c.roaming || c.unmetered || settings.bool("net.roaming"))
            val picked = pickSeeds(rest, settings.int("tr.maxActiveSeeds"), { it.first.sharingSince ?: 0 }) {
                ready() && (c.unmetered || !limits(it.first).wifiOnly)
            }.map { it.first.downloadId }.toSet()
            var changed = false
            for ((t, row) in rest) {
                val id = t.downloadId
                val limits = limits(t)
                var peers = 0L
                var seeds = 0L
                var up = 0L
                var uploaded = t.uploaded
                if (id in picked) {
                    val handle = session.acquire(t.infoHash, "share") { params(t, row.url) }
                    if (handle.status().flags().and_(TorrentFlags.PAUSED).non_zero()) handle.resume()
                    val status = handle.status()
                    peers = status.numPeers().toLong()
                    seeds = status.numSeeds().toLong()
                    up = status.uploadPayloadRate().toLong()
                    uploaded = maxOf(uploaded, status.allTimeUpload())
                    if (up > 0) Hosting.bytesMoved()
                    val saveNow = (t.sharedMs + passed) / times.saveMs != t.sharedMs / times.saveMs
                    edit(id) { it.copy(uploaded = uploaded, sharedMs = it.sharedMs + passed) }
                    if (saveNow) save(id, handle)
                } else if (enabled) {
                    session.handle(t.infoHash)?.pause()
                } else session.release(t.infoHash, "share")
                TorrentStates.live[id] = TorrentLive(peers, seeds, up, ratio(uploaded, row.totalSize), true, limits.ratio, false, false)
                val wanted = enabled && settings.int("tr.maxActiveSeeds") > 0 && (id in picked || limits.wifiOnly && !c.unmetered)
                changed = if (wanted) (TorrentStates.sharing.put(id, limits.wifiOnly) == null) || changed else (TorrentStates.sharing.remove(id) != null) || changed
                Graph.events.touch(id)
            }
            // Removed and re-downloaded rows are no longer sharing.
            changed = TorrentStates.sharing.keys.retainAll(on.map { it.first.downloadId }.toSet()) || changed
            if (changed || picked.isNotEmpty()) Hosting.poke()
        }
    }

    /** Ends sharing for good, moves the files when that was waiting, and deletes the private copy. */
    suspend fun stopSharing(id: Long) = sharing.withLock {
        val t = dao.get(id)?.takeIf { it.sharing } ?: return@withLock
        if (now() < (retryMove[id] ?: 0)) return@withLock
        session.handle(t.infoHash)?.let { it.pause(); save(id, it) }
        session.release(t.infoHash, "share")
        val row = core.engine.row(id)?.takeIf { it.state == State.COMPLETED }
        val dir = privateDir(t.infoHash)
        if (row != null && row.fileUri?.startsWith("file://" + dir.path) == true) {
            try {
                val info = TorrentInfo(t.metadata!!)
                val files = items(info, keepEmoji)
                val wanted = priorities(t, files)
                val folder = moveTarget() ?: row.folderUri
                val placed = place(row, files.filter { wanted[it.index] > 0 }, files, folder) {}
                core.engine.edit(id) { it.copy(fileUri = placed.first.uri, finalName = placed.second, folderUri = folder) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                retryMove[id] = now() + 60_000 // A full disk, say: the private copy stays.
                return@withLock
            }
        }
        val now = edit(id) { it.copy(sharing = false, sharingSince = null) }
        dir.deleteRecursively()
        TorrentStates.sharing.remove(id)
        TorrentStates.live[id] = TorrentStates.idle(ratio = ratio(now?.uploaded ?: 0, row?.totalSize ?: 0))
        Graph.events.touch(id)
        Hosting.poke()
    }

    // ── removal and start-up ─────────────────────────────────────────────

    suspend fun rowChanged(d: Download) {
        if (d.type != DownloadType.TORRENT) return
        val dir = notes(d.id)
        if (d.state != State.REMOVED) {
            File(dir, "remove").delete()
            return
        }
        dir.mkdirs()
        // The same rule as the engine's for the row's own file.
        File(dir, "remove").writeText(if (d.removeFile || d.completedAt == null) "1" else "0")
        TorrentStates.sharing.remove(d.id)
        dao.get(d.id)?.let { session.handle(it.infoHash)?.pause() }
        wakeSharing()
    }

    /** The row is gone from the database: its private data goes, and its files when the person asked for that. */
    suspend fun cleanUp(id: Long) {
        val dir = notes(id)
        if (!dir.isDirectory) return
        if (runCatching { File(dir, "remove").readText() }.getOrNull() == "1") Placing(core.files, dir).discard()
        val hash = runCatching { File(dir, "hash").readText() }.getOrNull()
        // Added again in the meantime: the data is that row's now.
        if (hash != null && dao.byHash(hash) == null) {
            session.release(hash, null)
            privateDir(hash).deleteRecursively()
        }
        dir.deleteRecursively()
        TorrentStates.live.remove(id)
        TorrentStates.sharing.remove(id)
    }

    /** What rows show before anything has run, and removals this process missed. */
    suspend fun startUp() {
        for (t in dao.all()) {
            val d = core.engine.row(t.downloadId) ?: continue
            if (d.state.holdsSlot) continue
            val l = TorrentStates.idle(ratio = ratio(t.uploaded, d.totalSize), seedRatio = if (limits(t).enabled) limits(t).ratio else 0.0)
            TorrentStates.live.putIfAbsent(d.id, l.copy(sharing = t.sharing))
            if (t.sharing) TorrentStates.sharing[d.id] = limits(t).wifiOnly
            Graph.events.touch(d.id)
        }
        val known = core.db.downloads().all().map { it.id }.toSet()
        for (dir in File(context.filesDir, "torrent-notes").listFiles().orEmpty()) {
            dir.name.toLongOrNull()?.takeIf { it !in known }?.let { cleanUp(it) }
        }
        if (TorrentStates.sharing.isNotEmpty()) Hosting.poke()
    }

    private companion object {
        const val WEEK_MS = 7L * 24 * 3600 * 1000
        const val MAX_LIST = 1L shl 20
    }
}
