package com.grs.trawl.channel

import android.app.DownloadManager
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.State
import com.grs.trawl.data.StreamPlan
import com.grs.trawl.data.activeNameKey
import com.grs.trawl.engine.LiveParts
import com.grs.trawl.engine.Slice
import com.grs.trawl.engine.AddRequest
import com.grs.trawl.engine.Constraints
import com.grs.trawl.engine.Prober
import com.grs.trawl.engine.RequestContext
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.files.Kinds
import com.grs.trawl.files.Names
import com.grs.trawl.files.mediaDocumentId
import java.security.MessageDigest
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

private val OK = CommandResult(ok = true)
private val WAITING_TURN = setOf(State.QUEUED, State.SCHEDULED, State.WAITING_SLOT, State.RETRYING)
private fun failed(errorId: String?, args: Map<String, String>? = null) = CommandResult(ok = false, errorId = errorId, errorArgs = args)

/** Downloads as the screens see them. Every call leaves the main thread; expected problems come back as values. */
class DownloadsChannel(private val context: Context, private val core: suspend () -> Core) : DownloadsApi {
    private suspend fun <T> io(block: suspend (Core) -> T): T = withContext(Dispatchers.IO) { block(core()) }

    private suspend fun command(block: suspend (Core) -> CommandResult): CommandResult = io { c ->
        try {
            block(c)
        } catch (e: TrawlError) {
            failed(e.id, e.args.ifEmpty { null })
        } catch (e: CancellationException) {
            throw e
        } catch (e: SecurityException) {
            failed("E-14")
        }
    }

    /** A command on one row. A row that is gone has nothing left to do. */
    private suspend fun on(id: Long, block: suspend (Core, Download) -> CommandResult): CommandResult = command { c ->
        c.engine.row(id)?.takeIf { it.state != State.REMOVED }?.let { block(c, it) } ?: OK
    }

    /** The same for several rows. An empty list means every download. */
    private suspend fun each(ids: List<Long>, block: suspend (Core, Long) -> Unit): CommandResult = command { c ->
        ids.ifEmpty { c.engine.snapshot().map { it.id } }.forEach { block(c, it) }
        OK
    }

    // ── reading ──────────────────────────────────────────────────────────────

    override suspend fun probe(url: String, headers: List<HeaderPair>, cookies: String?, userAgent: String?): ProbeInfo = io { c ->
        val guess = Names.resolve(null, url, url).value
        fun answer(errorId: String, args: Map<String, String>? = null) = ProbeInfo(
            url = url, finalUrl = url, name = guess, size = -1, canResume = false, kind = Rows.kind(Kinds.of(guess)),
            folderLabel = "", freeBytes = 0, errorId = errorId, errorArgs = args,
        )
        val start = url.trim().toHttpUrlOrNull() ?: return@io answer("E-35")
        try {
            val host = start.host
            val ctx = RequestContext(
                url, headers.map { it.name to it.value }, cookies?.let { listOf(host to it) }.orEmpty(), null,
                c.clients.userAgent(userAgent), c.store.credential(-1, host),
            )
            val blank = Download(url = url, folderUri = "", finalName = "", tempName = "", queuedAt = 0, addedAt = 0)
            Prober(c.namePicker, System::currentTimeMillis).probe(
                c.clients.client(), ctx, blank, start, c.settings.string("net.redirectDowngrade"),
                c.settings.long("net.connectTimeout"),
            ).use { p ->
                val kind = Kinds.of(p.name, p.mime)
                val folder = c.files.folderFor(kind)
                val taken = runCatching { c.files.freeName(folder, p.name, emptySet()) != p.name }.getOrDefault(false)
                val ext = Names.extension(p.name)
                val stream = when {
                    ext == "m3u8" || p.mime?.contains("mpegurl") == true -> DlType.HLS
                    ext == "mpd" || p.mime == "application/dash+xml" -> DlType.DASH
                    else -> null
                }
                // Size and checksum of a stream's link are the playlist's, not the video's.
                val hash = p.hash.takeIf { stream == null }
                ProbeInfo(
                    url = url, finalUrl = p.finalUrl.toString(), name = p.name, size = if (stream == null) p.total else -1, canResume = p.resumable,
                    kind = Rows.kind(kind), folderLabel = c.files.label(folder),
                    freeBytes = runCatching { c.files.freeBytes(folder) }.getOrDefault(0), mime = p.mime,
                    duplicateOf = c.engine.snapshot().firstOrNull { it.url == url }?.id,
                    existingFileName = p.name.takeIf { taken }, checksumType = hash?.first, checksum = hash?.second,
                    streamType = stream,
                )
            }
        } catch (e: TrawlError) {
            answer(e.id, e.args.ifEmpty { null })
        } catch (e: IllegalArgumentException) {
            answer("E-35") // a header or link OkHttp refuses
        }
    }

    override suspend fun parseLinks(text: String): List<String> = withContext(Dispatchers.Default) { Links.parse(text) }

    override suspend fun list(query: DlQuery): List<DlRow> = io { c ->
        val all = c.engine.snapshot()
        if (query.tab == ListTab.MISSING) {
            Graph.events.missing = all.filter { it.state == State.COMPLETED && it.fileUri?.let(c.files::exists) != true }
                .map { it.id }.toSet()
        }
        val positions = Rows.queuePositions(all)
        Rows.list(all, query, Graph.events.missing).map { Rows.row(it, Graph.events.progress.live(it.id), positions[it.id]) }
    }

    override suspend fun row(id: Long): DlRow? = io { c -> c.engine.row(id)?.takeIf { it.state != State.REMOVED }?.let { mapped(c, it) } }

    private fun mapped(c: Core, d: Download) =
        Rows.row(d, Graph.events.progress.live(d.id), Rows.queuePositions(c.engine.snapshot())[d.id])

    override suspend fun details(id: Long): DlDetails? = io { c ->
        val d = c.engine.row(id)?.takeIf { it.state != State.REMOVED } ?: return@io null
        val running = d.state.holdsSlot
        val plan = if (d.type == DownloadType.HTTP) null else c.db.segments().plan(id)
        DlDetails(
            row = mapped(c, d), url = d.url, folderLabel = runCatching { c.files.label(d.folderUri) }.getOrDefault(""),
            parts = (LiveParts.of(id)?.takeIf { running } ?: c.store.parts(id).map { Slice(it.idx, it.start, it.end, it.offset, it.done) }).map {
                PartInfo(it.idx.toLong(), it.start, it.end, (it.pos - it.start).coerceAtLeast(0), running && !it.done, if (running) it.speed else 0)
            },
            tracks = if (d.type == DownloadType.HTTP) emptyList() else Rows.tracks(c.db.segments().all(id), plan),
            quality = plan?.qualityLabel, // Until the file is there, the name may still be the link's.
            container = plan?.let { p -> Names.extension(d.finalName).takeIf { d.state == State.COMPLETED } ?: p.container },
            headers = c.store.headers(id).map { HeaderPair(it.first, it.second) },
            avgSpeed = if (d.activeMs > 0) d.downloadedBytes * 1000 / d.activeMs else 0,
            activeMs = d.activeMs, retries = d.retryCount.toLong(),
            warnings = d.warnings?.split(',')?.filter { it.isNotEmpty() }.orEmpty(),
            finalUrl = d.finalUrl, pageUrl = d.pageUrl, userAgent = d.userAgent, speedLimit = d.speedLimit,
            partsLimit = d.maxParts?.toLong(), checksumType = d.expectedHashType, expectedChecksum = d.expectedHash,
            actualChecksum = d.actualHash,
            checksumOk = if (d.expectedHash != null && d.actualHash != null) d.expectedHash.equals(d.actualHash, true) else null,
            startedAt = d.startedAt, httpCode = d.httpCode?.toLong(), fileUri = d.fileUri,
            fileMissing = d.state == State.COMPLETED && d.fileUri?.let(c.files::exists) != true,
        )
    }

    override suspend fun counts(): DlCounts = io { c ->
        Rows.counts(c.engine.snapshot(), Graph.events.progress.totalSpeed(), Graph.events.missing)
    }

    override suspend fun exportLinks(): String = io { c -> c.engine.snapshot().joinToString("\n") { it.url } }

    // ── adding ───────────────────────────────────────────────────────────────

    override suspend fun add(spec: AddSpec): CommandResult = command { c -> addOne(c, spec) }

    override suspend fun addMany(specs: List<AddSpec>): List<CommandResult> = specs.map { add(it) }

    private suspend fun addOne(c: Core, spec: AddSpec): CommandResult {
        val url = spec.url.trim()
        val host = url.toHttpUrlOrNull()?.host ?: return failed("E-35")
        val name = spec.name?.takeIf { it.isNotBlank() }?.let { Names.sanitise(it, c.settings.bool("fs.keepEmoji")) }
        val stream = spec.stream
        val kind = spec.kind?.name?.lowercase() ?: when {
            stream == null -> Kinds.of(name ?: Names.resolve(null, url, url).value)
            stream.videoId == null && stream.audioId != null -> "music"
            else -> "video" // the link ends in .m3u8 or .mpd; what gets saved is the video
        }
        val row = c.engine.add(
            AddRequest(
                url = url, name = name, folderUri = spec.folderUri?.takeIf { it.isNotEmpty() }, kind = kind,
                type = spec.stream?.let { DownloadType.entries[it.type.ordinal] } ?: DownloadType.HTTP,
                pageUrl = spec.pageUrl, headers = spec.headers.map { it.name to it.value },
                cookies = spec.cookies?.let { listOf(host to it) }.orEmpty(), userAgent = spec.userAgent,
                username = spec.username, password = spec.password, maxParts = spec.parts?.toInt(),
                speedLimit = spec.speedLimit, wifiOnly = spec.wifiOnly, scheduled = spec.scheduled,
                expectedHashType = spec.checksumType, expectedHash = spec.checksum,
                // A scheduled download waits for its window, not paused.
                // A stream is started below, once its choice is saved.
                autoStart = (spec.startNow || spec.scheduled) && stream == null,
                allowHtml = spec.allowWebPage == true, allowBadCert = spec.allowBadCert == true,
                duplicate = spec.onDuplicateFile,
            ),
        )
        if (stream != null && row != null) {
            c.db.segments().putPlan(
                StreamPlan(row.id, stream.videoId, stream.audioId, stream.subtitleIds.joinToString(","), null, null, null, "mp4", 0),
            )
            if (spec.startNow || spec.scheduled) c.engine.start(row.id)
        }
        return CommandResult(ok = true, id = row?.id)
    }

    /** Marks the checksum as the person's own, so starting over keeps it. */
    private fun ownHash(d: Download) = (Constraints.overrides(d) + "hash").joinToString(",")

    // ── commands ─────────────────────────────────────────────────────────────

    override suspend fun start(ids: List<Long>): CommandResult = command { c ->
        if (ids.isEmpty()) c.engine.startAll()
        else ids.forEach { id ->
            // A row that is already waiting is asked to go now; a plain start would leave it where it is.
            if (c.engine.row(id)?.state in WAITING_TURN) c.engine.startNow(id) else c.engine.start(id)
        }
        OK
    }

    override suspend fun pause(ids: List<Long>): CommandResult = command { c ->
        if (ids.isEmpty()) c.engine.pauseAll() else ids.forEach { c.engine.pause(it) }
        OK
    }

    override suspend fun remove(ids: List<Long>, deleteFiles: Boolean): CommandResult =
        each(ids) { c, id -> c.engine.remove(id, deleteFiles) }

    override suspend fun undoRemove(ids: List<Long>): CommandResult = command { c ->
        // Removed rows are not in the snapshot, so "every one" is not offered here.
        ids.forEach { c.engine.undoRemove(it) }
        OK
    }

    override suspend fun removeFinished(): CommandResult = command { c ->
        c.engine.snapshot().filter { it.state == State.COMPLETED }.forEach { c.engine.remove(it.id) }
        OK
    }

    override suspend fun rename(id: Long, name: String): CommandResult = on(id) { c, d ->
        val clean = Names.sanitise(name, c.settings.bool("fs.keepEmoji"))
        if (clean == d.finalName) return@on OK
        val uri = d.fileUri
        if (d.state == State.COMPLETED) {
            if (uri == null) return@on failed("E-40")
            val saved = c.files.rename(uri, clean)
            c.engine.edit(id) { it.copy(fileUri = saved.uri, finalName = saved.name) }
            return@on OK
        }
        var clash = false
        val saved = c.store.rename(id) { taken, cur ->
            clash = c.files.freeName(cur.folderUri, clean, taken) != clean
            if (clash) cur else cur.copy(
                finalName = clean,
                // A work file already on disk keeps its name; finishing gives it the new one.
                tempName = if (cur.fileUri == null && cur.tempName.startsWith(cur.finalName)) clean + cur.tempName.removePrefix(cur.finalName) else cur.tempName,
                activeName = if (cur.state.isActive) activeNameKey(cur.folderUri, clean) else null,
                overrides = (Constraints.overrides(cur) + "name").joinToString(","),
            )
        } ?: return@on OK
        if (clash) return@on failed("E-18", mapOf("name" to clean))
        // The engine keeps its own copy of the row.
        c.engine.edit(id) { it.copy(finalName = saved.finalName, tempName = saved.tempName, activeName = saved.activeName, overrides = saved.overrides) }
        OK
    }

    /** Finished files and downloads with nothing on disk yet. A half-written file stays where it is. */
    override suspend fun move(id: Long, folderUri: String): CommandResult = on(id) { c, d ->
        val to = folderUri.ifEmpty { c.files.folderFor(d.kind) }
        if (to == d.folderUri) return@on OK
        val uri = d.fileUri
        when {
            d.state == State.COMPLETED -> {
                if (uri == null) return@on failed("E-40")
                val saved = c.files.move(uri, to)
                c.engine.edit(id) { it.copy(fileUri = saved.uri, finalName = saved.name, folderUri = to) }
            }
            uri != null || d.state.holdsSlot -> return@on failed("E-42")
            else -> {
                val saved = c.store.rename(id) { taken, cur ->
                    // The names of the new folder are on disk; rows there are caught by the unique name.
                    val n = c.files.freeName(to, cur.finalName, taken)
                    cur.copy(
                        folderUri = to, finalName = n, activeName = if (cur.state.isActive) activeNameKey(to, n) else null,
                        tempName = if (cur.tempName.startsWith(cur.finalName)) n + cur.tempName.removePrefix(cur.finalName) else cur.tempName,
                    )
                } ?: return@on OK
                c.engine.edit(id) { it.copy(folderUri = to, finalName = saved.finalName, tempName = saved.tempName, activeName = saved.activeName) }
            }
        }
        OK
    }

    override suspend fun setSpeedLimit(id: Long, bytesPerSec: Long?): CommandResult = on(id) { c, _ ->
        c.engine.edit(id) { it.copy(speedLimit = bytesPerSec) }
        OK
    }

    override suspend fun setScheduled(ids: List<Long>, scheduled: Boolean): CommandResult = each(ids) { c, id ->
        val row = c.engine.edit(id) {
            it.copy(
                scheduled = scheduled, startAt = if (scheduled) it.startAt else null,
                // Back on the schedule: an earlier "Start now" no longer counts.
                overrides = if (scheduled) Constraints.without(it, Constraints.NOW) else it.overrides,
            )
        }
        // Writing the same priority wakes the dispatcher.
        if (row != null) c.engine.setPriority(id, row.priority)
    }

    override suspend fun reorder(id: Long, beforeId: Long?): CommandResult = on(id) { c, moving ->
        val order = c.engine.snapshot().filter { it.state.isActive && it.id != id }.sortedWith(Rows.queueOrder).toMutableList()
        val at = order.indexOfFirst { it.id == beforeId }.takeIf { it >= 0 } ?: order.size
        // Priority sorts first, so the row takes its new neighbour's.
        val priority = order.getOrNull(at)?.priority ?: order.lastOrNull()?.priority ?: moving.priority
        order.add(at, moving.copy(priority = priority))
        order.forEachIndexed { i, d -> c.engine.edit(d.id) { it.copy(sortIndex = i.toLong(), priority = d.priority) } }
        c.engine.setPriority(id, priority)
        OK
    }

    override suspend fun editSpec(id: Long, spec: AddSpec): CommandResult = on(id) { c, d ->
        val url = spec.url.trim()
        val host = url.toHttpUrlOrNull()?.host ?: return@on failed("E-35")
        if (spec.headers.isNotEmpty()) c.store.saveHeaders(id, spec.headers.map { it.name to it.value })
        spec.cookies?.let { c.store.saveCookies(id, listOf(host to it)) }
        spec.username?.let { c.store.saveCredential(id, host, it, spec.password.orEmpty(), false) }
        c.engine.edit(id) {
            it.copy(
                url = url, finalUrl = if (url == d.url) it.finalUrl else null,
                userAgent = spec.userAgent ?: it.userAgent, pageUrl = spec.pageUrl ?: it.pageUrl,
                maxParts = spec.parts?.toInt() ?: it.maxParts, speedLimit = spec.speedLimit ?: it.speedLimit,
                wifiOnly = spec.wifiOnly ?: it.wifiOnly, maxAttempts = spec.maxAttempts?.toInt() ?: it.maxAttempts,
                expectedHashType = spec.checksumType ?: it.expectedHashType, expectedHash = spec.checksum ?: it.expectedHash,
                allowBadCert = spec.allowBadCert ?: it.allowBadCert, allowHtml = spec.allowWebPage ?: it.allowHtml,
                overrides = if (spec.checksum != null) ownHash(it) else it.overrides,
            )
        }
        if (spec.startNow) c.engine.start(id)
        OK
    }

    override suspend fun refreshLink(id: Long, url: String): CommandResult = on(id) { c, _ ->
        val link = url.trim()
        if (link.toHttpUrlOrNull() == null) return@on failed("E-35")
        c.engine.edit(id) { it.copy(url = link, finalUrl = null) }
        c.engine.start(id)
        OK
    }

    override suspend fun redownload(id: Long): CommandResult = fix(id, FixAction.DOWNLOAD_AGAIN)

    override suspend fun verify(id: Long, type: String?, expected: String?): CommandResult = on(id) { c, d ->
        val uri = d.fileUri
        if (d.state != State.COMPLETED || uri == null || !c.files.exists(uri)) return@on failed("E-40")
        val hashType = type ?: d.expectedHashType ?: "sha256"
        val algorithm = mapOf("md5" to "MD5", "sha1" to "SHA-1", "sha256" to "SHA-256")[hashType.lowercase().replace("-", "")]
            ?: return@on failed(null)
        c.engine.edit(id) {
            it.copy(expectedHashType = hashType, expectedHash = expected?.trim()?.lowercase() ?: it.expectedHash, actualHash = null,
                overrides = if (expected != null) ownHash(it) else it.overrides)
        }
        // Reading a big file takes a while; the row changes when it is done.
        Graph.scope.launch(Dispatchers.IO) {
            val hash = runCatching {
                context.contentResolver.openInputStream(Uri.parse(uri))!!.use { input ->
                    val digest = MessageDigest.getInstance(algorithm)
                    val buffer = ByteArray(1 shl 17)
                    while (true) digest.update(buffer, 0, input.read(buffer).takeIf { it >= 0 } ?: break)
                    digest.digest().joinToString("") { "%02x".format(it) }
                }
            }.getOrNull()
            if (hash != null) c.engine.edit(id) { it.copy(actualHash = hash) }
        }
        OK
    }

    override suspend fun setSignIn(id: Long, username: String, password: String, saveForSite: Boolean): CommandResult = on(id) { c, d ->
        c.store.saveCredential(id, Rows.host(d.url), username, password, saveForSite)
        c.engine.start(id)
        OK
    }

    override suspend fun fix(id: Long, action: FixAction): CommandResult = on(id) { c, d ->
        if (c.engine.fix(id, action)) OK
        else failed(Rows.row(d, null, null).errorId)
    }

    override suspend fun open(id: Long): CommandResult = on(id) { c, d ->
        val uri = d.fileUri?.takeIf { d.state == State.COMPLETED && c.files.exists(it) } ?: return@on failed("E-40")
        if (d.type != DownloadType.TORRENT && d.finalName.endsWith(".torrent", true) && c.settings.bool("tr.enabled")) {
            Graph.deliver(LaunchAction("torrent", uri))
            return@on OK
        }
        val view = Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(uri), mimeOf(d)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        launch(view)
    }

    override suspend fun share(ids: List<Long>): CommandResult = command { c ->
        val rows = ids.ifEmpty { c.engine.snapshot().map { it.id } }.mapNotNull { c.engine.row(it) }
            .filter { it.state == State.COMPLETED && it.fileUri != null && c.files.exists(it.fileUri) }
        if (rows.isEmpty()) return@command failed("E-40")
        val uris = ArrayList(rows.map { Uri.parse(it.fileUri) })
        val send = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE)
            .setType(rows.map(::mimeOf).distinct().singleOrNull() ?: "*/*")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (uris.size == 1) send.putExtra(Intent.EXTRA_STREAM, uris[0]) else send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        send.clipData = ClipData.newRawUri(null, uris[0]).apply { uris.drop(1).forEach { addItem(ClipData.Item(it)) } }
        launch(Intent.createChooser(send, null))
    }

    override suspend fun openFolder(id: Long): CommandResult = on(id) { c, d ->
        if (d.state != State.COMPLETED || d.fileUri?.let(c.files::exists) != true) return@on failed("E-40")
        val saf = d.folderUri.startsWith("content://")
        val folder = if (saf) {
            val tree = Uri.parse(d.folderUri)
            // A picked folder is a tree URI (2 segments); a folder inside it is already a document URI (4).
            if (tree.pathSegments.size == 4) tree
            else DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        } else {
            mediaDocumentId(d.folderUri)?.let { DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", it) }
        }
        if (folder != null) {
            val view = Intent(Intent.ACTION_VIEW).setDataAndType(folder, DocumentsContract.Document.MIME_TYPE_DIR)
            // Only a picked folder is ours to hand on; a grant on any other URI is refused.
            if (saf) view.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val shown = launch(view)
            if (shown.ok) return@on shown
        }
        launch(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS))
    }

    override suspend fun shareLinks(ids: List<Long>): CommandResult = command { c ->
        // A torrent's URL is its magnet link.
        val links = ids.mapNotNull { c.engine.row(it)?.url }
        if (links.isEmpty()) return@command OK
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, links.joinToString("\n"))
        launch(Intent.createChooser(send, null))
    }

    private fun mimeOf(d: Download) = d.mimeType?.takeIf { it.isNotBlank() && it != "application/octet-stream" }
        ?: Kinds.mimeForExtension(Names.extension(d.finalName))

    private fun launch(intent: Intent): CommandResult =
        if (runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess) OK
        else failed(null) // no app can take it; the catalogue has no words for that
}
