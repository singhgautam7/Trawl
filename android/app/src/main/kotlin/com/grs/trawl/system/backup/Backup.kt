package com.grs.trawl.system.backup

import androidx.room.withTransaction
import com.grs.trawl.data.BookmarkEntity
import com.grs.trawl.data.Credential
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadCookie
import com.grs.trawl.data.DownloadHeader
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.HistoryEntry
import com.grs.trawl.data.SettingsStore
import com.grs.trawl.data.SiteRuleEntity
import com.grs.trawl.data.State
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.data.Vault
import com.grs.trawl.data.activeNameKey
import com.grs.trawl.engine.DownloadEngine
import com.grs.trawl.files.Names
import java.io.File
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** The section names, as `bk.include` has them. */
object Section {
    const val SETTINGS = "settings"
    const val DOWNLOADS = "downloads"
    const val BOOKMARKS = "bookmarks"
    const val HISTORY = "history"
    const val SITES = "sites"
    const val AD_RULES = "adRules"
    const val SCHEDULE = "schedule"
    const val SIGNINS = "signins"
}

private const val AD_CUSTOM = "ad.custom"
private const val SCHEDULE_PREFIX = "q.schedule."
private const val MAX_ROWS = 100_000
private const val MAX_HISTORY = 50_000

@Serializable
class SettingsData(val engine: Map<String, JsonElement> = emptyMap(), val ui: Map<String, JsonElement> = emptyMap())

@Serializable
class Pair2(val name: String, val value: String)

@Serializable
class SignIn(val username: String, val password: String, val host: String = "")

@Serializable
class DownloadData(
    val type: String, val url: String, val folderUri: String, val name: String, val state: String = "PAUSED",
    val pageUrl: String? = null, val kind: String = "other", val mimeType: String? = null, val fileUri: String? = null,
    val totalSize: Long = -1, val addedAt: Long = 0, val completedAt: Long? = null, val priority: Int = 0,
    val hashType: String? = null, val hash: String? = null, val actualHash: String? = null, val userAgent: String? = null,
    val maxParts: Int? = null, val speedLimit: Long? = null, val wifiOnly: Boolean? = null, val scheduled: Boolean = false,
    // Only ever in a file with a password.
    val headers: List<Pair2> = emptyList(), val cookies: List<Pair2> = emptyList(), val signIn: SignIn? = null,
)

@Serializable
class BookmarkData(val id: Long, val title: String, val url: String? = null, val parentId: Long? = null, val folder: Boolean = false, val sort: Long = 0)

@Serializable
class HistoryData(val title: String, val url: String, val at: Long)

@Serializable
class SiteData(
    val host: String, val desktop: Boolean? = null, val blocking: Boolean? = null, val permissions: String? = null,
    val popups: String? = null, val parts: Int? = null, val maxDownloads: Int? = null,
)

/** A section that is null is not in the file. */
@Serializable
class BackupData(
    val settings: SettingsData? = null,
    val schedule: Map<String, JsonElement>? = null,
    val adRules: String? = null,
    val downloads: List<DownloadData>? = null,
    val bookmarks: List<BookmarkData>? = null,
    val history: List<HistoryData>? = null,
    val sites: List<SiteData>? = null,
    val signins: List<SignIn>? = null,
)

/** What goes into a backup and how it comes back. No Android screens in here. */
class Backup(
    private val db: TrawlDb,
    private val settings: SettingsStore,
    private val engine: DownloadEngine,
    private val appVersion: String,
    private val vault: Vault = Vault(),
    /** Whether [uri] is still the finished file called [name] that this app can read. */
    private val isFile: (uri: String, name: String) -> Boolean,
    /** Whether a restored folder setting can still be written to. */
    private val canUseFolder: (uri: String) -> Boolean,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    /** The zip and its manifest. Passwords, cookies and headers go in only when [password] is set. */
    suspend fun create(sections: Collection<String>, password: String?, ui: Map<String, Any?>): Pair<ByteArray, Manifest> {
        engine.drain()
        val sealed = !password.isNullOrEmpty()
        val secrets = sealed && Section.SIGNINS in sections
        val changed = settings.export()
        fun has(s: String) = s in sections
        val data = BackupData(
            settings = if (has(Section.SETTINGS)) SettingsData(
                changed.filterKeys { it != AD_CUSTOM && !it.startsWith(SCHEDULE_PREFIX) }.mapValues { toJson(it.value) },
                ui.mapValues { toJson(it.value) },
            ) else null,
            schedule = if (has(Section.SCHEDULE)) changed.filterKeys { it.startsWith(SCHEDULE_PREFIX) }.mapValues { toJson(it.value) } else null,
            adRules = if (has(Section.AD_RULES)) settings.string(AD_CUSTOM) else null,
            downloads = if (has(Section.DOWNLOADS)) downloads(secrets) else null,
            bookmarks = if (has(Section.BOOKMARKS)) db.bookmarks().everything().map { BookmarkData(it.id, it.title, it.url, it.parentId, it.isFolder, it.sortIndex) } else null,
            history = if (has(Section.HISTORY)) db.history().page("", MAX_HISTORY, 0).map { HistoryData(it.title, it.url, it.visitedAt) } else null,
            sites = if (has(Section.SITES)) db.siteRules().everything().map {
                SiteData(it.host, it.desktop, it.blocking, it.permissions, it.popups, it.parts, it.maxDownloads)
            } else null,
            signins = if (secrets) db.downloads().hostCredentials().mapNotNull { c -> open(c)?.let { SignIn(c.username, it, c.host.orEmpty()) } } else null,
        )
        val counts = buildMap {
            data.settings?.let { put(Section.SETTINGS, it.engine.size + it.ui.size) }
            data.downloads?.let { put(Section.DOWNLOADS, it.size) }
            data.bookmarks?.let { put(Section.BOOKMARKS, it.size) }
            data.history?.let { put(Section.HISTORY, it.size) }
            data.sites?.let { put(Section.SITES, it.size) }
            data.adRules?.let { rules -> put(Section.AD_RULES, rules.lines().count { it.isNotBlank() }) }
            data.schedule?.let { put(Section.SCHEDULE, it.size) }
            data.signins?.let { list -> put(Section.SIGNINS, list.size + data.downloads.orEmpty().count { it.signIn != null || it.cookies.isNotEmpty() }) }
        }
        val manifest = Manifest(appVersion = appVersion, createdAt = clock(), counts = counts)
        return BackupFile.write(manifest, BackupFile.json.encodeToString(BackupData.serializer(), data).toByteArray(), password)
    }

    private fun open(c: Credential) = runCatching { vault.open(c.secret) }.getOrNull()

    private suspend fun downloads(secrets: Boolean): List<DownloadData> = db.downloads().all()
        .filter { it.state != State.REMOVED && it.removeAt == null }
        .map { d ->
            val dao = db.downloads()
            DownloadData(
                type = d.type.name, url = if (secrets) d.url else noUserInfo(d.url), folderUri = d.folderUri, name = d.finalName,
                state = if (d.state == State.COMPLETED) State.COMPLETED.name else State.PAUSED.name,
                pageUrl = d.pageUrl?.let { if (secrets) it else noUserInfo(it) }, kind = d.kind, mimeType = d.mimeType,
                fileUri = d.fileUri?.takeIf { d.state == State.COMPLETED }, totalSize = d.totalSize, addedAt = d.addedAt,
                completedAt = d.completedAt, priority = d.priority, hashType = d.expectedHashType, hash = d.expectedHash,
                actualHash = d.actualHash, userAgent = d.userAgent, maxParts = d.maxParts, speedLimit = d.speedLimit,
                wifiOnly = d.wifiOnly, scheduled = d.scheduled,
                headers = if (secrets) dao.headers(d.id).map { Pair2(it.name, it.value) } else emptyList(),
                cookies = if (secrets) dao.cookies(d.id).map { Pair2(it.host, it.value) } else emptyList(),
                signIn = if (secrets) dao.credentialFor(d.id)?.let { c -> open(c)?.let { SignIn(c.username, it) } } else null,
            )
        }

    private fun noUserInfo(url: String) = url.replaceFirst(Regex("^([a-zA-Z][a-zA-Z0-9+.-]*://)[^/?#]*@"), "$1")

    fun parse(text: String): BackupData {
        val data = try {
            BackupFile.json.decodeFromString(BackupData.serializer(), text)
        } catch (e: Exception) {
            throw BackupError(E_NOT_BACKUP)
        } catch (e: StackOverflowError) {
            throw BackupError(E_NOT_BACKUP)
        }
        val sizes = listOfNotNull(data.downloads?.size, data.bookmarks?.size, data.history?.size, data.sites?.size, data.signins?.size)
        if (sizes.any { it > MAX_ROWS }) throw BackupError(E_NOT_BACKUP)
        return data
    }

    /**
     * Writes the chosen [sections] of [data] in one database transaction, settings included, so a failure changes
     * nothing. Returns Flutter's settings for Dart to write. Finished files are never deleted.
     */
    suspend fun restore(data: BackupData, sections: Collection<String>, replace: Boolean): Map<String, Any?> {
        var ui = emptyMap<String, Any?>()
        var partials = emptyList<String>()
        suspend fun apply() = db.withTransaction {
            if (Section.DOWNLOADS in sections && data.downloads != null) partials = putDownloads(data.downloads, Section.SIGNINS in sections, replace)
            if (Section.BOOKMARKS in sections && data.bookmarks != null) putBookmarks(data.bookmarks, replace)
            if (Section.HISTORY in sections && data.history != null) putHistory(data.history, replace)
            if (Section.SITES in sections && data.sites != null) {
                if (replace) db.siteRules().clear()
                data.sites.forEach { db.siteRules().put(SiteRuleEntity(it.host, it.desktop, it.blocking, it.permissions, it.popups, it.parts, it.maxDownloads)) }
            }
            if (Section.SIGNINS in sections && data.signins != null) {
                if (replace) db.downloads().deleteHostCredentials()
                for (s in data.signins) if (s.host.isNotEmpty()) {
                    db.downloads().putCredential(Credential(downloadId = null, host = s.host, username = s.username, secret = vault.seal(s.password)))
                }
            }
            // Last, so that a settings write that fails takes the rows back with it.
            ui = putSettings(data, sections, replace)
        }
        if (Section.DOWNLOADS in sections && data.downloads != null) {
            // Replace takes rows away from under running downloads, so they stop first.
            if (replace) engine.frozen { apply(); engine.reload() } else { apply(); engine.reload() }
        } else {
            apply()
        }
        partials.forEach { engine.discardFile(it) }
        return ui
    }

    private suspend fun putSettings(data: BackupData, sections: Collection<String>, replace: Boolean): Map<String, Any?> {
        val values = HashMap<String, Any?>()
        val reset = HashSet<String>()
        var ui = emptyMap<String, Any?>()
        fun usable(m: Map<String, JsonElement>) = m.mapValues { fromJson(it.value) }
            .filterValues { !(it is String && it.startsWith("content://") && !canUseFolder(it)) }
        val saved = data.settings
        if (Section.SETTINGS in sections && saved != null) {
            values += usable(saved.engine).filterKeys { it != AD_CUSTOM && !it.startsWith(SCHEDULE_PREFIX) }
            if (replace) reset += settings.keys().filter { it != AD_CUSTOM && !it.startsWith(SCHEDULE_PREFIX) }
            ui = saved.ui.mapValues { fromJson(it.value) }.filterKeys { it.startsWith("ui.") }
        }
        if (Section.SCHEDULE in sections && data.schedule != null) {
            values += usable(data.schedule).filterKeys { it.startsWith(SCHEDULE_PREFIX) }
            if (replace) reset += settings.keys().filter { it.startsWith(SCHEDULE_PREFIX) }
        }
        if (Section.AD_RULES in sections && data.adRules != null) {
            values[AD_CUSTOM] = if (replace) data.adRules
            else (settings.string(AD_CUSTOM).lines() + data.adRules.lines()).filter { it.isNotBlank() }.distinct().joinToString("\n")
        }
        if (values.isNotEmpty() || reset.isNotEmpty()) settings.restore(values, reset)
        return ui
    }

    /** Returns the work files of the unfinished downloads that Replace took away. */
    private suspend fun putDownloads(list: List<DownloadData>, signIns: Boolean, replace: Boolean): List<String> {
        val dao = db.downloads()
        var partials = emptyList<String>()
        if (replace) {
            val old = dao.all()
            partials = old.filter { it.completedAt == null }.mapNotNull { it.fileUri }
            old.forEach { dao.deleteCredential(it.id) }
            old.map { it.id }.chunked(500).forEach { dao.delete(it) }
        }
        // The same download: its address with its file, or with the moment it was added (a restored one may have been renamed).
        fun keys(url: String, folder: String, name: String, addedAt: Long) =
            noUserInfo(url).let { listOf("$it\n${activeNameKey(folder, name)}", "$it\n$addedAt") }
        val have = dao.all().filter { it.state != State.REMOVED }.flatMapTo(HashSet()) { keys(it.url, it.folderUri, it.finalName, it.addedAt) }
        val now = clock()
        var order = dao.all().maxOfOrNull { it.sortIndex } ?: 0
        for (d in list) {
            val type = DownloadType.entries.firstOrNull { it.name == d.type } ?: continue
            if (!(d.url.startsWith("http://", true) || d.url.startsWith("https://", true))) continue
            val folderOk = (d.folderUri.startsWith("media:") || d.folderUri.startsWith("content://")) && ".." !in d.folderUri.split('/', ':')
            if (!folderOk) continue
            val name = Names.sanitise(d.name, true)
            val same = keys(d.url, d.folderUri, name, d.addedAt)
            if (same.any { it in have }) continue
            have += same
            // Nothing restored starts by itself. A part-done download starts over: its pieces aren't in the file.
            val done = d.state == State.COMPLETED.name
            val row = Download(
                type = type, url = d.url, pageUrl = d.pageUrl, state = if (done) State.COMPLETED else State.PAUSED,
                folderUri = d.folderUri, finalName = name, tempName = "$name.trawlpart", kind = d.kind, mimeType = d.mimeType,
                fileUri = d.fileUri?.takeIf { done && it.startsWith("content://") && isFile(it, name) },
                totalSize = if (done) d.totalSize else -1, downloadedBytes = if (done) d.totalSize.coerceAtLeast(0) else 0,
                addedAt = d.addedAt, queuedAt = now, lastProgressAt = now, completedAt = if (done) d.completedAt ?: now else null,
                priority = d.priority.coerceIn(-1, 1), sortIndex = ++order, expectedHashType = d.hashType, expectedHash = d.hash,
                actualHash = d.actualHash.takeIf { done }, userAgent = d.userAgent, maxParts = d.maxParts?.coerceIn(1, 32),
                speedLimit = d.speedLimit?.coerceAtLeast(0), wifiOnly = d.wifiOnly, scheduled = d.scheduled,
                overrides = "name".takeIf { !done },
            )
            val id = if (done) dao.insert(row) else dao.reserve(row) { false }.id
            if (signIns) {
                if (d.headers.isNotEmpty()) dao.addHeaders(d.headers.map { DownloadHeader(downloadId = id, name = it.name, value = it.value) })
                if (d.cookies.isNotEmpty()) dao.addCookies(d.cookies.map { DownloadCookie(downloadId = id, host = it.name, value = it.value) })
                d.signIn?.let { dao.putCredential(Credential(downloadId = id, host = null, username = it.username, secret = vault.seal(it.password))) }
            }
        }
        return partials
    }

    private suspend fun putBookmarks(list: List<BookmarkData>, replace: Boolean) {
        val dao = db.bookmarks()
        if (replace) dao.clear()
        val have = dao.everything().associateBy { Triple(it.parentId, it.title, it.url) }.toMutableMap()
        val ids = HashMap<Long, Long>() // id in the file to id here
        val children = list.groupBy { it.parentId }
        // Parents before children; a loop or a missing parent in the file is never reached from the top.
        val queue = ArrayDeque(children[null].orEmpty())
        while (queue.isNotEmpty()) {
            val b = queue.removeFirst()
            if (b.id in ids) continue
            val parent = b.parentId?.let { ids[it] }
            val key = Triple(parent, b.title, b.url)
            val old = have[key]?.takeIf { it.isFolder == b.folder }
            val id = old?.id ?: dao.insert(BookmarkEntity(title = b.title, url = b.url, parentId = parent, isFolder = b.folder, sortIndex = b.sort))
                .also { have[key] = BookmarkEntity(it, b.title, b.url, parent, b.folder, b.sort) }
            ids[b.id] = id
            if (b.folder) queue.addAll(children[b.id].orEmpty())
        }
    }

    private suspend fun putHistory(list: List<HistoryData>, replace: Boolean) {
        val dao = db.history()
        if (replace) dao.clear()
        val have = dao.page("", Int.MAX_VALUE, 0).mapTo(HashSet()) { it.url to it.visitedAt }
        for (h in list) if (have.add(h.url to h.at)) dao.add(HistoryEntry(title = h.title, url = h.url, visitedAt = h.at))
    }

    private fun toJson(v: Any?): JsonElement = when (v) {
        null -> JsonNull
        is Boolean -> JsonPrimitive(v)
        is Number -> JsonPrimitive(v)
        is Collection<*> -> JsonArray(v.map(::toJson))
        else -> JsonPrimitive(v.toString())
    }

    private fun fromJson(e: JsonElement): Any? = when (e) {
        is JsonArray -> e.map(::fromJson)
        is JsonNull -> null
        is JsonPrimitive -> if (e.isString) e.content else e.booleanOrNull ?: e.longOrNull ?: e.doubleOrNull
        else -> null
    }
}
