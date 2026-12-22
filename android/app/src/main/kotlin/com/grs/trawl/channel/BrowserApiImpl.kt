package com.grs.trawl.channel

import com.grs.trawl.browser.Address
import com.grs.trawl.browser.Browser
import com.grs.trawl.browser.ListProblem
import com.grs.trawl.data.BlockListEntity
import com.grs.trawl.data.SiteRuleEntity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Pigeon calls arrive on the main thread; anything that touches disk or network leaves it here. */
class BrowserApiImpl(private val browser: suspend () -> Browser) : BrowserApi {
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** For the calls that answer nothing. They run in the order they came. */
    private fun act(block: Browser.() -> Unit) {
        main.launch { browser().block() }
    }

    private suspend fun <T> io(block: suspend (Browser) -> T): T {
        val b = browser()
        return withContext(Dispatchers.IO) { block(b) }
    }

    override suspend fun state(): PageState = browser().state()
    override suspend fun tabs(): List<BrowserTab> = browser().tabList()
    override suspend fun openTab(url: String?, incognito: Boolean, background: Boolean): Long = browser().openTab(url, incognito, background)
    override fun selectTab(id: Long) = act { select(id) }
    override fun closeTab(id: Long) = act { close(id) }
    override fun reopenTab(id: Long) = act { reopen(id) }
    override fun closeAllTabs(incognito: Boolean) = act { closeAll(incognito) }
    override fun load(input: String) = act { load(input) }
    override fun reload() = act { reload() }
    override fun stop() = act { stop() }
    override fun back() = act { back() }
    override fun forward() = act { forward() }
    override fun setDesktop(on: Boolean) = act { setDesktop(on) }
    override fun setBlocking(on: Boolean) = act { setBlocking(on) }
    override fun findInPage(text: String) = act { find(text) }
    override fun findNext(forward: Boolean) = act { findNext(forward) }
    override fun clearFind() = act { clearFind() }
    override suspend fun found(): List<FoundItem> = browser().found()
    override suspend fun specFor(foundId: String): AddSpec = browser().specFor(foundId)
    override fun answerPrompt(promptId: String, allow: Boolean, remember: Boolean) = act { answerPrompt(promptId, allow, remember) }

    override fun signIn(promptId: String, username: String, password: String, save: Boolean) = act { signIn(promptId, username, password, save) }
    override fun shareLink() = act { shareLink() }

    override suspend fun bookmarks(folderId: Long?, search: String?): List<Bookmark> = io { b ->
        b.data.bookmarks(folderId, search, b.settings.bool("br.bm.foldersFirst")).map { (row, count) ->
            Bookmark(row.id, row.title, row.isFolder, count.toLong(), row.url, row.parentId)
        }
    }

    override suspend fun saveBookmark(b: Bookmark): Long {
        val id = io { it.data.saveBookmark(b.id, b.title, b.url, b.parentId, b.isFolder) }
        act { refreshBookmarks() }
        return id
    }

    override suspend fun deleteBookmarks(ids: List<Long>) {
        io { it.data.deleteBookmarks(ids) }
        act { refreshBookmarks() }
    }

    override suspend fun history(search: String?, offset: Long, limit: Long): List<HistoryItem> = io { b ->
        b.data.history(search, offset.toInt(), limit.toInt()).map { HistoryItem(it.id, it.title, it.url, it.visitedAt) }
    }

    override suspend fun deleteHistory(ids: List<Long>) = io { it.data.deleteHistory(ids) }
    override suspend fun clearData(what: List<String>) = browser().clearData(what)

    /** Words only: an address being typed is not sent to the search engine. */
    override suspend fun suggestions(text: String): List<String> = io { b ->
        val words = text.trim()
        val base = Address.SUGGEST[b.settings.string("br.searchEngine")]
        if (words.isEmpty() || base == null || b.settings.string("br.suggestions") == "off" || Address.url(words) != null) emptyList()
        else Address.suggestions(b.core.clients.client(), base, words)
    }

    override suspend fun siteRules(): List<SiteRule> = io { b ->
        b.data.siteRules().map {
            SiteRule(it.host, it.desktop, it.blocking, it.permissions, it.popups, it.parts?.toLong(), it.maxDownloads?.toLong())
        }
    }

    override suspend fun saveSiteRule(rule: SiteRule) = io { b ->
        val host = rule.host.trim().lowercase()
        if (host.isNotEmpty()) {
            b.data.saveRule(
                SiteRuleEntity(host, rule.desktop, rule.blocking, rule.permissions, rule.popups, rule.parts?.toInt(), rule.maxDownloads?.toInt()),
            )
        }
    }

    override suspend fun deleteSiteRule(host: String) = io { it.data.deleteRule(host) }

    override suspend fun blockLists(): List<BlockListInfo> = io { b -> b.blocker.lists().map(::info) }

    private fun info(l: BlockListEntity) = BlockListInfo(l.id, l.name, l.url, l.licence, l.enabled, l.rules.toLong(), l.updatedAt)

    private fun result(p: ListProblem?) =
        if (p == null) CommandResult(ok = true) else CommandResult(ok = false, errorId = p.id, errorArgs = p.args.ifEmpty { null })

    override suspend fun setBlockList(id: String, enabled: Boolean): CommandResult = io { result(it.blocker.setEnabled(id, enabled)) }
    override suspend fun addBlockList(url: String): CommandResult = io { result(it.blocker.add(url)) }
    override suspend fun updateBlockLists(): CommandResult = io { result(it.blocker.update()) }

    override suspend fun blockedThisMonth(): Long {
        browser().flushBlocked()
        return io { it.data.blockedThisMonth() }
    }

    override fun addToHomeScreen() = act { addToHomeScreen() }
}
