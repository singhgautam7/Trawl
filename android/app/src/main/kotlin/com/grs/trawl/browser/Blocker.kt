package com.grs.trawl.browser

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.grs.trawl.data.BlockListEntity
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.engine.Settings
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

/** An error id from the table, with its values. */
data class ListProblem(val id: String, val args: Map<String, String> = emptyMap())

/**
 * The ad blocker. Nothing comes with the app: a list is fetched only when the person turns it on, and kept in
 * [dir]. [blocks] is asked on WebView's own thread and never waits; until a list is fully read it blocks nothing.
 */
class Blocker(
    private val dir: File,
    private val db: TrawlDb,
    private val settings: Settings,
    private val data: BrowserData,
    private val client: () -> OkHttpClient,
    private val useFilterLists: suspend () -> Unit,
    /** Called with true when some list should be kept fresh. */
    private val schedule: (Boolean) -> Unit = {},
    /** Called with the ids of the lists that are on. */
    private val listsOn: suspend (List<String>) -> Unit = {},
) {
    @Volatile private var listed: RuleSet? = null
    @Volatile private var own: RuleSet? = null
    private val writing = Mutex()

    fun on(pageHost: String, incognito: Boolean = false) =
        settings.bool("ad.enabled") && data.rule(pageHost, incognito)?.blocking != false

    fun blocks(r: Req, incognito: Boolean = false): Boolean =
        on(r.pageHost, incognito) && (own?.verdict(r) ?: listed?.verdict(r) ?: false)

    /** CSS that hides page elements on [host], or null when there is none. */
    fun css(host: String, incognito: Boolean = false): String? {
        if (!on(host, incognito) || !settings.bool("ad.cosmetic")) return null
        val selectors = own?.hidden(host).orEmpty() + listed?.hidden(host).orEmpty()
        // One rule each, so a selector the page can't read loses only itself.
        return selectors.joinToString("\n") { "$it{display:none!important}" }.ifEmpty { null }
    }

    /** Reads the person's rules and every list that is on. Call off the main thread. */
    suspend fun reload() = writing.withLock { read() }

    private suspend fun read() = withContext(Dispatchers.IO) {
        Domains.site("example.com") // loads the suffix list here, not on the first request
        own = RuleSet().add(settings.string("ad.custom").lineSequence())
        val on = db.blockLists().enabled()
        val set = RuleSet()
        for (row in on) {
            val file = file(row.id)
            if (!file.exists() || (!settings.bool("ad.filterLists") && isFilterList(file))) continue
            file.bufferedReader().useLines { set.add(it) }
        }
        listed = set.takeIf { it.size > 0 }
        schedule(on.isNotEmpty() && settings.bool("ad.autoUpdate"))
        listsOn(on.map { it.id })
    }

    private fun isFilterList(file: File) = file.bufferedReader().useLines { lines ->
        val first = lines.map { it.trim() }.firstOrNull { it.isNotEmpty() } ?: ""
        first.startsWith("[Adblock") || first.startsWith("!")
    }

    private fun file(id: String) = File(dir, "$id.txt")

    /** The lists on offer and the ones the person added. */
    suspend fun lists(): List<BlockListEntity> {
        val saved = db.blockLists().all().first().associateBy { it.id }
        return CATALOGUE.map { saved[it.id] ?: it } + saved.values.filter { row -> CATALOGUE.none { it.id == row.id } }
    }

    suspend fun setEnabled(id: String, enabled: Boolean): ListProblem? = writing.withLock {
        val row = lists().firstOrNull { it.id == id } ?: return@withLock ListProblem("E-25")
        if (!enabled) {
            db.blockLists().put(row.copy(enabled = false))
        } else {
            val fetched = if (file(id).exists()) row else fetch(row).getOrElse { return@withLock problem(it) }
            db.blockLists().put(fetched.copy(enabled = true))
            if (isFilterList(file(id)) && !settings.bool("ad.filterLists")) useFilterLists()
        }
        read()
        null
    }

    suspend fun add(url: String): ListProblem? {
        val parsed = url.trim().toHttpUrlOrNull()?.takeIf { it.isHttps } ?: return ListProblem("E-35")
        val id = "u" + MessageDigest.getInstance("SHA-256").digest(parsed.toString().toByteArray()).take(8).joinToString("") { "%02x".format(it) }
        val problem = writing.withLock {
            val row = BlockListEntity(id, parsed.pathSegments.last().ifEmpty { parsed.host }, parsed.toString(), "Not stated")
            db.blockLists().put(fetch(row).getOrElse { return@withLock problem(it) })
            null
        }
        return problem ?: setEnabled(id, true)
    }

    /** Fetches every list that is on again. Lists that fail keep their old copy. */
    suspend fun update(): ListProblem? = writing.withLock {
        var first: ListProblem? = null
        for (row in db.blockLists().enabled()) {
            fetch(row).onSuccess { db.blockLists().put(it) }.onFailure { first = first ?: problem(it) }
        }
        read()
        first
    }

    private class Refused(val problem: ListProblem) : IOException()

    private fun problem(e: Throwable) = (e as? Refused)?.problem ?: ListProblem("E-22")

    private suspend fun fetch(row: BlockListEntity): Result<BlockListEntity> = withContext(Dispatchers.IO) {
        runCatching {
            dir.mkdirs()
            val request = Request.Builder().url(row.url)
                .apply { if (row.etag != null && file(row.id).exists()) header("If-None-Match", row.etag) }.build()
            client().newBuilder().followRedirects(true).build().newCall(request).execute().use { r ->
                val now = System.currentTimeMillis()
                if (r.code == 304) return@use row.copy(updatedAt = now)
                if (!r.isSuccessful) throw Refused(ListProblem("E-28", mapOf("code" to r.code.toString())))
                val source = r.body.source()
                if (source.request(MAX_BYTES + 1)) throw Refused(ListProblem("E-09"))
                val part = File(dir, "${row.id}.part")
                part.writeBytes(source.buffer.readByteArray())
                val count = part.bufferedReader().useLines { RuleSet().add(it).size }
                val html = part.bufferedReader().use { it.readLine()?.trimStart()?.startsWith("<") == true }
                if (count == 0 || html) {
                    part.delete()
                    throw Refused(ListProblem("E-09"))
                }
                if (!part.renameTo(file(row.id))) throw IOException()
                row.copy(rules = count, updatedAt = now, etag = r.header("ETag"))
            }
        }
    }

    companion object {
        private const val MAX_BYTES = 20L * 1024 * 1024

        /** The one offered on first use (D12): a plain hosts list under MIT. */
        const val DEFAULT_LIST = "stevenblack"

        val CATALOGUE = listOf(
            BlockListEntity(DEFAULT_LIST, "StevenBlack hosts", "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts", "MIT"),
            BlockListEntity("easylist", "EasyList", "https://easylist.to/easylist/easylist.txt", "GPL-3.0 or CC BY-SA 3.0"),
            BlockListEntity("easyprivacy", "EasyPrivacy", "https://easylist.to/easylist/easyprivacy.txt", "GPL-3.0 or CC BY-SA 3.0"),
        )
    }
}

/** Keeps the lists that are on up to date, on Wi-Fi. */
class ListUpdateWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val blocker = source?.invoke(applicationContext) ?: return Result.retry()
        return if (blocker.update() == null) Result.success() else Result.retry()
    }

    companion object {
        private const val NAME = "blockListUpdate"

        /** Set by `installBrowser`, which runs in every process WorkManager can start. */
        @Volatile var source: (suspend (Context) -> Blocker)? = null

        fun schedule(context: Context, on: Boolean, days: Long) {
            val work = WorkManager.getInstance(context)
            if (!on) {
                work.cancelUniqueWork(NAME)
                return
            }
            val request = PeriodicWorkRequestBuilder<ListUpdateWorker>(days, TimeUnit.DAYS)
                .setInitialDelay(days, TimeUnit.DAYS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.UNMETERED).build())
                .build()
            work.enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.UPDATE, request)
        }
    }
}
