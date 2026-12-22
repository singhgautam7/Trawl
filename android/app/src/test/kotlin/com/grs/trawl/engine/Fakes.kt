package com.grs.trawl.engine

import com.grs.trawl.data.Download
import com.grs.trawl.data.HostPolicy
import com.grs.trawl.data.Part
import com.grs.trawl.data.State
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import java.io.FileNotFoundException
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicLong

/** Settings for tests: the defaults of assets/settings.json for every key the engine reads, with [set] to change them. */
class TestSettings : Settings {
    private val map = ConcurrentHashMap<String, Any>(
        mapOf(
            "dl.maxConcurrent" to 3, "dl.parts" to 8, "dl.minPartSize" to 524288, "dl.dynamicSplit" to true, "dl.preallocate" to true,
            "dl.partSuffix" to true, "dl.autoReduceParts" to true, "dl.nonResumable" to "ask", "dl.changedFile" to "ask",
            "dl.verifyChecksum" to true, "dl.speedLimit" to 0, "dl.retry.enabled" to true, "dl.retry.perPart" to 5,
            "dl.retry.baseDelay" to 2000, "dl.retry.maxDelay" to 60000, "dl.retry.jobAttempts" to 12, "dl.retry.giveUpAfter" to 1800000,
            "dl.retry.waitForNetwork" to true, "dl.retry.hardErrors" to false, "dl.removeWhenDone" to false, "pv.diagLog" to false, "fs.moveOnFinish.enabled" to false, "fs.moveOnFinish.target" to "",
            "dl.cleanupDays" to 0, "dl.cleanupFailed" to false, "q.finishAction" to "nothing", "au.handleLinks" to true, "au.handleBrowser" to true, "fs.tempLocation" to "automatic", "dl.autoStart" to true,
            "q.addPosition" to "end", "q.hostLimit" to 16, "q.schedule.enabled" to false, "q.schedule.start" to 120, "q.schedule.stop" to 360,
            "q.schedule.days" to listOf("1", "2", "3", "4", "5", "6", "7"), "q.schedule.onlyMarked" to true, "q.schedule.autoMark" to false,
            "q.schedule.wifiOnly" to true, "q.schedule.exact" to false,
            "net.wifiOnly" to false, "net.roaming" to false, "net.mobileAsk" to 0, "net.connectTimeout" to 20000, "net.readTimeout" to 30000,
            "net.userAgent" to "default", "net.userAgentCustom" to "", "net.redirectDowngrade" to "ask", "net.proxy.enabled" to false,
            "net.proxy.type" to "http", "net.proxy.host" to "", "net.proxy.port" to 0, "net.proxy.user" to "", "net.proxy.password" to "",
            "net.dns.mode" to "system", "net.dns.customUrl" to "", "net.dataLimit.enabled" to false,
            "fs.duplicate" to "ask", "fs.lowSpace" to 209715200, "bg.keepAwake" to true,
            "nt.enabled" to true, "nt.style" to "combined", "nt.detail" to true, "nt.actions" to true, "nt.hideWhenScreenOff" to false,
            "nt.lockScreen" to "hideNames", "nt.clearFinished" to "keep", "nt.allDone" to true,
            "net.dataLimit.amount" to 1000, "net.dataLimit.scope" to "trawl",
            "bg.batteryStop" to 0, "bg.saverPause" to false, "bg.chargingOnly" to false,
        ),
    )
    private val ch = MutableSharedFlow<String>(extraBufferCapacity = 64)
    fun set(key: String, value: Any) { map[key] = value; ch.tryEmit(key) }
    private fun v(key: String) = map[key] ?: error("setting $key is not in the test defaults")
    override fun bool(key: String) = v(key) as Boolean
    override fun long(key: String) = (v(key) as Number).toLong()
    override fun string(key: String) = v(key) as String
    @Suppress("UNCHECKED_CAST") override fun list(key: String) = v(key) as List<String>
    override val changes get() = ch.asSharedFlow()
}

/** The settings that make retries fast, for tests that fail on purpose. */
fun TestSettings.fastRetries() = apply { set("dl.retry.baseDelay", 5); set("dl.retry.maxDelay", 40) }

/** In-memory persistence. [freeze] drops every later write, as a killed process would. */
class MemStore : EngineStore {
    val rows = ConcurrentHashMap<Long, Download>()
    val partRows = ConcurrentHashMap<Long, List<Part>>()
    val headerRows = ConcurrentHashMap<Long, List<Pair<String, String>>>()
    val cookieRows = ConcurrentHashMap<Long, List<Pair<String, String>>>()
    val creds = ConcurrentHashMap<String, StoredCredential>()
    val policies = ConcurrentHashMap<String, HostPolicy>()
    val stats = ConcurrentHashMap<Triple<Int, String, String>, LongArray>()
    val checkpoints = CopyOnWriteArrayList<List<Part>>()
    val logs = CopyOnWriteArrayList<String>()
    override suspend fun log(downloadId: Long, at: Long, kind: String, text: String) { logs += "$kind $text" }
    private val ids = AtomicLong(1)
    @Volatile var frozen = false

    fun freeze() { frozen = true }
    fun copyForRestart() = MemStore().also {
        it.rows.putAll(rows); it.partRows.putAll(partRows); it.headerRows.putAll(headerRows); it.cookieRows.putAll(cookieRows)
        it.creds.putAll(creds); it.policies.putAll(policies); it.ids.set(ids.get())
    }

    override suspend fun loadAll() = rows.values.sortedBy { it.id }
    private val lock = Any()
    override suspend fun insert(folderUri: String, reserve: (Set<String>) -> Download): Download = synchronized(lock) {
        val taken = rows.values.filter { it.state.isActive && it.folderUri == folderUri }.mapNotNull { it.activeName }.toSet()
        val d = reserve(taken).let { it.copy(id = ids.getAndIncrement(), activeName = "$folderUri/${it.finalName}".lowercase()) }
        if (!frozen) rows[d.id] = d
        d
    }
    override suspend fun rename(id: Long, reserve: (Set<String>, Download) -> Download): Download? = synchronized(lock) {
        val cur = rows[id] ?: return@synchronized null
        val taken = rows.values.filter { it.id != id && it.state.isActive && it.folderUri == cur.folderUri }.mapNotNull { it.activeName }.toSet()
        val d = reserve(taken, cur).copy(id = id).let { it.copy(activeName = if (it.state.isActive) "${it.folderUri}/${it.finalName}".lowercase() else null) }
        if (!frozen) rows[id] = d
        d
    }
    override suspend fun update(d: Download) { if (!frozen && rows.containsKey(d.id)) rows[d.id] = d }
    override suspend fun delete(id: Long) { if (!frozen) { rows.remove(id); partRows.remove(id) } }
    override suspend fun parts(id: Long) = partRows[id] ?: emptyList()
    override suspend fun checkpoint(d: Download, parts: List<Part>) {
        if (frozen) return
        rows[d.id] = d; partRows[d.id] = parts; checkpoints += parts
    }
    override suspend fun headers(id: Long) = headerRows[id] ?: emptyList()
    override suspend fun saveHeaders(id: Long, headers: List<Pair<String, String>>) { headerRows[id] = headers }
    override suspend fun cookies(id: Long) = cookieRows[id] ?: emptyList()
    override suspend fun saveCookies(id: Long, cookies: List<Pair<String, String>>) { cookieRows[id] = cookies }
    override suspend fun credential(id: Long, host: String) = creds["d$id"] ?: creds["h$host"]
    override suspend fun saveCredential(id: Long, host: String, username: String, password: String, forHost: Boolean) {
        creds["d$id"] = StoredCredential(username, password)
        if (forHost) creds["h$host"] = StoredCredential(username, password)
    }
    override suspend fun hostPolicy(host: String) = policies[host]
    override suspend fun saveHostPolicy(policy: HostPolicy) { policies[policy.host] = policy }
    override suspend fun addStat(day: Int, host: String, kind: String, bytes: Long, files: Int, failed: Int, activeMs: Long) {
        stats.compute(Triple(day, host, kind)) { _, o -> (o ?: LongArray(4)).also { it[0] += bytes; it[1] += files.toLong(); it[2] += failed.toLong(); it[3] += activeMs } }
    }
}

/**
 * Storage in memory with a disk model: [WorkFile.flush] makes bytes durable and [crash] throws away the rest,
 * which is what a power cut does. This is what proves the checkpoint order.
 */
class MemFiles : FileStore {
    inner class Work(val uri: String) {
        var data = ByteArray(0)
        var durable = ByteArray(0)
        var len = 0L
        var durableLen = 0L
    }
    val works = ConcurrentHashMap<String, Work>()
    val finished = ConcurrentHashMap<String, ByteArray>()
    @Volatile var free = Long.MAX_VALUE
    @Volatile var failWrite: ((position: Long, total: Long) -> IOException?)? = null
    @Volatile var writtenTotal = 0L
    @Volatile var vanish = false
    @Volatile var afterFinish: (() -> Unit)? = null
    /** A killed process can't flush any more. */
    @Volatile var frozen = false

    fun crash() = works.values.forEach { synchronized(it) { it.data = it.durable.copyOf(); it.len = it.durableLen } }
    fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    fun result(name: String) = finished.entries.firstOrNull { it.key.endsWith("/$name") }?.value

    @Volatile var onRead: (() -> Unit)? = null
    @Volatile var onFinishName: (() -> Unit)? = null
    override fun openWork(download: Download): WorkFile {
        val uri = download.fileUri ?: "mem://work/${download.folderUri}/${download.tempName}"
        if (download.fileUri != null && (vanish || !works.containsKey(uri))) throw TrawlError("E-40")
        val w = works.getOrPut(uri) { Work(uri) }
        return object : WorkFile {
            override val uri = uri
            override fun writeAt(position: Long, buffer: ByteArray, count: Int) {
                failWrite?.invoke(position, writtenTotal)?.let { throw it }
                synchronized(w) {
                    val end = (position + count).toInt()
                    if (w.data.size < end) w.data = w.data.copyOf(maxOf(end, w.data.size * 2))
                    System.arraycopy(buffer, 0, w.data, position.toInt(), count)
                    w.len = maxOf(w.len, end.toLong())
                    writtenTotal += count
                }
            }
            override fun flush() = synchronized(w) { if (frozen) return@synchronized; w.durable = w.data.copyOf(); w.durableLen = w.len }
            override fun length() = synchronized(w) { w.len }
            override fun setLength(bytes: Long) = synchronized(w) {
                if (bytes > free) throw IOException("No space left on device")
                if (w.data.size < bytes) w.data = w.data.copyOf(bytes.toInt())
                w.len = bytes
            }
            override fun readAt(position: Long, buffer: ByteArray): Int = synchronized(w) {
                onRead?.invoke()
                if (position >= w.len) return -1
                val n = minOf(buffer.size.toLong(), w.len - position).toInt()
                System.arraycopy(w.data, position.toInt(), buffer, 0, n)
                n
            }
            override fun close() {}
        }
    }
    override fun finish(download: Download, replace: Boolean): SavedFile {
        val w = works[download.fileUri] ?: throw TrawlError("E-40")
        val name = download.finalName
        synchronized(w) { finished["mem://done/${download.folderUri}/$name"] = w.data.copyOf(w.len.toInt()) }
        works.remove(download.fileUri)
        afterFinish?.invoke()
        return SavedFile("mem://done/${download.folderUri}/$name", name)
    }
    override fun finishName(download: Download, replace: Boolean): String {
        onFinishName?.invoke()
        return if (replace) download.finalName else freeName(download.folderUri, download.finalName, emptySet())
    }
    override fun findFinished(download: Download): SavedFile? {
        val uri = "mem://done/${download.folderUri}/${download.finalName}"
        return if (finished[uri]?.size?.toLong() == download.totalSize) SavedFile(uri, download.finalName) else null
    }
    override fun delete(uri: String) = (works.remove(uri) != null) or (finished.remove(uri) != null)
    override fun exists(uri: String) = works.containsKey(uri) || finished.containsKey(uri)
    override fun rename(uri: String, name: String) = SavedFile(uri, name)
    override fun move(uri: String, toFolder: String) = SavedFile(uri, uri.substringAfterLast('/'))
    @Volatile var refuseCopy = false
    override fun copy(uri: String, toFolder: String): SavedFile {
        if (refuseCopy) throw TrawlError("E-42")
        val name = uri.substringAfterLast('/')
        finished["mem://done/$toFolder/$name"] = finished.getValue(uri)
        return SavedFile("mem://done/$toFolder/$name", name)
    }
    override fun freeName(folderUri: String, name: String, taken: Set<String>): String {
        fun used(n: String) = n.lowercase().let { l -> "$folderUri/$l".lowercase() in taken || finished.keys.any { it.equals("mem://done/$folderUri/$l", ignoreCase = true) } }
        if (!used(name)) return name
        val dot = name.lastIndexOf('.').takeIf { it > 0 } ?: name.length
        return generateSequence(1) { it + 1 }.map { "${name.substring(0, dot)} ($it)${name.substring(dot)}" }.first { !used(it) }
    }
    override fun freeBytes(folderUri: String) = free
    override fun checkRoom(folderUri: String, bytes: Long) { if (bytes > free) throw TrawlError("E-03", mapOf("size" to bytes.toString(), "free" to free.toString())) }
    override fun folderFor(kind: String) = "media:Download"
    override fun label(folderUri: String) = folderUri
}

/** A [RunnerHost] over a [MemStore] for tests that run the runner alone. */
class TestHost(private val store: MemStore, val id: Long) : RunnerHost {
    val states = CopyOnWriteArrayList<State>()
    val notes = CopyOnWriteArrayList<String>()
    @Volatile var throttled = 0L
    override suspend fun update(change: (Download) -> Download): Download {
        val d = change(store.rows.getValue(id))
        store.update(d)
        return d
    }
    override suspend fun setState(state: State, subState: String?) { states += state; update { it.copy(state = state, subState = subState) } }
    override fun progress(live: Live) {}
    override suspend fun throttle(downloadId: Long, bytes: Int) { throttled += bytes }
    override suspend fun checkpoint(parts: List<Part>, downloadedBytes: Long) {
        val d = store.rows.getValue(id).copy(downloadedBytes = downloadedBytes)
        store.checkpoint(d, parts)
    }
    override fun note(errorId: String, args: Map<String, String>) { notes += errorId }
}

fun newDownload(url: String, name: String = "file.bin", folder: String = "media:Download", now: Long = 1_000) = Download(
    url = url, folderUri = folder, finalName = name, tempName = "$name.trawlpart", queuedAt = now, addedAt = now,
)
