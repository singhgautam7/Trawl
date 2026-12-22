package com.grs.trawl.streams

import android.util.Log
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.Segment
import com.grs.trawl.data.State
import com.grs.trawl.data.StreamKey
import com.grs.trawl.data.StreamPlan
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.engine.Conditions
import com.grs.trawl.engine.Constraints
import com.grs.trawl.engine.EngineStore
import com.grs.trawl.engine.FileStore
import com.grs.trawl.engine.HostGate
import com.grs.trawl.engine.HttpClients
import com.grs.trawl.engine.Live
import com.grs.trawl.engine.RequestContext
import com.grs.trawl.engine.Runner
import com.grs.trawl.engine.RunnerHost
import com.grs.trawl.engine.Settings
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.engine.WorkFile
import com.grs.trawl.engine.classifyIo
import com.grs.trawl.engine.follow
import com.grs.trawl.engine.statusError
import com.grs.trawl.files.Kinds
import com.grs.trawl.files.mapIo
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.GeneralSecurityException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.random.Random
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

private const val PENDING = "PENDING"
private const val DONE = "DONE"
private const val MISSING = "MISSING"
/** In `etag`, which streams don't use: the files are in place and only the row's state is left to change. */
private const val PLACED = "placed"
private const val MAX_PLAYLIST = 10L shl 20

/** Numbers that are fixed in production and shrunk by tests. */
class StreamTuning(val minRetryMs: Long = 500, val progressMs: Long = 250, val checkpointMs: Long = 1000, val receivedStep: Long = 4L shl 20)

/** A playlist or manifest request, with a cap on the size of the answer. */
class PlaylistFetch(
    private val clients: HttpClients,
    private val settings: Settings,
    private val ctx: RequestContext,
    private val allowBadCert: Boolean = false,
    private val hadProgress: Boolean = false,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    suspend operator fun invoke(url: HttpUrl): Text = withContext(Dispatchers.IO) {
        val followed = follow(
            clients.client(allowBadCert), ctx, url, null, null, settings.string("net.redirectDowngrade"), settings.long("net.connectTimeout"),
        )
        followed.open.use { open ->
            val r = open.response
            if (r.code != 200 && r.code != 206) throw statusError(r, clock(), hadProgress)
            try {
                val source = r.body.source()
                if (source.request(MAX_PLAYLIST + 1)) throw TrawlError("E-53")
                Text(followed.url, source.readByteArray())
            } catch (e: IOException) {
                throw classifyIo(e, afterHeaders = true)
            }
        }
    }
}

/**
 * HLS and DASH (study 04 section 10). The plan and the pieces live in Room, the piece files in a private folder per
 * download. A piece is finished when its `.seg` file is there and its row says DONE, so any stop keeps them.
 * [step] is called between the steps of placing the files; tests throw from it to stand for a kill.
 */
class StreamRunner(
    private val db: TrawlDb,
    private val store: EngineStore,
    private val files: FileStore,
    private val dirOf: (Long) -> File,
    private val settings: Settings,
    private val clients: HttpClients,
    private val gate: HostGate,
    private val conditions: () -> Conditions = { Conditions() },
    private val tuning: StreamTuning = StreamTuning(),
    private val clock: () -> Long = System::currentTimeMillis,
    private val rng: Random = Random.Default,
    private val step: (String) -> Unit = {},
) : Runner {
    private val segments get() = db.segments()

    override suspend fun run(download: Download, host: RunnerHost) = withContext(Dispatchers.IO) { Run(download, host).go() }

    /** Removes what a download left behind: its pieces and anything half written. */
    fun discard(id: Long) {
        val dir = dirOf(id)
        Placing(files, dir).discard()
        dir.deleteRecursively()
    }

    private inner class Run(var d: Download, val host: RunnerHost) {
        val dir = dirOf(d.id)
        val placing = Placing(files, dir, Constraints.duplicate(d, settings) == "replace")
        lateinit var ctx: RequestContext
        lateinit var url: HttpUrl
        val rows = ConcurrentHashMap<Long, Segment>()
        val bytes = ConcurrentHashMap<Long, Long>()
        val keys = ConcurrentHashMap<String, ByteArray>()
        val successes = AtomicInteger()
        val refreshLock = Mutex()
        val keyLock = Mutex()
        var refreshedAt = -1
        val overrides get() = Constraints.overrides(d)
        val policy get() = settings.string("st.missingSegment")

        suspend fun update(change: (Download) -> Download) { d = host.update(change) }

        fun piece(s: Segment) = File(dir, "${s.id}.seg")

        suspend fun go() {
            if (d.etag == PLACED) return tidy()
            url = d.url.toHttpUrlOrNull() ?: throw TrawlError("E-35")
            ctx = RequestContext(
                d.url, store.headers(d.id), store.cookies(d.id), d.pageUrl, clients.userAgent(d.userAgent),
                store.credential(d.id, url.host),
            )
            // New, or started over: nothing from before is trusted.
            if (d.resumable != true) forgetPieces()
            dir.mkdirs()
            var all = segments.all(d.id)
            val planned = all.isEmpty()
            // "Merge what we have" only means something when there is something.
            val partial = "mergePartial" in overrides && all.any { it.status == DONE }
            if (planned) all = plan() else {
                val lost = all.filter { it.status == DONE && !piece(it).exists() }
                lost.forEach { segments.mark(it.id, PENDING, -1, 0) }
                if (lost.isNotEmpty()) all = segments.all(d.id)
                all.forEach { rows[it.id] = it }
                if (!partial && all.any { it.status != DONE && (d.state != State.MERGING || it.status == PENDING) }) refresh()
                all = rows.values.toList()
            }
            if (!partial && d.state != State.MERGING) {
                all.filter { it.status == MISSING }.forEach { segments.mark(it.id, PENDING, -1, it.receivedBytes) }
                all = segments.all(d.id)
            }
            rows.clear()
            all.forEach { rows[it.id] = it }
            val pending = !partial && all.any { it.status == PENDING }
            // The engine lets a stream go from Downloading to Merging only.
            if (d.state == State.PROBING) state(State.DOWNLOADING)
            if (d.state == State.MERGING && pending) update { it.copy(state = State.DOWNLOADING) }
            if (pending) download()
            if (!partial && policy != "skip" && d.state != State.MERGING) {
                missing().minByOrNull { it.seq }?.let { throw missingPiece(it) }
            }
            merge()
        }

        suspend fun state(s: State) {
            host.setState(s)
            d = d.copy(state = s)
        }

        fun missing() = rows.values.filter { it.status == MISSING && !it.trackId.startsWith("sub:") }
        fun missingPiece(s: Segment) = TrawlError("E-12", mapOf("n" to (maxOf(s.seq, 0) + 1).toString()))

        suspend fun forgetPieces() {
            placing.discard()
            dir.deleteRecursively()
            segments.deleteFor(d.id)
            segments.deleteKeys(d.id)
        }

        fun fetcher() = PlaylistFetch(clients, settings, ctx, d.allowBadCert, d.downloadedBytes > 0, clock)

        // ── planning ─────────────────────────────────────────────────────────

        inner class Chosen(val manifest: Manifest, val video: Option, val audio: Option?, val subtitles: List<Option>) {
            val tracks = listOf("video" to video) + listOfNotNull(audio?.let { "audio" to it }) + subtitles.map { "sub:${it.id}" to it }
        }

        suspend fun choose(saved: StreamPlan?): Chosen {
            val fetch = fetcher()
            val manifest = readManifest(url) { fetch(it) }
            val video = Selection.video(manifest.videos, saved?.videoId, settings)
            val audio = Selection.audio(manifest.audiosFor(video), saved?.audioId, settings)
            val subs = Selection.subtitles(manifest.subtitlesFor(video), saved?.subtitleIds?.split(',')?.filter { it.isNotEmpty() }, settings)
            return Chosen(manifest, video, audio, subs)
        }

        fun rowsFor(track: String, pieces: List<Piece>): List<Segment> {
            fun row(seq: Int, c: Chunk, ms: Long, init: Int?) = Segment(
                downloadId = d.id, trackId = track, seq = seq, url = c.url, byteOffset = c.offset, byteLength = c.length,
                durationMs = ms, initSeq = init, keyUri = c.keyUri, iv = c.iv,
            )
            val inits = pieces.filter { it.init != null }.distinctBy { it.group }.map { row(-(it.group + 1), it.init!!, 0, null) }
            return inits + pieces.mapIndexed { i, p -> row(i, p.chunk, p.durationMs, -(p.group + 1)) }
        }

        suspend fun plan(): List<Segment> {
            val c = choose(segments.plan(d.id))
            // Every playlist is read, and refused if it must be, before the first piece is asked for.
            val loaded = c.tracks.map { (track, option) -> track to option.pieces() }
            val video = loaded.first().second
            val duration = video.sumOf { it.durationMs }
            val lengths = video.map { it.chunk.length }
            val estimate = when {
                lengths.all { it != null } -> loaded.sumOf { (_, p) -> p.sumOf { it.chunk.length ?: 0 } }
                c.video.bandwidth != null && duration > 0 -> c.video.bandwidth * duration / 8000
                else -> -1
            }
            val joined = loaded.any { (_, p) -> p.any { it.init != null } } || c.manifest.type == DownloadType.DASH
            val ext = if (settings.string("st.container") == "ts" && !joined) "ts" else "mp4"
            val name = StreamNames.file(
                d.finalName, "name" in overrides, url, c.manifest.title,
                c.video.height.takeIf { c.manifest.videos.size > 1 }, ext, settings.bool("fs.keepEmoji"),
            )
            update { it.copy(finalName = name, mimeType = Kinds.mimeForExtension(ext), totalSize = estimate, errorArgs = null) }
            if (Constraints.asksMobile(d, conditions(), settings)) throw TrawlError("E-47", mapOf("size" to estimate.toString()))
            if (estimate > 0) room(estimate, estimate)
            segments.insertAll(loaded.flatMap { (track, pieces) -> rowsFor(track, pieces) })
            segments.putPlan(
                StreamPlan(
                    d.id, c.video.id, c.audio?.id, c.subtitles.joinToString(",") { it.id }, c.video.label, c.audio?.label,
                    c.subtitles.joinToString(", ") { it.label }.ifEmpty { null }, ext, duration,
                ),
            )
            // From here the pieces are kept. A kill before this line plans again.
            update { it.copy(resumable = true) }
            host.checkpoint(emptyList(), 0)
            return segments.all(d.id).onEach { rows[it.id] = it }
        }

        /** R-STR-5: addresses may have been signed again. Pieces are matched by their place; a different list is E-06. */
        suspend fun refresh() {
            val c = choose(segments.plan(d.id))
            val changed = ArrayList<Pair<Long, Segment>>()
            for ((track, old) in rows.values.groupBy { it.trackId }) {
                val option = c.tracks.firstOrNull { it.first == track }?.second ?: throw TrawlError("E-06")
                val fresh = rowsFor(track, option.pieces()).associateBy { it.seq }
                if (fresh.size != old.size) throw TrawlError("E-06")
                for (s in old) {
                    val n = fresh[s.seq] ?: throw TrawlError("E-06")
                    if (kotlin.math.abs(n.durationMs - s.durationMs) > 500 || n.byteLength != s.byteLength) throw TrawlError("E-06")
                    changed += s.id to n
                }
            }
            // Other workers go on finishing pieces meanwhile, so only the address columns are written.
            for ((id, n) in changed) {
                segments.readdress(id, n.url, n.byteOffset, n.keyUri, n.iv)
                rows.computeIfPresent(id) { _, s -> s.copy(url = n.url, byteOffset = n.byteOffset, keyUri = n.keyUri, iv = n.iv) }
            }
        }

        /** True when [stale]'s address has changed, after reading the playlist again if that may help. */
        suspend fun refreshed(stale: Segment): Boolean = refreshLock.withLock {
            fun differs() = rows.getValue(stale.id).let { it.url != stale.url || it.keyUri != stale.keyUri }
            // Read it again only once until something gets through.
            if (!differs() && refreshedAt != successes.get()) {
                refreshedAt = successes.get()
                refresh()
            }
            differs()
        }

        // ── downloading ──────────────────────────────────────────────────────

        suspend fun download() {
            rows.values.forEach { bytes[it.id] = if (it.status == DONE) it.size.coerceAtLeast(0) else it.receivedBytes }
            val queue = rows.values.filter { it.status == PENDING }.sortedWith(compareBy({ it.seq }, { it.trackId })).map { it.id }
            val next = AtomicInteger()
            try {
                coroutineScope {
                    val reporter = launch { report() }
                    List(settings.int("st.parallel").coerceAtLeast(1)) {
                        launch {
                            while (true) fetch(queue.getOrNull(next.getAndIncrement()) ?: break)
                        }
                    }.joinAll()
                    reporter.cancel()
                }
            } finally {
                withContext(NonCancellable) { runCatching { host.checkpoint(emptyList(), bytes.values.sum()) } }
            }
        }

        suspend fun report() {
            var last = bytes.values.sum()
            var lastAt = clock()
            var checkpointed = lastAt
            var speed = -1.0
            while (true) {
                delay(tuning.progressMs)
                val now = clock()
                val total = bytes.values.sum()
                val inst = (total - last).coerceAtLeast(0) * 1000.0 / (now - lastAt).coerceAtLeast(1)
                speed = if (speed < 0) inst else speed * 0.7 + inst * 0.3
                last = total
                lastAt = now
                val media = rows.values.filter { it.seq >= 0 }
                val whole = media.sumOf { it.durationMs }
                val done = media.filter { it.status == DONE }
                val fraction = if (whole > 0) done.sumOf { it.durationMs }.toDouble() / whole else done.size.toDouble() / media.size.coerceAtLeast(1)
                val size = if (fraction > 0.05) maxOf((total / fraction).toLong(), total) else d.totalSize
                val sp = speed.toLong()
                host.progress(
                    Live(d.id, total, sp, if (size > 0 && sp > 0) (size - total).coerceAtLeast(0) / sp else -1, (fraction * 1000).toInt().coerceIn(0, 1000)),
                )
                if (now - checkpointed >= tuning.checkpointMs) {
                    checkpointed = now
                    if (size > 0) update { it.copy(totalSize = size) }
                    host.checkpoint(emptyList(), total)
                }
            }
        }

        suspend fun finished(s: Segment, status: String, size: Long) {
            segments.mark(s.id, status, size, size.coerceAtLeast(0))
            rows.computeIfPresent(s.id) { _, now -> now.copy(status = status, size = size, receivedBytes = size.coerceAtLeast(0)) }
        }

        fun backoff(n: Int): Long {
            val cap = minOf(settings.long("dl.retry.maxDelay"), settings.long("dl.retry.baseDelay") shl n.coerceAtMost(20))
            return maxOf(tuning.minRetryMs, if (cap <= 0) 0 else rng.nextLong(cap + 1))
        }

        /** One piece with its retries (R-STR-7). Returns with it DONE or MISSING, else throws what stops the download. */
        suspend fun fetch(id: Long) {
            val perPart = if (settings.bool("dl.retry.enabled")) settings.int("dl.retry.perPart") else 0
            var tries = 0
            var absent = 0
            while (true) {
                val s = rows.getValue(id)
                try {
                    val size = once(s)
                    successes.incrementAndGet()
                    finished(s, DONE, size)
                    return
                } catch (e: TrawlError) {
                    currentCoroutineContext().ensureActive()
                    val code = e.httpCode
                    if (code in setOf(401, 403, 404, 410) && refreshed(s)) continue
                    val gone = e.id != "E-50" && (code == 404 || code == 410)
                    val broken = e.id == "E-12"
                    if (gone) {
                        if (++absent < 2 && perPart > 0) { delay(backoff(0)); continue }
                    } else {
                        if (e.id !in TRANSIENT && !broken) throw e
                        e.args["retryAfterMs"]?.toLongOrNull()?.let { gate.block(host(s), clock() + it) }
                        if (e.id == "E-10") gate.learn(host(s), (gate.open(host(s))).coerceAtLeast(1))
                        if (++tries <= perPart) { delay(backoff(tries - 1)); continue }
                        // A server error on this piece alone is a missing piece; anything else is the job's to retry.
                        if (!broken && !(e.id == "E-27" && successes.get() > 0)) throw e
                    }
                    bytes[id] = 0
                    File(dir, "$id.part").delete()
                    finished(s, MISSING, -1)
                    if (policy == "stop" && !s.trackId.startsWith("sub:")) throw missingPiece(s)
                    return
                }
            }
        }

        fun host(s: Segment) = s.url.toHttpUrlOrNull()?.host ?: url.host

        suspend fun key(uri: String): ByteArray = keyLock.withLock { loadKey(uri) }

        private suspend fun loadKey(uri: String): ByteArray {
            keys[uri]?.let { return it }
            val saved = segments.keys(d.id).firstOrNull { it.uri == uri }?.bytes
            val value = saved ?: try {
                val link = uri.toHttpUrlOrNull() ?: throw TrawlError("E-50")
                fetcher()(link).bytes
            } catch (e: TrawlError) {
                // Offline or a busy server is retried like a piece; a refusal is about the key itself.
                if (e.id in TRANSIENT) throw e
                throw TrawlError("E-50", httpCode = e.httpCode, cause = e)
            }
            if (value.size != 16) throw TrawlError("E-50")
            if (saved == null) segments.putKey(StreamKey(d.id, uri, value))
            keys[uri] = value
            return value
        }

        /** One request for one piece. Returns its size once it is safe on disk under its final name. */
        suspend fun once(s: Segment): Long {
            val target = s.url.toHttpUrlOrNull() ?: throw TrawlError("E-53")
            val cipher = s.keyUri?.let { uri ->
                Cipher.getInstance("AES/CBC/PKCS5Padding").apply {
                    init(Cipher.DECRYPT_MODE, SecretKeySpec(key(uri), "AES"), IvParameterSpec(s.iv ?: ByteArray(16)))
                }
            }
            val part = File(dir, "${s.id}.part")
            val length = s.byteLength
            // An encrypted piece starts again: its cipher state is not kept.
            var have = if (cipher != null) 0L else minOf(part.length(), s.receivedBytes)
            if (length != null && have >= length) have = 0
            val start = (s.byteOffset ?: 0) + have
            val range = if (s.byteOffset == null && have == 0L) null else "bytes=$start-" + (length?.let { "${(s.byteOffset ?: 0) + it - 1}" } ?: "")
            val permit = gate.acquire(target.host)
            try {
                val f = follow(
                    clients.client(d.allowBadCert), ctx, target, range, null, settings.string("net.redirectDowngrade"),
                    settings.long("net.connectTimeout"),
                )
                return coroutineScope {
                    // A blocking read only ends when the call is cancelled.
                    val watch = launch { try { awaitCancellation() } finally { f.open.call.cancel() } }
                    try {
                        val r = f.open.response
                        var skip = 0L
                        when (r.code) {
                            206 -> if (range == null || r.header("Content-Range")?.startsWith("bytes $start-") != true) throw TrawlError("E-30")
                            200 -> { skip = s.byteOffset ?: 0; have = 0 }
                            else -> throw statusError(r, clock(), hadProgress = d.downloadedBytes > 0 || successes.get() > 0)
                        }
                        val expected = if (length != null) length - have else r.body.contentLength()
                        save(s, r.body.source().inputStream(), part, have, skip, expected, cipher)
                    } finally {
                        watch.cancel()
                        f.open.close()
                    }
                }
            } finally {
                permit.release()
            }
        }

        suspend fun save(s: Segment, input: java.io.InputStream, part: File, have: Long, skip: Long, expected: Long, cipher: Cipher?): Long {
            val buffer = ByteArray(64 shl 10)
            var got = 0L
            var whole = false
            fun network(e: IOException) = classifyIo(e, afterHeaders = true)
            val out = try {
                FileOutputStream(part, have > 0).also { if (have > 0) it.channel.truncate(have) }
            } catch (e: IOException) { throw mapIo(e) }
            var safe = have
            bytes[s.id] = have
            try {
                var toSkip = skip
                while (toSkip > 0) {
                    val n = try { input.read(buffer, 0, minOf(buffer.size.toLong(), toSkip).toInt()) } catch (e: IOException) { throw network(e) }
                    if (n < 0) throw TrawlError("E-31")
                    toSkip -= n
                }
                while (expected < 0 || got < expected) {
                    val want = if (expected < 0) buffer.size else minOf(buffer.size.toLong(), expected - got).toInt()
                    val n = try { input.read(buffer, 0, want) } catch (e: IOException) { throw network(e) }
                    if (n < 0) break
                    host.throttle(d.id, n)
                    try {
                        if (cipher == null) out.write(buffer, 0, n) else cipher.update(buffer, 0, n)?.let(out::write)
                        got += n
                        if (cipher == null && have + got - safe >= tuning.receivedStep) {
                            out.fd.sync()
                            safe = have + got
                            segments.setReceived(s.id, safe)
                        }
                    } catch (e: IOException) { throw mapIo(e) }
                    bytes[s.id] = have + got
                    currentCoroutineContext().ensureActive()
                }
                if (expected >= 0 && got < expected) throw TrawlError("E-31")
                try {
                    if (cipher != null) out.write(cipher.doFinal())
                    out.fd.sync()
                } catch (e: GeneralSecurityException) {
                    throw TrawlError("E-12", cause = e)
                } catch (e: IOException) { throw mapIo(e) }
                whole = true
            } finally {
                if (!whole && cipher == null) withContext(NonCancellable) {
                    // What is here can be continued with a Range request.
                    if (runCatching { out.fd.sync() }.isSuccess) {
                        val kept = part.length()
                        segments.setReceived(s.id, kept)
                        rows.computeIfPresent(s.id) { _, now -> now.copy(receivedBytes = kept) }
                    }
                }
                out.close()
            }
            val done = piece(s)
            val size = part.length()
            if (!part.renameTo(done)) throw TrawlError("E-60")
            bytes[s.id] = size
            return size
        }

        // ── joining ──────────────────────────────────────────────────────────

        fun room(output: Long, pieces: Long) {
            if ("space" in overrides) return
            if (d.folderUri.startsWith("media:")) files.checkRoom(d.folderUri, output + pieces) // same storage
            else {
                files.checkRoom(d.folderUri, output)
                if (pieces > 0) files.checkRoom(dir.path, pieces)
            }
        }

        fun source(track: String): Source {
            val mine = rows.values.filter { it.trackId == track }
            val inits = mine.filter { it.seq < 0 }.associateBy { it.seq }
            return Source(
                mine.filter { it.seq >= 0 }.groupBy { -(it.initSeq ?: -1) - 1 }.mapValues { (group, list) ->
                    val init = inits[-(group + 1)]
                    val pieces = if (init != null && init.status != DONE) emptyList() else list.filter { it.status == DONE }.sortedBy { it.seq }.map(::piece)
                    Group(list.sumOf { it.durationMs } * 1000, if (pieces.isEmpty() || init == null) pieces else listOf(piece(init)) + pieces)
                },
            )
        }

        private fun Source.first(): File? = groups.toSortedMap().values.firstOrNull { it.files.isNotEmpty() }?.files?.first()

        /** The extension for one source's pieces as they are. */
        fun rawExt(source: Source, audio: Boolean): String {
            val head = ByteArray(12)
            source.first()?.inputStream()?.use { it.read(head) }
            val text = String(head, Charsets.ISO_8859_1)
            return when {
                head[0] == 0x47.toByte() -> "ts"
                text.startsWith("ID3") || (head[0] == 0xFF.toByte() && head[1].toInt() and 0xF6 == 0xF0) -> "aac"
                head[0] == 0x1A.toByte() && head[1] == 0x45.toByte() -> "webm"
                audio -> "m4a"
                else -> "mp4"
            }
        }

        /** Saved with the finished row. */
        val marks = LinkedHashSet<String>()
        fun warn(token: String) { marks += token }

        suspend fun merge() {
            if (d.state != State.MERGING) state(State.MERGING)
            try {
                join()
            } catch (e: Exception) {
                if (e !is CancellationException && e !is TrawlError) throw e
                // The engine can only pause, retry or stop a stream from Downloading; Merging would be refused.
                withContext(NonCancellable) {
                    runCatching {
                        update {
                            val kept = it.fileUri?.takeIf(files::exists)
                            it.copy(state = if (it.state == State.MERGING) State.DOWNLOADING else it.state, fileUri = kept)
                        }
                    }
                }
                throw e
            }
        }

        suspend fun join() {
            val tracks = listOfNotNull("video", "audio".takeIf { a -> rows.values.any { it.trackId == a } })
            val sources = tracks.map(::source)
            if (sources.first().first() == null) throw TrawlError("E-12", mapOf("n" to "1"))
            marks.clear()
            if (missing().isNotEmpty() || rows.values.any { it.status != DONE && !it.trackId.startsWith("sub:") }) warn("gaps")
            val total = sources.sumOf { s -> s.groups.values.sumOf { g -> g.files.sumOf { it.length() } } }
            if (d.fileUri?.let(files::exists) != true) room(total, 0)

            var shown = 0L
            val context = currentCoroutineContext()
            fun progress(before: Long): (Long) -> Unit = { n ->
                context.ensureActive()
                val now = clock()
                if (now - shown >= tuning.progressMs) {
                    shown = now
                    host.progress(Live(d.id, total, 0, -1, ((before + n) * 1000 / total.coerceAtLeast(1)).toInt().coerceIn(0, 999)))
                }
            }
            val raw = sources.mapIndexed { i, s -> rawExt(s, tracks[i] == "audio") }
            val single = sources.size == 1
            val asTs = "saveAsTs" in overrides
            val fallback = settings.bool("st.tsFallback")
            val keepRaw = asTs || settings.string("st.container") == "ts"
            var apart = "saveTracksSeparately" in overrides || (asTs && !single)
            val formats = if (apart) emptyList() else try { Merger.formats(sources) } catch (e: TrawlError) { throw e } catch (e: Exception) { emptyList() }
            val audioOnly = formats.isNotEmpty() && formats.none { it.sampleMimeType?.startsWith("video/") == true }

            var main: Pair<String, suspend (WorkFile) -> Unit>
            val plain: Pair<String, suspend (WorkFile) -> Unit> =
                (if (raw[0] == "mp4" && audioOnly) "m4a" else raw[0]) to { w -> Merger.concat(w, sources[0], progress(0)) }
            var joined = false
            when {
                apart -> main = plain
                single && keepRaw && (raw[0] == "ts" || raw[0] == "aac") -> main = plain
                Merger.fitsMp4(formats) -> {
                    joined = true
                    main = (if (audioOnly) "m4a" else "mp4") to { w -> Merger.mp4(w, sources, progress(0)) }
                }
                single && fallback -> { warn("tsFallback"); main = plain }
                // Nothing readable is bad data; a readable track that MP4 can't hold is a format problem.
                else -> throw TrawlError(if (formats.isEmpty()) "E-13" else "E-51")
            }
            val placed = try {
                put("main", main.first, main.second)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                val disk = generateSequence(e as Throwable) { it.cause }.filterIsInstance<TrawlError>().firstOrNull()
                if (disk != null) throw disk
                if (!joined) throw mapIo(e)
                Log.w("Trawl", "Join failed: ${e.javaClass.simpleName}")
                if (!(single && fallback && raw[0] == "ts")) throw TrawlError("E-13", cause = e)
                placing.discard("main")
                update { it.copy(fileUri = null) }
                warn("tsFallback")
                put("main", plain.first, plain.second)
            }
            step("main placed")
            val saved = placed.file
            val base = StreamNames.base(saved.name)
            if (apart) for (i in 1 until sources.size) {
                beside("track$i", "$base.${tracks[i]}.${raw[i]}", d.folderUri) { w -> Merger.concat(w, sources[i], progress(0)) }
            }
            subtitles(base)
            step("before row")
            val size = placed.size
            update {
                it.copy(fileUri = saved.uri, finalName = saved.name, totalSize = size, etag = PLACED, warnings = (it.warnings?.split(',').orEmpty() + marks).distinct().joinToString(",").ifEmpty { null })
            }
            host.checkpoint(emptyList(), size.coerceAtLeast(0))
            step("row saved")
            tidy()
        }

        suspend fun put(key: String, ext: String, fill: suspend (WorkFile) -> Unit): Placed {
            val name = "${StreamNames.base(d.finalName)}.$ext"
            if (name != d.finalName) {
                // A new name is only reserved while there is no file.
                placing.discard(key)
                d.fileUri?.let(files::delete)
                update { it.copy(fileUri = null) }
                update { it.copy(finalName = name, mimeType = Kinds.mimeForExtension(ext)) }
            }
            return placing.place(key, d, known = d.fileUri, opened = { uri ->
                if (d.fileUri != uri) {
                    update { it.copy(fileUri = uri) }
                    host.checkpoint(emptyList(), d.downloadedBytes)
                }
                step("work file")
            }, fill = fill)
        }

        /** A second file next to the video: a subtitle, or the sound saved on its own. */
        suspend fun beside(key: String, name: String, folder: String, fill: suspend (WorkFile) -> Unit) {
            val row = d.copy(
                folderUri = folder, finalName = name, tempName = if (settings.bool("dl.partSuffix")) "$name.trawlpart" else name,
                fileUri = null, mimeType = null,
            )
            placing.place(key, row, fill = fill)
        }

        suspend fun subtitles(base: String) {
            val tracks = rows.values.filter { it.trackId.startsWith("sub:") && it.seq >= 0 && it.status == DONE }.groupBy { it.trackId }
            if (tracks.isEmpty()) return
            val folder = if (settings.bool("st.subtitlesNextToVideo")) d.folderUri else files.folderFor("subtitle")
            val used = HashSet<String>()
            tracks.toSortedMap().entries.forEachIndexed { i, (track, list) ->
                val pieces = list.sortedBy { it.seq }.map(::piece)
                val ttml = pieces.first().inputStream().use { val h = ByteArray(5); it.read(h); String(h) }.startsWith("<")
                val tag = track.removePrefix("sub:").split('|').getOrNull(1).orEmpty().filter { it.isLetterOrDigit() || it == '-' }.ifEmpty { "sub" }
                val name = "$base.${if (used.add(tag)) tag else "$tag${i + 1}"}.${if (ttml) "ttml" else "vtt"}"
                beside("sub$i", name, folder) { w -> joinText(w, pieces) }
            }
        }

        /** WebVTT pieces each carry a header; only the first one stays. */
        fun joinText(out: WorkFile, pieces: List<File>) {
            out.setLength(0)
            var at = 0L
            pieces.forEachIndexed { i, f ->
                var text = f.readText().removePrefix("\uFEFF").replace("\r\n", "\n")
                if (i > 0 && text.startsWith("WEBVTT")) text = text.substringAfter("\n\n", "")
                val data = (text.trimEnd('\n') + "\n\n").toByteArray()
                out.writeAt(at, data, data.size)
                at += data.size
            }
            out.flush()
        }

        /** The pieces go once the files are in place, unless the person keeps them. */
        fun tidy() {
            if (settings.bool("st.keepSegments")) placing.forget() else dir.deleteRecursively()
        }
    }

    private companion object {
        val TRANSIENT = setOf("E-10", "E-16a", "E-16b", "E-21", "E-22", "E-27", "E-31")
    }
}
