package com.grs.trawl.channel

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.grs.trawl.MainActivity
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.State
import com.grs.trawl.data.Torrent
import com.grs.trawl.engine.AddRequest
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.files.Names
import com.grs.trawl.torrent.Bencode
import com.grs.trawl.torrent.STORED
import com.grs.trawl.torrent.Source
import com.grs.trawl.torrent.TorrentStates
import com.grs.trawl.torrent.Torrents
import com.grs.trawl.torrent.cells
import com.grs.trawl.torrent.items
import com.grs.trawl.torrent.libPriorities
import com.grs.trawl.torrent.magnetName
import com.grs.trawl.torrent.magnetOf
import com.grs.trawl.torrent.magnetPeers
import com.grs.trawl.torrent.magnetTrackers
import com.grs.trawl.torrent.parseSource
import com.grs.trawl.torrent.priorities
import com.grs.trawl.torrent.torrentName
import com.grs.trawl.torrent.trackerLines
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import okhttp3.Request
import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.AnnounceEntry
import org.libtorrent4j.TorrentFlags
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.TorrentInfo

private val DONE = CommandResult(ok = true)
private fun refused(errorId: String?, args: Map<String, String>? = null) = CommandResult(ok = false, errorId = errorId, errorArgs = args)

/** The largest torrent file Trawl reads. */
private const val MAX_FILE = 10 * 1024 * 1024
private const val TORRENT_MIME = "application/x-bittorrent"

internal class TorrentsApiImpl(private val context: Context, private val torrents: suspend () -> Torrents) : TorrentsApi {
    private val cancels = ConcurrentHashMap<String, CompletableDeferred<Unit>>()

    private suspend fun <T> io(block: suspend (Torrents) -> T): T = withContext(Dispatchers.IO) { block(torrents()) }

    private suspend fun command(block: suspend (Torrents) -> CommandResult): CommandResult = io { t ->
        try {
            block(t)
        } catch (e: TrawlError) {
            refused(e.id, e.args.ifEmpty { null })
        } catch (e: SecurityException) {
            refused("E-14")
        }
    }

    /** A command on one torrent row. A row that is gone has nothing left to do. */
    private suspend fun on(id: Long, block: suspend (Torrents, Torrent, Download) -> CommandResult) = command { t ->
        val entry = t.core.db.torrents().get(id)
        val row = t.core.engine.row(id)?.takeIf { it.state != State.REMOVED }
        if (entry == null || row == null) DONE else block(t, entry, row)
    }

    // ── reading a link or file ───────────────────────────────────────────

    /** A torrent file that was read and not added yet: the file and its magnet link. */
    private fun staged(hash: String) = File(context.cacheDir, "torrent-open").apply { mkdirs() }.let { File(it, "$hash.torrent") to File(it, "$hash.magnet") }

    private class Read(val hash: String, val magnet: String, val file: ByteArray?)

    private suspend fun stored(t: Torrents, hash: String): Read? {
        val (file, magnet) = staged(hash)
        if (file.isFile) return Read(hash, magnet.readText(), file.readBytes())
        val entry = t.core.db.torrents().byHash(hash) ?: return null
        val row = t.core.engine.row(entry.downloadId) ?: return null
        return Read(hash, row.url, entry.metadata)
    }

    override suspend fun open(source: String): TorrentMeta = io { t ->
        var hash = ""
        var name = ""
        fun failed(id: String, args: Map<String, String>? = null) = TorrentMeta(source, hash, name, 0, emptyList(), "", 0, null, id, args)
        if (!t.enabled) return@io failed("E-35", mapOf("scheme" to "magnet"))
        val cancel = CompletableDeferred<Unit>().also { cancels[source] = it }
        try {
            val read = when (val from = parseSource(source)) {
                is Source.Stored -> stored(t, from.hash) ?: throw TrawlError("E-58")
                is Source.Content -> fromFile(context.contentResolver.openInputStream(Uri.parse(from.uri))?.use(::limited) ?: throw TrawlError("E-58"))
                is Source.Web -> fromWeb(t, from.url).let { if (it.file == null) { hash = it.hash; fromMagnet(t, it.magnet, it.hash, cancel) } else it }
                is Source.Magnet -> {
                    hash = from.hash
                    name = magnetName(from.uri).orEmpty()
                    fromMagnet(t, from.uri, from.hash, cancel)
                }
                null -> throw TrawlError("E-58")
            }
            describe(t, read)
        } catch (e: TrawlError) {
            failed(e.id, e.args.ifEmpty { null })
        } catch (e: IOException) {
            failed("E-58")
        } catch (e: SecurityException) {
            failed("E-58")
        } catch (e: IllegalArgumentException) {
            failed("E-58")
        } finally {
            cancels.remove(source)
        }
    }

    override suspend fun cancelOpen(source: String) {
        cancels[source]?.complete(Unit)
    }

    override suspend fun pickFile(): TorrentMeta? {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
        val uri = withContext(Dispatchers.Main) { MainActivity.active?.ask(intent)?.data } ?: return null
        return open(uri.toString())
    }

    private fun limited(input: InputStream): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(1 shl 16)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) return out.toByteArray()
            out.write(buffer, 0, n)
            if (out.size() > MAX_FILE) throw TrawlError("E-58")
        }
    }

    private fun parsed(file: ByteArray): TorrentInfo {
        // The library's decoder gets only what is bencode with an info dictionary.
        if (Bencode.parse(file)?.second == null) throw TrawlError("E-58")
        val info = TorrentInfo(file)
        if (!info.isValid || !info.hasV1()) throw TrawlError("E-58")
        return info
    }

    private fun fromFile(file: ByteArray): Read {
        val info = parsed(file)
        val hash = info.infoHashes().v1.toHex()
        val magnet = magnetOf(hash, info.name(), Bencode.trackers(file))
        val (to, link) = staged(hash)
        to.writeBytes(file)
        link.writeText(magnet)
        return Read(hash, magnet, file)
    }

    /** A web link to a torrent file, which may send on to a magnet link. */
    private fun fromWeb(t: Torrents, link: String): Read {
        val client = t.core.clients.client().newBuilder().followRedirects(false).followSslRedirects(false).build()
        var url = link
        try {
            repeat(6) {
                val request = Request.Builder().url(url).header("User-Agent", t.core.clients.userAgent(null)).build()
                client.newCall(request).execute().use { r ->
                    val to = r.header("Location")
                    if (r.isRedirect && to != null) {
                        if (to.startsWith("magnet:", true)) return (parseSource(to) as? Source.Magnet)?.let { Read(it.hash, to, null) } ?: throw TrawlError("E-58")
                        url = r.request.url.resolve(to)?.toString() ?: throw TrawlError("E-35")
                    } else {
                        if (!r.isSuccessful) throw TrawlError(if (r.code == 404 || r.code == 410) "E-25" else "E-27", mapOf("code" to r.code.toString()), r.code)
                        return fromFile(limited(r.body.byteStream()))
                    }
                }
            }
            throw TrawlError("E-58")
        } catch (e: TrawlError) {
            throw e
        } catch (e: UnknownHostException) {
            throw TrawlError("E-21")
        } catch (e: SocketTimeoutException) {
            throw TrawlError("E-16a")
        } catch (e: IOException) {
            throw TrawlError("E-22")
        }
    }

    /** Waits for the file list of a magnet link (E-55 after two minutes or a cancel). */
    private suspend fun fromMagnet(t: Torrents, magnet: String, hash: String, cancel: CompletableDeferred<Unit>): Read {
        t.core.db.torrents().byHash(hash)?.metadata?.let { return Read(hash, magnet, it) }
        val dir = File(context.cacheDir, "torrent-meta/$hash")
        val handle = t.session.acquire(hash, "open") {
            val atp = AddTorrentParams.parseMagnetUri(magnet)
            atp.savePath = dir.apply { mkdirs() }.path
            var flags = atp.flags.and_(TorrentFlags.AUTO_MANAGED.or_(TorrentFlags.PAUSED).inv()).or_(TorrentFlags.UPLOAD_MODE)
            if ("pex" !in t.core.settings.list("tr.discovery")) flags = flags.or_(TorrentFlags.DISABLE_PEX)
            atp.flags = flags
            magnetPeers(magnet).mapNotNull { (host, port) -> runCatching { org.libtorrent4j.TcpEndpoint(host, port) }.getOrNull() }
                .takeIf { it.isNotEmpty() }?.let { atp.peers(it) }
            atp
        }
        try {
            val started = System.currentTimeMillis()
            while (!handle.status().hasMetadata()) {
                if (cancel.isCompleted || System.currentTimeMillis() - started >= t.times.metadataMs) throw TrawlError("E-55")
                delay(t.times.tickMs)
            }
            val trackers = magnetTrackers(magnet)
            val file = t.torrentFile(handle.torrentFile(), trackers)
            val (to, link) = staged(hash)
            to.writeBytes(file)
            link.writeText(magnet)
            return Read(hash, magnet, file)
        } finally {
            t.session.release(hash, "open")
            dir.deleteRecursively()
        }
    }

    private suspend fun describe(t: Torrents, read: Read): TorrentMeta {
        val info = parsed(read.file ?: throw TrawlError("E-58"))
        val keep = t.core.settings.bool("fs.keepEmoji")
        val files = items(info, keep)
        val shown = files.filterNot { it.pad }
        val folder = t.core.files.folderFor("torrent")
        val existing = duplicate(t, read.hash)
        if (existing != null) merge(t, existing.second, magnetTrackers(read.magnet))
        return TorrentMeta(
            source = STORED + read.hash, infoHash = read.hash, name = torrentName(info, files, keep), totalBytes = shown.sumOf { it.size },
            files = shown.map { TorrentFile(it.index.toLong(), it.path.joinToString("/"), it.size, 0, 1) },
            folderLabel = runCatching { t.core.files.label(folder) }.getOrDefault(""),
            freeBytes = runCatching { t.core.files.freeBytes(folder) }.getOrDefault(0),
            duplicateOf = existing?.first?.id,
        )
    }

    private suspend fun duplicate(t: Torrents, hash: String): Pair<Download, Torrent>? {
        val entry = t.core.db.torrents().byHash(hash) ?: return null
        val row = t.core.engine.row(entry.downloadId)?.takeIf { it.state != State.REMOVED } ?: return null
        return row to entry
    }

    /** `tr.mergeTrackers`: the same torrent added again brings its trackers. Never for a private one. */
    private suspend fun merge(t: Torrents, entry: Torrent, trackers: List<String>) {
        if (!t.core.settings.bool("tr.mergeTrackers") || entry.isPrivate) return
        add(t, entry, trackers)
    }

    private suspend fun add(t: Torrents, entry: Torrent, trackers: List<String>) {
        val old = entry.trackers.lines().filter { it.isNotBlank() }
        val new = trackers - old.toSet()
        if (new.isEmpty()) return
        t.edit(entry.downloadId) { it.copy(trackers = (old + new).joinToString("\n")) }
        t.session.handle(entry.infoHash)?.let { h -> new.forEach { h.addTracker(AnnounceEntry(it)) } }
    }

    // ── adding ───────────────────────────────────────────────────────────

    override suspend fun add(spec: TorrentSpec): CommandResult = command { t ->
        if (!t.enabled) return@command refused("E-35", mapOf("scheme" to "magnet"))
        val read = when (val from = parseSource(spec.source)) {
            is Source.Stored -> stored(t, from.hash)
            is Source.Magnet -> stored(t, from.hash)?.let { Read(from.hash, from.uri, it.file) } ?: Read(from.hash, from.uri, null)
            else -> null
        } ?: return@command refused("E-58")
        val dao = t.core.db.torrents()
        duplicate(t, read.hash)?.let { (row, entry) ->
            merge(t, entry, magnetTrackers(read.magnet))
            return@command CommandResult(ok = true, id = row.id)
        }
        val keep = t.core.settings.bool("fs.keepEmoji")
        val info = read.file?.let(::parsed)
        val files = info?.let { items(it, keep) }
        val chosen = spec.fileIndexes?.toSet()
        val wanted = files?.map { if (it.pad || chosen != null && it.index.toLong() !in chosen) 0 else 1 }
        if (wanted != null && wanted.all { it == 0 }) return@command refused("E-58")
        val name = if (info != null) torrentName(info, files!!, keep) else Names.sanitise(magnetName(read.magnet) ?: read.hash, keep)
        // A removed row that can still be undone gives the torrent up.
        dao.byHash(read.hash)?.let { dao.delete(it.downloadId) }
        val row = t.core.engine.add(
            AddRequest(
                url = read.magnet, name = name, folderUri = spec.folderUri?.takeIf { it.isNotEmpty() }, kind = "torrent",
                type = DownloadType.TORRENT, scheduled = spec.scheduled, autoStart = false, duplicate = "number",
            ),
        ) ?: return@command refused(null)
        dao.insert(
            Torrent(
                row.id, read.hash, metadata = read.file, sequential = spec.sequential ?: t.core.settings.bool("tr.sequential"),
                isPrivate = info?.isPrivate == true, priorities = wanted?.joinToString(",").orEmpty(),
                trackers = (read.file?.let(Bencode::trackers).orEmpty() + magnetTrackers(read.magnet)).distinct().joinToString("\n"),
            ),
        )
        t.note(row.id, read.hash)
        if (files != null) t.core.engine.edit(row.id) { it.copy(totalSize = files.filter { f -> wanted!![f.index] > 0 }.sumOf { f -> f.size }) }
        staged(read.hash).let { (a, b) -> a.delete(); b.delete() }
        t.refreshTrackerList()
        if (spec.startNow || spec.scheduled) t.core.engine.start(row.id)
        CommandResult(ok = true, id = row.id)
    }

    // ── one torrent ──────────────────────────────────────────────────────

    override suspend fun details(id: Long): TorrentDetails? = io { t ->
        val entry = t.core.db.torrents().get(id) ?: return@io null
        val row = t.core.engine.row(id)?.takeIf { it.state != State.REMOVED } ?: return@io null
        val handle = t.session.handle(entry.infoHash)
        val status = handle?.status(TorrentHandle.QUERY_PIECES)
        val info = handle?.takeIf { status?.hasMetadata() == true }?.torrentFile() ?: entry.metadata?.let { TorrentInfo(it) }
        val files = info?.let { items(it, t.core.settings.bool("fs.keepEmoji")) }.orEmpty()
        val wanted = priorities(entry, files)
        val completed = row.state == State.COMPLETED
        val done = handle?.takeIf { status?.hasMetadata() == true }?.fileProgress(TorrentHandle.PIECE_GRANULARITY)
            ?: entry.fileDone.split(',').mapNotNull { it.toLongOrNull() }.toLongArray()
        val pieces = info?.numPieces() ?: 0
        val live = TorrentStates.of(row) ?: TorrentStates.idle()
        val limits = t.limits(entry)
        val bits = status?.pieces()
        val map = when {
            completed -> cells(pieces) { true }
            bits != null && bits.size() > 0 -> cells(pieces) { it < bits.size() && bits.getBit(it) }
            else -> entry.cells ?: cells(pieces) { false }
        }
        TorrentDetails(
            live = live, infoHash = entry.infoHash, magnet = row.url, pieceCount = pieces.toLong(), pieceSize = (info?.pieceLength() ?: 0).toLong(),
            cells = map, uploaded = entry.uploaded, sequential = entry.sequential, isPrivate = entry.isPrivate,
            limits = SeedLimits(limits.enabled, limits.ratio, limits.minutes, limits.wifiOnly),
            files = files.filterNot { it.pad }.map {
                val have = if (completed && wanted[it.index] > 0) it.size else done.getOrElse(it.index) { 0 }
                TorrentFile(it.index.toLong(), it.path.joinToString("/"), it.size, have, wanted[it.index].toLong())
            },
            peers = if (handle == null || !t.core.settings.bool("tr.showPeers")) emptyList() else handle.peerInfo().map {
                TorrentPeer(it.ip(), encrypted(it.flags()), it.downSpeed().toLong(), (it.progressPpm() / 1000).toLong())
            },
            trackers = if (handle != null) handle.trackers().map(::tracker)
            else entry.trackers.lines().filter { it.isNotBlank() }.map { TorrentTracker(it, "waiting", -1, -1, null) },
        )
    }

    private fun encrypted(flags: Int) = flags and
        (org.libtorrent4j.swig.peer_info.rc4_encrypted.to_int() or org.libtorrent4j.swig.peer_info.plaintext_encrypted.to_int()) != 0

    private fun tracker(entry: AnnounceEntry): TorrentTracker {
        val all = entry.endpoints().map { it.infohashV1().swig() }
        val best = all.firstOrNull { it.start_sent && it.fails.toInt() == 0 }
        val status = when {
            best != null -> "working"
            all.any { it.updating } -> "updating"
            all.any { it.fails > 0 } -> "failing"
            else -> "waiting"
        }
        return TorrentTracker(
            entry.url(), status, (best?.scrape_complete ?: -1).toLong(), (best?.scrape_incomplete ?: -1).toLong(), null,
        )
    }

    override suspend fun setPriority(id: Long, fileIndexes: List<Long>, priority: Long): CommandResult = on(id) { t, entry, row ->
        // A finished torrent has no data left to fetch into.
        if (row.state == State.COMPLETED || priority !in 0..2) return@on refused(null)
        val info = TorrentInfo(entry.metadata ?: return@on refused("E-55"))
        val files = items(info, t.core.settings.bool("fs.keepEmoji"))
        val wanted = priorities(entry, files)
        for (i in fileIndexes) if (i >= 0 && i < wanted.size && !files[i.toInt()].pad) wanted[i.toInt()] = priority.toInt()
        if (wanted.all { it == 0 }) return@on refused(null)
        t.edit(id) { it.copy(priorities = wanted.joinToString(",")) }
        t.session.handle(entry.infoHash)?.let { it.prioritizeFiles(libPriorities(wanted)); t.save(id, it) }
        t.core.engine.edit(id) { it.copy(totalSize = files.filter { f -> wanted[f.index] > 0 }.sumOf { f -> f.size }) }
        DONE
    }

    override suspend fun addTrackers(id: Long, text: String): CommandResult = on(id) { t, entry, _ ->
        val lines = trackerLines(text)
        if (lines.isEmpty()) return@on refused("E-35")
        add(t, entry, lines)
        DONE
    }

    override suspend fun removeTracker(id: Long, url: String): CommandResult = on(id) { t, entry, _ ->
        val left = entry.trackers.lines().filter { it.isNotBlank() && it != url }
        t.edit(id) { it.copy(trackers = left.joinToString("\n")) }
        t.session.handle(entry.infoHash)?.let { h -> h.replaceTrackers(h.trackers().filter { it.url() != url }) }
        DONE
    }

    override suspend fun reannounce(id: Long): CommandResult = on(id) { t, entry, _ ->
        val handle = t.session.handle(entry.infoHash) ?: return@on refused(null)
        handle.forceReannounce()
        if (!entry.isPrivate) handle.forceDHTAnnounce()
        DONE
    }

    override suspend fun recheck(id: Long): CommandResult = on(id) { t, entry, row ->
        val handle = t.session.handle(entry.infoHash)
        when {
            handle != null -> handle.forceRecheck()
            row.state == State.COMPLETED -> return@on refused("E-40")
            // Without resume data the next start reads every file.
            else -> t.edit(id) { it.copy(resume = null) }
        }
        DONE
    }

    override suspend fun setSequential(id: Long, sequential: Boolean): CommandResult = on(id) { t, entry, _ ->
        t.edit(id) { it.copy(sequential = sequential) }
        t.session.handle(entry.infoHash)?.let {
            if (sequential) it.setFlags(TorrentFlags.SEQUENTIAL_DOWNLOAD) else it.unsetFlags(TorrentFlags.SEQUENTIAL_DOWNLOAD)
        }
        DONE
    }

    override suspend fun setLimits(id: Long, limits: SeedLimits?): CommandResult = on(id) { t, _, _ ->
        val new = t.edit(id) {
            it.copy(seedEnabled = limits?.enabled, seedRatio = limits?.ratio, seedMinutes = limits?.minutes, seedWifiOnly = limits?.wifiOnly)
        }
        if (new != null && new.sharing && !t.limits(new).enabled) t.stopSharing(id) else t.wakeSharing()
        DONE
    }

    override suspend fun stopSharing(id: Long): CommandResult = on(id) { t, _, _ ->
        t.stopSharing(id)
        DONE
    }

    override suspend fun saveTorrentFile(id: Long): CommandResult = on(id) { t, entry, row ->
        val bytes = entry.metadata ?: return@on refused("E-55")
        val name = Names.sanitise("${row.finalName}.torrent")
        val out = row.copy(finalName = name, tempName = "$name.trawlpart", fileUri = null, totalSize = -1, mimeType = TORRENT_MIME)
        val uri = t.core.files.openWork(out).use {
            it.writeAt(0, bytes, bytes.size)
            it.flush()
            it.uri
        }
        t.core.files.finish(out.copy(fileUri = uri), false)
        DONE
    }
}
