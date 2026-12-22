package com.grs.trawl.browser

import com.grs.trawl.data.BookmarkEntity
import com.grs.trawl.data.Credential
import com.grs.trawl.data.HistoryEntry
import com.grs.trawl.data.SiteRuleEntity
import com.grs.trawl.data.TabEntity
import com.grs.trawl.data.TrawlDb
import java.io.File
import java.time.LocalDate
import java.util.concurrent.ConcurrentHashMap

/** A tab as it can be saved. */
data class TabRecord(val id: Long, val url: String, val title: String, val incognito: Boolean, val active: Boolean, val thumbPath: String? = null)

/**
 * Everything the browser keeps. Every write that could come from a private tab takes `incognito` and does
 * nothing for it, so that rule lives here and nowhere else.
 */
class BrowserData(private val db: TrawlDb, private val thumbDir: File, private val now: () -> Long = System::currentTimeMillis) {
    private val rules = ConcurrentHashMap<String, SiteRuleEntity>()

    /** Choices made in private tabs, for as long as they are open. */
    private val privateRules = ConcurrentHashMap<String, SiteRuleEntity>()

    /** Also run again after a restore. */
    suspend fun init() {
        val saved = db.siteRules().everything()
        rules.keys.retainAll(saved.mapTo(HashSet()) { it.host })
        saved.forEach { rules[it.host] = it }
    }

    // ── history ──────────────────────────────────────────────────────────

    suspend fun visit(url: String, title: String, incognito: Boolean) {
        if (incognito || !(url.startsWith("http://") || url.startsWith("https://"))) return
        val last = db.history().latest()
        // A reload, or the same page reporting its title, is one visit.
        if (last?.url == url) db.history().update(last.copy(title = title.ifBlank { last.title }, visitedAt = now()))
        else db.history().add(HistoryEntry(title = title, url = url, visitedAt = now()))
    }

    suspend fun retitle(url: String, title: String, incognito: Boolean) {
        if (incognito || title.isBlank()) return
        db.history().latest()?.takeIf { it.url == url }?.let { db.history().update(it.copy(title = title)) }
    }

    suspend fun history(search: String?, offset: Int, limit: Int) =
        db.history().page(like(search.orEmpty()), limit.coerceIn(0, 500), offset.coerceAtLeast(0))

    suspend fun deleteHistory(ids: List<Long>) = ids.chunked(500).forEach { db.history().delete(it) }
    suspend fun clearHistory() = db.history().clear()

    // ── sign-ins ─────────────────────────────────────────────────────────

    /** Only when the person ticks "Save password". The downloads from this host use it too. */
    suspend fun saveSignIn(host: String, username: String, secret: ByteArray, incognito: Boolean) {
        if (!incognito) db.downloads().putCredential(Credential(downloadId = null, host = host, username = username, secret = secret))
    }

    // ── bookmarks ────────────────────────────────────────────────────────

    /** A folder's bookmarks, or with [search] every match anywhere, each with how much it holds. */
    suspend fun bookmarks(folderId: Long?, search: String?, foldersFirst: Boolean): List<Pair<BookmarkEntity, Int>> {
        val all = db.bookmarks().everything()
        val count = all.groupingBy { it.parentId }.eachCount()
        val rows = if (search.isNullOrBlank()) all.filter { it.parentId == folderId }
        else all.filter { it.title.contains(search.trim(), true) || it.url?.contains(search.trim(), true) == true }
        return (if (foldersFirst) rows.sortedByDescending { it.isFolder } else rows).map { it to (count[it.id] ?: 0) }
    }

    suspend fun saveBookmark(id: Long, title: String, url: String?, parentId: Long?, isFolder: Boolean): Long {
        val all = db.bookmarks().everything().associateBy { it.id }
        val old = all[id]
        // A folder can't go inside itself, and nothing goes inside what isn't a folder.
        val parent = parentId?.takeIf { p ->
            all[p]?.isFolder == true && generateSequence(p) { all[it]?.parentId }.take(all.size + 1).none { it == id }
        }
        if (old == null) {
            return db.bookmarks().insert(BookmarkEntity(title = title, url = url, parentId = parent, isFolder = isFolder, sortIndex = now()))
        }
        db.bookmarks().update(old.copy(title = title, url = url, parentId = parent))
        return id
    }

    /** A folder goes with what is in it. */
    suspend fun deleteBookmarks(ids: List<Long>) {
        val children = db.bookmarks().everything().groupBy { it.parentId }
        val doomed = LinkedHashSet<Long>()
        fun take(id: Long) {
            if (doomed.add(id)) children[id].orEmpty().forEach { take(it.id) }
        }
        ids.forEach(::take)
        doomed.chunked(500).forEach { db.bookmarks().deleteAll(it) }
    }

    suspend fun bookmarked(url: String) = db.bookmarks().byUrl(url) != null

    // ── site rules ───────────────────────────────────────────────────────

    /** Safe on any thread; blocking asks this for every page. */
    fun rule(host: String, incognito: Boolean = false): SiteRuleEntity? =
        (if (incognito) privateRules[host] else null) ?: rules[host]

    fun siteRules(): List<SiteRuleEntity> = rules.values.sortedBy { it.host }

    suspend fun changeRule(host: String, incognito: Boolean, change: (SiteRuleEntity) -> SiteRuleEntity) {
        if (host.isEmpty()) return
        val next = change(rule(host, incognito) ?: SiteRuleEntity(host))
        if (incognito) privateRules[host] = next else saveRule(next)
    }

    suspend fun saveRule(rule: SiteRuleEntity) {
        rules[rule.host] = rule
        db.siteRules().put(rule)
    }

    suspend fun deleteRule(host: String) {
        rules -= host
        db.siteRules().delete(host)
    }

    fun forgetPrivate() = privateRules.clear()

    // ── tabs ─────────────────────────────────────────────────────────────

    suspend fun tabs(): List<TabEntity> = db.tabs().all()

    suspend fun saveTabs(tabs: List<TabRecord>) = db.tabs().replaceAll(
        tabs.filter { !it.incognito }.mapIndexed { i, t -> TabEntity(t.id, t.title, t.url, i, t.active, t.thumbPath) },
    )

    /** Where a tab's picture goes. A private tab has none. */
    fun thumbFile(id: Long, incognito: Boolean): File? = if (incognito) null else File(thumbDir, "$id.jpg")

    // ── blocked count ────────────────────────────────────────────────────

    private fun today() = LocalDate.now().toEpochDay().toInt()

    suspend fun addBlocked(n: Long) {
        if (n > 0) db.blockLists().addBlocked(today(), n)
    }

    suspend fun blockedThisMonth(): Long = db.blockLists().blockedSince(LocalDate.now().withDayOfMonth(1).toEpochDay().toInt())

    private fun like(s: String) = s.trim().replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
}
