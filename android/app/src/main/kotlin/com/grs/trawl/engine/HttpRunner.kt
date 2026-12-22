package com.grs.trawl.engine

import com.grs.trawl.data.Download
import com.grs.trawl.data.Part
import com.grs.trawl.data.State
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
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
import okhttp3.HttpUrl.Companion.toHttpUrl
import okio.BufferedSource
import okio.GzipSource
import okio.InflaterSource
import okio.buffer
import java.io.FileNotFoundException
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.zip.Inflater
import kotlin.random.Random

/** Numbers that are fixed in production and shrunk by tests. */
class RunnerTuning(
    val minRetryMs: Long = 500,
    val splitMinBytes: Long = 2L shl 20,
    val bufferSize: Int = 128 shl 10,
    val checkpointMs: Long = 1000,
    val checkpointBytes: Long = 4L shl 20,
    val progressMs: Long = 250,
)

/**
 * Runs one HTTP download (study 04: sections 2 to 7). One call is one attempt of the whole job: it probes or resumes,
 * runs part workers, saves checkpoints (flush first, then store), checks the checksum and puts the file in place.
 * Part level retries (R-RETRY-4) happen inside; the job level (back-off, give-up) belongs to the engine.
 * Dynamic splitting adapted from AB Download Manager `PartSplitSupport` (Apache-2.0).
 */
class HttpRunner(
    private val store: EngineStore,
    private val files: FileStore,
    private val settings: Settings,
    private val clients: HttpClients,
    private val gate: HostGate,
    private val prober: Prober,
    private val clock: () -> Long = System::currentTimeMillis,
    private val conditions: () -> Conditions = { Conditions() },
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val tuning: RunnerTuning = RunnerTuning(),
    private val rng: Random = Random.Default,
) : Runner {

    override suspend fun run(download: Download, host: RunnerHost) = Run(download, host).go()

    /** One part of the file. [pos] moves only after the bytes are written. */
    private class P(val idx: Int, val start: Long, end: Long, pos: Long, done: Boolean, retries: Int) {
        @Volatile var end = end
        val pos = AtomicLong(pos)
        @Volatile var done = done
        @Volatile var active = false
        @Volatile var failed = false
        @Volatile var retries = retries
        @Volatile var badRange = 0
        @Volatile var rejected = 0
        /** For [Slice.speed]. */
        var tickPos = pos
        var speed = 0.0
    }

    private class Attempt {
        @Volatile var bytes = 0L
        @Volatile var headers = false
        val stalled = AtomicBoolean()
    }

    private inner class Run(var d: Download, val host: RunnerHost) {
        val parts = mutableListOf<P>()
        val mutex = Mutex()
        lateinit var file: WorkFile
        lateinit var ctx: RequestContext
        lateinit var startUrl: HttpUrl
        lateinit var originalUrl: HttpUrl
        val client by lazy { clients.client(d.allowBadCert) }
        val connectMs = settings.long("net.connectTimeout")
        val readMs = settings.long("net.readTimeout")
        val downgrade = settings.string("net.redirectDowngrade")
        val total = AtomicLong()
        val progressEver = AtomicBoolean()
        @Volatile var useOriginal = false
        @Volatile var lastError: TrawlError? = null
        @Volatile var decode: String? = null
        val running = AtomicInteger()
        val allowed = AtomicInteger(Int.MAX_VALUE)
        /** Connections this download holds. */
        val connected = AtomicInteger()
        val askingFirst = AtomicBoolean()
        val hostName get() = (if (useOriginal) originalUrl else startUrl).host
        val ifRange: String?
            get() = d.etag?.takeIf { it.startsWith("\"") } ?: d.lastModified
        val overrides get() = Constraints.overrides(d)

        suspend fun go() {
            // A kill after the file was put in place and before the row said so (SAF and copies change the uri).
            if (d.state == State.MERGING && d.fileUri?.let(files::exists) == false) {
                files.findFinished(d)?.let { saved ->
                    d = host.update { it.copy(fileUri = saved.uri, finalName = saved.name) }
                    return
                }
            }
            try {
                startUrl = (d.finalUrl ?: d.url).toHttpUrl()
                originalUrl = d.url.toHttpUrl()
            } catch (e: IllegalArgumentException) {
                throw TrawlError("E-35", cause = e)
            }
            ctx = RequestContext(
                d.url, store.headers(d.id), store.cookies(d.id), d.pageUrl, clients.userAgent(d.userAgent),
                store.credential(d.id, originalUrl.host),
            )
            var stored = store.parts(d.id).sortedBy { it.idx }
            if (d.fileUri == null) stored = emptyList()
            if ("keepPartial" in overrides && stored.isNotEmpty()) return finishPartial(stored)
            if (stored.any { !it.done } && d.resumable == false && d.downloadedBytes > 0) {
                // R-RES-4: a single stream that can't continue.
                if (settings.string("dl.nonResumable") != "restart" && d.downloadedBytes >= ONE_MIB) throw TrawlError("E-07")
                stored = emptyList()
            }
            var first: Open? = null
            var firstPermit: HostGate.Permit? = null
            try {
                if (stored.isNotEmpty()) {
                    openExisting(stored)
                    if (parts.isEmpty()) {
                        val (o, p) = freshStart()
                        first = o; firstPermit = p
                    } else d = host.update { it.copy(errorArgs = null) }
                } else {
                    val (o, p) = freshStart()
                    first = o; firstPermit = p
                }
                if (parts.isNotEmpty() && !parts.all { it.done }) download(first, firstPermit)
                first = null; firstPermit = null
            } finally {
                first?.close()
                firstPermit?.release()
                withContext(NonCancellable) {
                    if (this@Run::file.isInitialized) {
                        try { checkpoint() } catch (e: IOException) { if (lastError == null) lastError = classifyLocal(e) }
                        runCatching { file.close() }
                    }
                }
            }
            finish()
        }

        // ── start ────────────────────────────────────────────────────────────

        /** R-REC-1: parts are only trusted when the file is there and as long as the saved positions say. */
        suspend fun openExisting(stored: List<Part>) {
            try {
                file = files.openWork(d)
            } catch (e: TrawlError) {
                if (e.id == "E-40") {
                    d = host.update { it.copy(fileUri = null, downloadedBytes = 0) }
                    host.checkpoint(emptyList(), 0)
                }
                throw e
            }
            val maxPos = stored.maxOf { it.offset }
            if (runCatching { file.length() }.getOrDefault(0) < maxPos) {
                // E-43: the record is ahead of the file. Nothing is trusted; start again quietly.
                file.close()
                d = host.update { it.copy(downloadedBytes = 0) }
                return
            }
            stored.forEach { parts += P(it.idx, it.start, it.end, it.offset, it.done, it.retryCount) }
            total.set(parts.sumOf { it.pos.get() - it.start })
            if ("space" !in overrides && d.totalSize > 0) files.checkRoom(d.folderUri, (d.totalSize - total.get()).coerceAtLeast(0))
        }

        /** R-PROBE-1/2: the first request, whose open connection becomes part 1. */
        suspend fun freshStart(): Pair<Open?, HostGate.Permit?> {
            parts.clear()
            total.set(0)
            val permit = gate.acquire(startUrl.host, first = true)
            var pr: ProbeResult? = null
            try {
                pr = try {
                    prober.probe(client, ctx, d, startUrl, downgrade, connectMs)
                } catch (e: TrawlError) {
                    e.args["retryAfterMs"]?.toLongOrNull()?.let { gate.block(startUrl.host, clock() + it) }
                    throw e
                }
                permit.markHealthy()
                val named = "name" in overrides || d.fileUri != null
                d = host.update {
                    it.copy(
                        finalUrl = pr.finalUrl.toString().takeIf { u -> u != it.url }, totalSize = pr.total, resumable = pr.resumable,
                        etag = pr.etag, lastModified = pr.lastModified, mimeType = it.mimeType ?: pr.mime,
                        finalName = if (named) it.finalName else pr.name,
                        expectedHashType = it.expectedHashType ?: pr.hash?.first, expectedHash = it.expectedHash ?: pr.hash?.second,
                        errorArgs = null,
                    )
                }
                startUrl = pr.finalUrl
                decode = if (pr.decode) pr.open?.response?.header("Content-Encoding")?.trim()?.lowercase() else null
                if (Constraints.asksMobile(d, conditions(), settings)) throw TrawlError("E-47", mapOf("size" to d.totalSize.toString()))
                if ("space" !in overrides && d.totalSize > 0) files.checkRoom(d.folderUri, d.totalSize)
                file = files.openWork(d)
                if (d.fileUri != file.uri) d = host.update { it.copy(fileUri = file.uri) }
                try {
                    file.setLength(0)
                    if (settings.bool("dl.preallocate") && d.totalSize > 0 && pr.resumable) file.setLength(d.totalSize)
                } catch (e: IOException) { throw classifyLocal(e) }
                if (pr.zeroByte) {
                    host.setState(State.DOWNLOADING)
                    permit.release()
                    return null to null
                }
                plan(pr)
                parts[0].active = true
                checkpoint()
                host.setState(State.DOWNLOADING)
                val open = pr.open
                return open to permit
            } catch (e: Throwable) {
                pr?.close()
                permit.release()
                throw e
            }
        }

        /** R-SPLIT-1: equal ranges, the last takes the rest. Unknown size, no resume and decoded bodies are one part. */
        fun plan(pr: ProbeResult) {
            val minPart = settings.long("dl.minPartSize")
            val size = pr.total
            val effective = minOf(d.maxParts ?: settings.int("dl.parts"), gate.cap(startUrl.host))
            val n = if (!pr.resumable || size < 0 || pr.decode || size < 2 * minPart) 1
            else minOf(effective.toLong(), (size + minPart - 1) / minPart).toInt().coerceAtLeast(1)
            if (n == 1) {
                parts += P(0, 0, if (size >= 0 && !pr.decode) size - 1 else -1, 0, false, 0)
            } else {
                val each = size / n
                for (i in 0 until n) {
                    val s = i * each
                    parts += P(i, s, if (i == n - 1) size - 1 else s + each - 1, s, false, 0)
                }
            }
        }

        // ── downloading ──────────────────────────────────────────────────────

        suspend fun download(first: Open?, firstPermit: HostGate.Permit?) {
            gate.maxParts(hostName)
            val pending = parts.count { !it.done }
            val effective = minOf(d.maxParts ?: settings.int("dl.parts"), gate.cap(hostName))
            val n = (if (d.resumable == true) minOf(effective, pending) else 1).coerceAtLeast(1)
            running.set(n)
            allowed.set(n)
            val pre = if (first != null) parts.first { !it.done } else null
            pre?.active = true
            coroutineScope {
                val coordinator = launch { coordinate() }
                val workers = (0 until n).map { i ->
                    launch(io) { worker(if (i == 0) pre else null, if (i == 0) first else null, if (i == 0) firstPermit else null) }
                }
                workers.joinAll()
                coordinator.cancel()
            }
            if (!parts.all { it.done }) throw lastError ?: TrawlError("E-22")
        }

        /** Progress every 250 ms, a checkpoint every second or 4 MiB (R-FILE-4, R-FILE-5). */
        suspend fun coordinate() {
            var lastCp = clock()
            var lastCpBytes = total.get()
            var lastTick = clock()
            var lastBytes = total.get()
            var speed = -1.0
            while (true) {
                delay(tuning.progressMs)
                val now = clock()
                val bytes = total.get()
                val inst = (bytes - lastBytes) * 1000.0 / (now - lastTick).coerceAtLeast(1)
                speed = if (speed < 0) inst else speed * 0.7 + inst * 0.3
                share((now - lastTick).coerceAtLeast(1))
                lastTick = now; lastBytes = bytes
                val size = d.totalSize
                val sp = speed.toLong()
                host.progress(
                    Live(d.id, bytes, sp, if (size > 0 && sp > 0) (size - bytes).coerceAtLeast(0) / sp else -1,
                        if (size > 0) (bytes * 1000 / size).toInt().coerceIn(0, 1000) else -1),
                )
                if (now - lastCp >= tuning.checkpointMs || bytes - lastCpBytes >= tuning.checkpointBytes) {
                    checkpoint()
                    lastCp = clock(); lastCpBytes = bytes
                }
            }
        }

        /** Snapshot, then flush, then store: saved positions never pass what is on disk. */
        suspend fun checkpoint() {
            val snap = snapshot()
            val bytes = snap.sumOf { it.offset - it.start }
            try {
                withContext(io) { file.flush() }
            } catch (e: IOException) {
                throw classifyLocal(e)
            }
            share()
            host.checkpoint(snap, bytes)
        }

        /** Shows where every part is. After a tick of [ms], with the speed of each. */
        suspend fun share(ms: Long = 0) = mutex.withLock {
            LiveParts.put(d.id, d.totalSize, parts.map { p ->
                val pos = p.pos.get()
                if (ms > 0) {
                    val inst = (pos - p.tickPos) * 1000.0 / ms
                    p.speed = if (p.speed == 0.0) inst else p.speed * 0.7 + inst * 0.3
                    p.tickPos = pos
                }
                Slice(p.idx, p.start, p.end, pos, p.done, if (p.done) 0 else p.speed.toLong())
            })
        }

        suspend fun snapshot(): List<Part> = mutex.withLock {
            parts.map { Part(downloadId = d.id, idx = it.idx, start = it.start, end = it.end, offset = it.pos.get(), done = it.done, retryCount = it.retries) }
        }

        suspend fun worker(pre: P?, firstOpen: Open?, firstPermit: HostGate.Permit?) {
            var next = pre
            var fo = firstOpen
            var fp = firstPermit
            while (true) {
                if (next == null && tryPark()) return
                val p = next ?: claim() ?: split() ?: break
                next = null
                val exit = runPart(p, fo, fp)
                fo = null; fp = null
                if (exit) return
            }
            running.decrementAndGet()
        }

        /** A worker over the allowed number leaves (R-SPLIT-3.2). */
        fun tryPark(): Boolean {
            while (true) {
                val r = running.get()
                if (r <= allowed.get()) return false
                if (running.compareAndSet(r, r - 1)) return true
            }
        }

        suspend fun claim(): P? = mutex.withLock { parts.firstOrNull { !it.done && !it.active && !it.failed }?.also { it.active = true } }

        /** R-SPLIT-2: halve the biggest running part when a worker is idle. */
        suspend fun split(): P? {
            if (d.resumable != true || d.totalSize < 0 || !settings.bool("dl.dynamicSplit") || decode != null) return null
            if (gate.open(hostName) >= gate.cap(hostName)) return null
            return mutex.withLock {
                val donor = parts.filter { !it.done && it.active && it.end >= 0 }.maxByOrNull { it.end + 1 - it.pos.get() } ?: return@withLock null
                val pos = donor.pos.get()
                val rem = donor.end + 1 - pos
                if (rem <= tuning.splitMinBytes) return@withLock null
                val mid = (pos + rem / 2) and 4095L.inv()
                if (mid - pos < 4L * tuning.bufferSize) return@withLock null
                val np = P(parts.maxOf { it.idx } + 1, mid, donor.end, mid, false, 0).also { it.active = true }
                donor.end = mid - 1
                parts += np
                np
            }
        }

        fun backoff(n: Int): Long {
            val cap = minOf(settings.long("dl.retry.maxDelay"), settings.long("dl.retry.baseDelay") shl n.coerceAtMost(20))
            return maxOf(tuning.minRetryMs, if (cap <= 0) 0 else rng.nextLong(cap + 1))
        }

        fun transient(e: TrawlError): Boolean = e.id in TRANSIENT || (settings.bool("dl.retry.hardErrors") && e.id in setOf("E-05", "E-25"))

        /** Returns true when this worker should leave. */
        suspend fun runPart(p: P, firstOpen: Open?, firstPermit: HostGate.Permit?): Boolean {
            var open = firstOpen
            var permit = firstPermit
            if (permit != null) connected.incrementAndGet()
            val perPart = if (settings.bool("dl.retry.enabled")) settings.int("dl.retry.perPart") else 0
            try {
                while (true) {
                    val at = Attempt()
                    try {
                        if (p.end >= 0 && p.pos.get() > p.end) { p.done = true; return false }
                        if (open == null) {
                            if (d.resumable == false && p.pos.get() > p.start) restartPart(p)
                            // Resumed, and nothing connected yet: this is the download's first connection.
                            val isFirst = connected.get() == 0 && askingFirst.compareAndSet(false, true)
                            try {
                                permit = gate.acquire(hostName, isFirst)
                                connected.incrementAndGet()
                            } finally {
                                if (isFirst) askingFirst.set(false)
                            }
                        }
                        fetch(p, open, permit!!, at)
                        return false
                    } catch (c: CancellationException) {
                        throw c
                    } catch (_: GaveWay) {
                        // [connected] was lowered when it gave way. The rest of the part is taken up again when there is room.
                        permit?.release(); permit = null
                        return false
                    } catch (t: Throwable) {
                        open?.close(); open = null
                        if (permit != null) connected.decrementAndGet()
                        permit?.release(); permit = null
                        val te = t as? TrawlError ?: if (t is IOException) classifyIo(t, at.headers, at.stalled.get()) else throw t
                        if (at.bytes > 0) { p.retries = 0; p.rejected = 0; p.badRange = 0 }
                        val ra = te.args["retryAfterMs"]?.toLongOrNull()
                        if (ra != null) gate.block(hostName, clock() + ra)
                        if (te.id == "E-10" || (te.id == "E-22" && !at.headers && at.bytes == 0L)) {
                            if (learn()) {
                                p.active = false
                                if (tryPark()) return true
                            }
                        }
                        if (te.httpCode in REJECTED && !settings.bool("dl.retry.hardErrors")) {
                            p.rejected++
                            if (p.rejected == 1) continue
                            if (p.rejected == 2 && !useOriginal && startUrl != originalUrl) { useOriginal = true; continue }
                            throw te
                        }
                        if (te.id == "E-30") {
                            if (p.badRange++ == 0) continue
                            throw te
                        }
                        if (!transient(te)) throw te
                        if (++p.retries > perPart) {
                            p.failed = true
                            lastError = te
                            return false
                        }
                        delay(maxOf(backoff(p.retries - 1), ra ?: 0))
                    }
                }
            } finally {
                if (permit != null) connected.decrementAndGet()
                permit?.release()
                open?.close()
                p.active = false
            }
        }

        /** Another download waits for its first connection to this site, and this one has more than one. */
        fun mustGiveWay(): Boolean {
            if (d.resumable != true) return false
            while (true) {
                val c = connected.get()
                if (c <= 1) return false
                if (!connected.compareAndSet(c, c - 1)) continue
                if (gate.giveWay(hostName)) return true
                connected.incrementAndGet()
                return false
            }
        }

        /** R-SPLIT-3.2: a refusal while others work means the host allows only that many. True when this download must shrink. */
        suspend fun learn(): Boolean {
            if (!settings.bool("dl.autoReduceParts")) return false
            val healthy = gate.healthy(hostName)
            if (healthy < 1) return false
            val limit = maxOf(1, minOf(gate.open(hostName), healthy))
            gate.learn(hostName, limit)
            allowed.getAndUpdate { minOf(it, limit) }
            host.note("E-10", mapOf("limit" to limit.toString()))
            return true
        }

        /** The single stream starts again from zero (R-RES-4); beyond 1 MiB only when the person chose that. */
        fun restartPart(p: P) {
            if (total.get() >= ONE_MIB && settings.string("dl.nonResumable") != "restart") throw TrawlError("E-07")
            total.addAndGet(-(p.pos.get() - p.start))
            p.pos.set(p.start)
        }

        // ── one request ──────────────────────────────────────────────────────

        suspend fun fetch(p: P, firstOpen: Open?, permit: HostGate.Permit, at: Attempt) = withContext(io) {
            val from = p.pos.get()
            val ranged = d.resumable == true
            val validators = ifRange
            val overlap = if (firstOpen == null && ranged && validators == null && from > p.start) minOf(OVERLAP, from - p.start).toInt() else 0
            val open = firstOpen ?: run {
                val end = p.end
                val range = if (!ranged) null else if (end >= 0) "bytes=${from - overlap}-$end" else "bytes=${from - overlap}-"
                val f = follow(client, ctx, if (useOriginal) originalUrl else startUrl, range, if (range != null) validators else null, downgrade, connectMs)
                f.open
            }
            at.headers = true
            try {
                val r = open.response
                var skip = 0L
                if (firstOpen == null) {
                    when (r.code) {
                        206 -> {
                            val m = CONTENT_RANGE.matchEntire(r.header("Content-Range").orEmpty().trim())
                                ?: throw TrawlError("E-30", mapOf("why" to "no Content-Range"))
                            val a = m.groupValues[1].toLong()
                            val b = m.groupValues[2].toLong()
                            val t = m.groupValues[3].toLongOrNull()
                            if (a != from - overlap || b < a) throw TrawlError("E-30", mapOf("why" to "start"))
                            if (t != null && d.totalSize >= 0 && t != d.totalSize) throw TrawlError("E-06", mapOf("why" to "size"))
                            val cl = r.body.contentLength()
                            if (cl >= 0 && cl != b - a + 1) throw TrawlError("E-30", mapOf("why" to "length"))
                        }
                        200 -> {
                            // R-RES-2: never write a whole body into the middle of the file.
                            if (ranged && (from > p.start || p.start > 0)) throw TrawlError("E-06", mapOf("why" to "200"))
                            if (ranged && d.totalSize >= 0 && r.body.contentLength().let { it >= 0 && it != d.totalSize }) throw TrawlError("E-06", mapOf("why" to "size"))
                        }
                        416 -> { on416(p, r); return@withContext }
                        else -> throw statusError(r, clock(), hadProgress = progressEver.get() || d.downloadedBytes > 0)
                    }
                }
                skip = overlap.toLong()
                val raw = r.body.source()
                val src: BufferedSource = when (decode) {
                    "gzip", "x-gzip" -> GzipSource(raw).buffer()
                    "deflate" -> InflaterSource(raw, Inflater()).buffer()
                    else -> raw
                }
                if (skip > 0) {
                    val ov = ByteArray(skip.toInt())
                    try { src.readFully(ov) } catch (e: IOException) { throw classifyIo(e, true) }
                    val have = ByteArray(ov.size)
                    val got = try { file.readAt(from - overlap, have) } catch (e: IOException) { throw classifyLocal(e) }
                    if (got != ov.size || !have.contentEquals(ov)) throw TrawlError("E-06", mapOf("why" to "overlap"))
                }
                val buf = ByteArray(tuning.bufferSize)
                var last = clock()
                coroutineScope {
                    val dog = launch {
                        try {
                            while (true) {
                                delay(minOf(1000L, readMs / 4).coerceAtLeast(10))
                                if (clock() - last > readMs) { at.stalled.set(true); open.call.cancel(); return@launch }
                            }
                        } finally {
                            if (!at.stalled.get()) open.call.cancel()
                        }
                    }
                    try {
                        var eof = false
                        while (true) {
                            val end = p.end
                            val pos = p.pos.get()
                            val want = if (end >= 0) minOf(buf.size.toLong(), end - pos + 1).toInt() else buf.size
                            if (want <= 0) break
                            currentCoroutineContext().ensureActive()
                            val n = try { src.read(buf, 0, want) } catch (e: IOException) { throw classifyIo(e, true, at.stalled.get()) }
                            if (n < 0) { eof = true; break }
                            if (at.bytes == 0L) permit.markHealthy()
                            host.throttle(d.id, n)
                            last = clock()
                            // Another worker may have cut this part short while we were reading (R-SPLIT-2).
                            val e2 = p.end
                            val keep = if (e2 >= 0) minOf(n.toLong(), e2 - pos + 1).toInt() else n
                            if (keep <= 0) break
                            try { file.writeAt(pos, buf, keep) } catch (e: IOException) { throw classifyLocal(e) }
                            p.pos.set(pos + keep)
                            total.addAndGet(keep.toLong())
                            at.bytes += keep
                            progressEver.set(true)
                            if (keep < n) break
                            if (p.end >= p.pos.get() && mustGiveWay()) throw GaveWay()
                        }
                        if (eof) {
                            if (p.end < 0) { p.end = p.pos.get() - 1; p.done = true }
                            else if (p.pos.get() <= p.end) throw TrawlError("E-31", mapOf("at" to p.pos.get().toString()))
                        }
                        if (p.end >= 0 && p.pos.get() > p.end) p.done = true
                    } finally {
                        dog.cancel()
                    }
                }
            } finally {
                open.close()
            }
        }

        /** R-RES-5. The server says the saved position is past its end. */
        suspend fun on416(p: P, r: okhttp3.Response) {
            val n = Regex("""bytes\s+\*/(\d+)""").matchEntire(r.header("Content-Range").orEmpty().trim())?.groupValues?.get(1)?.toLong()
            val pos = p.pos.get()
            if (n != null && p.end < 0 && n == pos) {
                p.end = pos - 1; p.done = true
                return
            }
            if (n != null && n == d.totalSize && pos > p.end && p.end >= 0) { p.done = true; return }
            throw TrawlError("E-06", mapOf("why" to "416"))
        }

        // ── the end ──────────────────────────────────────────────────────────

        suspend fun finish() {
            var size = total.get()
            if (d.totalSize < 0 || decode != null) {
                // Unknown size, or a body that was decoded: the length is what was written.
                reopen { it.setLength(size) }
                d = host.update { it.copy(totalSize = size, downloadedBytes = size) }
            } else if (size != d.totalSize) throw TrawlError("E-31")
            else d = host.update { it.copy(downloadedBytes = size) }
            val want = d.expectedHash?.lowercase()
            if (want != null && settings.bool("dl.verifyChecksum") && "checksumIgnored" !in (d.warnings ?: "")) {
                host.setState(State.VERIFYING)
                val actual = hash(d.expectedHashType ?: "sha256")
                d = host.update { it.copy(actualHash = actual) }
                if (actual != want) throw TrawlError("E-15", mapOf("expected" to want, "actual" to actual))
            }
            place()
        }

        /** Saves the intent (state and final name, on disk before anything moves), then puts the file in place. */
        suspend fun place() {
            host.setState(State.MERGING)
            val replace = Constraints.duplicate(d, settings) == "replace"
            val name = files.finishName(d, replace)
            d = host.update { it.copy(finalName = name) }
            host.checkpoint(snapshot(), d.downloadedBytes)
            val saved = files.finish(d, replace)
            d = host.update { it.copy(fileUri = saved.uri, finalName = saved.name) }
        }

        suspend fun reopen(block: (WorkFile) -> Unit) = withContext(io) {
            val f = files.openWork(d)
            try { block(f); f.flush() } catch (e: IOException) { throw classifyLocal(e) } finally { f.close() }
        }

        /** R-SUM-1: read the finished work file once at 256 KiB. */
        suspend fun hash(type: String): String = withContext(io) {
            val md = MessageDigest.getInstance(when (type) { "md5" -> "MD5"; "sha1" -> "SHA-1"; else -> "SHA-256" })
            val f = files.openWork(d)
            try {
                val b = ByteArray(256 shl 10)
                var pos = 0L
                while (true) {
                    currentCoroutineContext().ensureActive()
                    val n = f.readAt(pos, b)
                    if (n <= 0) break
                    md.update(b, 0, n)
                    pos += n
                }
            } catch (e: IOException) { throw classifyLocal(e) } finally { f.close() }
            md.digest().joinToString("") { "%02x".format(it) }
        }

        /** "Keep what it has": the file ends where the first gap starts, with a warning on the row. */
        suspend fun finishPartial(stored: List<Part>) {
            var upTo = 0L
            for (p in stored) { if (p.start != upTo) break; upTo = p.offset; if (!p.done) break }
            parts += stored.map { P(it.idx, it.start, it.end, it.offset, it.done, 0) }
            total.set(upTo)
            d = host.update { it.copy(totalSize = upTo, downloadedBytes = upTo, warnings = listOfNotNull(it.warnings, "gaps").joinToString(","), expectedHash = null) }
            reopen { it.setLength(upTo) }
            file = files.openWork(d).also { it.close() }
            place()
        }

        fun classifyLocal(e: IOException): TrawlError = when {
            e is TrawlError -> e
            e is FileNotFoundException -> TrawlError("E-40", cause = e)
            else -> classifyIo(e, true).takeIf { it.id == "E-03" } ?: TrawlError("E-60", cause = e)
        }
    }

    private class GaveWay : RuntimeException()

    private companion object {
        const val ONE_MIB = 1L shl 20
        const val OVERLAP = 4096L
        val REJECTED = setOf(401, 403, 410)
        val TRANSIENT = setOf("E-10", "E-27", "E-16a", "E-16b", "E-21", "E-22", "E-31")
        val CONTENT_RANGE = Regex("""bytes\s+(\d+)-(\d+)/(\d+|\*)""", RegexOption.IGNORE_CASE)
    }
}
