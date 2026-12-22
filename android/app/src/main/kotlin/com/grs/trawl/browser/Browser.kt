package com.grs.trawl.browser

import android.app.DownloadManager
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.Intent
import android.content.MutableContextWrapper
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.GeolocationPermissions
import android.webkit.HttpAuthHandler
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.widget.FrameLayout
import androidx.webkit.ProfileStore
import androidx.webkit.UserAgentMetadata
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.grs.trawl.system.Incoming
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.MainActivity
import com.grs.trawl.channel.AddSpec
import com.grs.trawl.channel.BrowserPromptEvent
import com.grs.trawl.channel.BrowserTab
import com.grs.trawl.channel.DlType
import com.grs.trawl.channel.FileKind
import com.grs.trawl.channel.FoundItem
import com.grs.trawl.channel.HeaderPair
import com.grs.trawl.channel.MessageEvent
import com.grs.trawl.channel.PageEvent
import com.grs.trawl.channel.PageState
import com.grs.trawl.data.Vault
import com.grs.trawl.engine.StoredCredential
import com.grs.trawl.files.Kinds
import com.grs.trawl.files.Names
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request

/** One tab. Its WebView comes and goes; the tab stays. Main thread only, except where marked. */
class Tab(val id: Long, val incognito: Boolean) {
    var url = ""
    var title = ""
    var web: WebView? = null
    var saved: Bundle? = null
    var loading = false
    var progress = 0
    var error: String? = null
    var bookmarked = false
    var thumbPath: String? = null
    var used = 0L

    /** The host of the page, read on WebView's request thread. */
    @Volatile var pageHost = ""

    /** Host to sign-in, for downloads this tab starts. Never written down; gone with the tab. */
    val signedIn = HashMap<String, StoredCredential>()
    @Volatile var pageSecure = false
    @Volatile var finder = Finder()
    val blocked = AtomicInteger()
}

/**
 * The browser: tabs, their WebViews and everything a page asks for. All of it runs on the main thread;
 * the database, the network and picture files are handed to IO.
 */
class Browser private constructor(
    internal val app: Context,
    internal val core: Core,
    internal val data: BrowserData,
    internal val blocker: Blocker,
) {
    internal val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    internal val settings get() = core.settings
    private val prefs = app.getSharedPreferences("browser", Context.MODE_PRIVATE)
    private val cookies = CookieManager.getInstance()
    private val probes = Semaphore(3)

    private val tabs = ArrayList<Tab>()
    private var activeId = 0L
    private var nextId = 1L
    private var clock = 0L
    private var container: FrameLayout? = null
    private var spinner: PullSpinner? = null

    private val profiles = WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)
    private var privateSession = System.currentTimeMillis()
    private val privateProfile get() = "$PRIVATE$privateSession"

    private val prompts = HashMap<String, Pair<Long, (Boolean, Boolean) -> Unit>>()
    private var nextPrompt = 0
    private var askedThisRun = false
    private var pushing = false

    internal val active: Tab? get() = tabs.firstOrNull { it.id == activeId }

    // ── start ────────────────────────────────────────────────────────────

    private suspend fun restore() {
        if (profiles) {
            // A private profile left by a killed process.
            val store = ProfileStore.getInstance()
            store.allProfileNames.filter { it.startsWith(PRIVATE) }.forEach { runCatching { store.deleteProfile(it) } }
        }
        val rows = withContext(Dispatchers.IO) { if (settings.bool("br.restoreTabs")) data.tabs() else emptyList() }
        for (row in rows) {
            val t = Tab(row.id, false)
            t.url = row.url
            t.title = row.title
            t.pageHost = host(row.url)
            t.thumbPath = row.thumbPath
            tabs += t
            if (row.active) activeId = row.id
        }
        nextId = (tabs.maxOfOrNull { it.id } ?: 0) + 1
        if (tabs.isEmpty()) newTab(null, false, background = false) else if (active == null) activeId = tabs.last().id
        app.registerComponentCallbacks(object : ComponentCallbacks2 {
            override fun onTrimMemory(level: Int) {
                if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW && level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) trim(1)
            }
            override fun onConfigurationChanged(newConfig: Configuration) = Unit
            @Deprecated("Deprecated in Java")
            override fun onLowMemory() = trim(1)
        })
        scope.launch {
            settings.changes.filter { it.startsWith("ad.") }.collect { withContext(Dispatchers.IO) { blocker.reload() } }
        }
        scope.launch {
            settings.changes.filter { it.startsWith("br.") }.collect { tabs.forEach { t -> t.web?.let { configure(it, t) } } }
        }
        scope.launch {
            // A WebView reads these when it is made.
            settings.changes.filter { it == "br.darkMode" || it == "br.stripHeaders" }.collect { remake() }
        }
        scope.launch(Dispatchers.IO) { blocker.reload() }
    }

    // ── the view ─────────────────────────────────────────────────────────

    fun attach(view: FrameLayout, pullSpinner: PullSpinner) {
        container = view
        spinner = pullSpinner
        tabs.forEach { t -> (t.web?.context as? MutableContextWrapper)?.baseContext = themed(view.context) }
        show()
        askForBlockList()
    }

    fun detach(view: FrameLayout) {
        if (container !== view) return
        active?.let(::snapshot)
        view.removeAllViews()
        container = null
        spinner = null
        tabs.forEach { t -> (t.web?.context as? MutableContextWrapper)?.baseContext = themed(app) }
        secureScreen(false)
        flushBlocked()
        save()
        val clear = settings.list("br.clearOnExit")
        if (clear.isNotEmpty()) scope.launch { clearData(clear) }
    }

    private fun show() {
        val view = container ?: return
        val t = active ?: return
        secureScreen(t.incognito && settings.bool("br.privateSecure"))
        acceptCookies()
        val web = if (t.url.isEmpty()) null else web(t)
        if (web != null && web.parent === view) return
        view.removeAllViews()
        if (web != null) {
            (web.parent as? ViewGroup)?.removeView(web)
            view.addView(web, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
            spinner?.let { view.addView(it, FrameLayout.LayoutParams(it.size, it.size, Gravity.TOP or Gravity.CENTER_HORIZONTAL)) }
            web.onResume()
        }
    }

    /** Without profiles a private tab shares the cookie jar, so the jar is shut while one is on screen. */
    private fun acceptCookies() = cookies.setAcceptCookie(settings.bool("br.cookies") && (profiles || active?.incognito != true))

    private fun secureScreen(on: Boolean) {
        val window = MainActivity.active?.window ?: return
        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    // ── WebViews ─────────────────────────────────────────────────────────

    /** Android tells a page it is dark by the theme of its context, so "Always on" gives it a dark one. */
    private fun themed(base: Context): Context =
        if (settings.string("br.darkMode") == "on") ContextThemeWrapper(base, android.R.style.Theme_DeviceDefault_NoActionBar) else base

    /** The tab's WebView, made again if it was dropped. */
    internal fun web(t: Tab, load: Boolean = true): WebView {
        t.used = ++clock
        t.web?.let { return it }
        val web = PageWebView(
            MutableContextWrapper(themed(container?.context ?: app)),
            canPull = { t.url.isNotEmpty() && settings.bool("br.pullRefresh") },
            pulling = { if (active === t) spinner?.pull(it) },
            pulled = {
                if (active === t) {
                    spinner?.load()
                    reload()
                }
            },
        )
        // The profile has to be chosen before anything else touches the view.
        if (t.incognito && profiles) {
            WebViewCompat.setProfile(web, privateProfile)
            watchServiceWorkers(ProfileStore.getInstance().getOrCreateProfile(privateProfile).serviceWorkerController)
        }
        // Nothing typed in a private tab is offered to the autofill service to save.
        if (t.incognito) web.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        t.web = web
        configure(web, t)
        connect(web, t)
        if (load) {
            val restored = t.saved?.let { web.restoreState(it) } != null
            if (!restored && t.url.isNotEmpty()) web.loadUrl(t.url, signalHeaders())
        }
        t.saved = null
        trim(MAX_LIVE)
        return web
    }

    /** Keeps the [keep] most recently used WebViews, the one on screen among them. */
    private fun trim(keep: Int) {
        tabs.filter { it.web != null && it.id != activeId }
            .sortedByDescending { it.used }
            .drop(keep - 1)
            .forEach(::sleep)
    }

    private fun sleep(t: Tab) {
        t.saved = Bundle().also { t.web?.saveState(it) }
        drop(t)
    }

    private fun remake() {
        tabs.filter { it.web != null }.forEach(::sleep)
        show()
        changed()
    }

    internal fun drop(t: Tab) {
        val web = t.web ?: return
        t.web = null
        t.loading = false
        (web.parent as? ViewGroup)?.removeView(web)
        web.destroy()
    }

    private fun cookieManager(t: Tab): CookieManager =
        if (t.incognito && profiles) ProfileStore.getInstance().getOrCreateProfile(privateProfile).cookieManager else cookies

    internal fun desktop(t: Tab) = data.rule(t.pageHost, t.incognito)?.desktop ?: (settings.string("br.userAgent") == "desktop")

    /**
     * Sites whose robot check turned the desktop identity away. They get the wide page but the phone's own identity,
     * which the check accepts. Kept until Trawl closes; the next visit learns it again.
     */
    internal val phoneOnly: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()

    private fun userAgent(t: Tab): String {
        val normal = WebSettings.getDefaultUserAgent(app).replace("; wv", "").replace(" Version/4.0", "")
        val choice = settings.string("br.userAgent")
        if (desktop(t) && t.pageHost !in phoneOnly) {
            val chrome = Regex("Chrome/(\\d+)").find(normal)?.groupValues?.get(1) ?: "140"
            return "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$chrome.0.0.0 Safari/537.36"
        }
        return settings.string("br.userAgentCustom").takeIf { choice == "custom" && it.isNotBlank() } ?: normal
    }

    internal fun configure(web: WebView, t: Tab) {
        val isPrivate = t.incognito && !profiles
        web.settings.apply {
            javaScriptEnabled = settings.bool("br.javascript")
            domStorageEnabled = !isPrivate
            cacheMode = if (t.incognito) WebSettings.LOAD_NO_CACHE else WebSettings.LOAD_DEFAULT
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            safeBrowsingEnabled = settings.bool("br.safeBrowsing")
            setSupportMultipleWindows(true)
            javaScriptCanOpenWindowsAutomatically = true // onCreateWindow decides
            mediaPlaybackRequiresUserGesture = true
            textZoom = settings.long("br.textSize").toInt()
            blockNetworkImage = settings.bool("br.blockImages")
            builtInZoomControls = true
            displayZoomControls = false
            useWideViewPort = true
            loadWithOverviewMode = true
        }
        identify(web.settings, userAgent(t))
        if (WebViewFeature.isFeatureSupported(WebViewFeature.ALGORITHMIC_DARKENING)) {
            WebSettingsCompat.setAlgorithmicDarkeningAllowed(web.settings, settings.string("br.darkMode") != "off")
        }
        val manager = cookieManager(t)
        if (profiles && t.incognito) manager.setAcceptCookie(settings.bool("br.cookies")) else acceptCookies()
        manager.setAcceptThirdPartyCookies(web, !settings.bool("br.thirdPartyCookies"))
    }

    /** WebView's own client hints, read before a user agent of ours empties them. */
    private var ownHints: UserAgentMetadata? = null

    /** The user agent and the client hints together: sites that check for robots turn away a browser whose two differ. */
    @Suppress("DEPRECATION") // newer WebViews drop X-Requested-With themselves
    private fun identify(s: WebSettings, agent: String) {
        val hints = if (WebViewFeature.isFeatureSupported(WebViewFeature.USER_AGENT_METADATA)) {
            ownHints ?: WebSettingsCompat.getUserAgentMetadata(s).also { ownHints = it }
        } else null
        s.userAgentString = agent
        if (hints != null) WebSettingsCompat.setUserAgentMetadata(
            s, hintsFor(agent, hints, WebViewFeature.isFeatureSupported(WebViewFeature.USER_AGENT_METADATA_FORM_FACTORS)),
        )
        if (settings.bool("br.stripHeaders") && WebViewFeature.isFeatureSupported(WebViewFeature.REQUESTED_WITH_HEADER_ALLOW_LIST)) {
            WebSettingsCompat.setRequestedWithHeaderOriginAllowList(s, emptySet())
        }
    }

    internal fun signalHeaders(): Map<String, String> = buildMap {
        val signals = settings.list("br.signals")
        if ("doNotTrack" in signals) put("DNT", "1")
        if ("saveData" in signals) put("Save-Data", "on")
    }

    // ── tabs ─────────────────────────────────────────────────────────────

    private fun homepage(): String? =
        settings.string("br.homepageUrl").takeIf { settings.string("br.homepage") == "custom" && it.isNotBlank() }?.let(::resolve)

    /** [home]: an empty [input] opens the homepage. A window a page opened gets nothing of its own. */
    internal fun newTab(input: String?, incognito: Boolean, background: Boolean, home: Boolean = true): Tab {
        val t = Tab(nextId++, incognito)
        tabs += t
        val address = input?.takeIf { it.isNotBlank() }
        val start = if (address != null) resolve(address) else if (home) homepage() else null
        if (start != null) t.url = start.also { t.pageHost = host(it) }
        if (!background || active == null) select(t.id) else if (t.url.isNotEmpty()) web(t)
        save()
        changed()
        return t
    }

    fun openTab(url: String?, incognito: Boolean, background: Boolean): Long = newTab(url, incognito, background).id

    fun select(id: Long) {
        val next = tabs.firstOrNull { it.id == id } ?: return
        if (activeId != id) active?.let { snapshot(it); it.web?.onPause() }
        activeId = id
        next.used = ++clock
        show()
        refreshBookmarked(next)
        save()
        changed()
    }

    /** The tab closed last. [spareFrom]: empty tabs from this id on only took its place. */
    private class Closed(val tab: Tab, val at: Int, val wasActive: Boolean, val spareFrom: Long)
    private var closed: Closed? = null
    private var forgetting: Job? = null

    /** Closes a tab, and keeps it for [UNDO_MS] in case the person wants it back. An incognito tab is gone at once. */
    fun close(id: Long) {
        val t = tabs.firstOrNull { it.id == id } ?: return
        forgetClosed()
        if (!t.incognito) {
            if (t.web != null) {
                snapshot(t)
                sleep(t)
            }
            val alone = tabs.none { it !== t && !it.incognito }
            closed = Closed(t, tabs.indexOf(t), id == activeId, if (alone) nextId else Long.MAX_VALUE)
            forgetting = scope.launch {
                delay(UNDO_MS)
                forgetClosed()
            }
        }
        close(listOf(t))
    }

    fun reopen(id: Long) {
        val c = closed?.takeIf { it.tab.id == id } ?: return
        closed = null
        forgetting?.cancel()
        tabs.add(c.at.coerceAtMost(tabs.size), c.tab)
        val spare = tabs.filter { it.id >= c.spareFrom && !it.incognito && (it.url.isEmpty() || it.url == homepage()) }
        if (c.wasActive || active in spare) select(id)
        close(spare)
        save()
        changed()
    }

    private fun forgetClosed() {
        closed?.let { deleteThumb(it.tab) }
        closed = null
        forgetting?.cancel()
    }

    private fun deleteThumb(t: Tab) {
        data.thumbFile(t.id, t.incognito)?.let { f -> scope.launch(Dispatchers.IO) { f.delete() } }
    }

    fun closeAll(incognito: Boolean) = close(tabs.filter { it.incognito == incognito })

    private fun close(gone: List<Tab>) {
        if (gone.isEmpty()) return
        flushBlocked()
        val at = tabs.indexOfFirst { it.id == activeId }
        for (t in gone) {
            cancelPrompts(t.id)
            signIns.filterValues { it.first == t.id }.keys.toList().forEach { answerPrompt(it, false, false) }
            if (t.incognito) t.web?.clearCache(true)
            drop(t)
            if (closed?.tab !== t) deleteThumb(t)
            tabs -= t
        }
        if (gone.any { it.incognito } && tabs.none { it.incognito }) wipePrivate()
        if (active == null) {
            val next = tabs.getOrNull(at.coerceIn(0, maxOf(tabs.size - 1, 0)))
            if (next == null) newTab(null, false, background = false) else select(next.id)
        }
        save()
        changed()
    }

    private fun wipePrivate() {
        data.forgetPrivate()
        if (!profiles) return // nothing was stored: cookies and storage were off
        val name = privateProfile
        privateSession++
        val store = ProfileStore.getInstance()
        val profile = store.getProfile(name) ?: return
        profile.cookieManager.removeAllCookies(null)
        profile.webStorage.deleteAllData()
        profile.geolocationPermissions.clearAll()
        // Refused while the profile is loaded; the next start deletes it.
        runCatching { store.deleteProfile(name) }
    }

    fun tabList(): List<BrowserTab> {
        active?.let(::snapshot)
        return tabs.map { BrowserTab(it.id, it.title, it.url, it.incognito, it.id == activeId, it.thumbPath) }
    }

    internal fun save() {
        val records = tabs.map { TabRecord(it.id, it.url, it.title, it.incognito, it.id == activeId, it.thumbPath) }
        scope.launch(Dispatchers.IO) { data.saveTabs(records) }
    }

    /** A small picture of the page for the tab switcher. Never of a private one. */
    private fun snapshot(t: Tab) {
        val web = t.web ?: return
        val file = data.thumbFile(t.id, t.incognito) ?: return
        if (web.width <= 0 || web.height <= 0) return
        val height = minOf(web.height, web.width * 4 / 3)
        val bitmap = Bitmap.createBitmap(web.width / THUMB_SCALE, height / THUMB_SCALE, Bitmap.Config.RGB_565)
        Canvas(bitmap).apply {
            scale(1f / THUMB_SCALE, 1f / THUMB_SCALE)
            translate(-web.scrollX.toFloat(), -web.scrollY.toFloat())
            web.draw(this)
        }
        t.thumbPath = file.path
        scope.launch(Dispatchers.IO) {
            file.parentFile?.mkdirs()
            file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 80, it) }
        }
    }

    // ── navigation ───────────────────────────────────────────────────────

    private fun resolve(input: String) = Address.resolve(input, settings.string("br.searchEngine"), settings.string("br.searchCustom"))

    fun load(input: String) {
        if (input.isBlank()) return
        val url = resolve(input)
        val t = active ?: newTab(null, settings.bool("br.incognitoDefault"), background = false)
        t.url = url
        t.pageHost = host(url)
        t.error = null
        val web = web(t, load = false)
        t.saved = null
        configure(web, t)
        web.loadUrl(url, signalHeaders())
        show()
        changed()
    }

    fun reload() {
        val t = active ?: return
        if (t.url.isEmpty()) return
        val web = t.web
        // Shown at once: a page that answers fast would otherwise look as if nothing was done.
        t.loading = true
        t.progress = 0
        when {
            web == null -> show()
            // What the WebView holds after a failure is its own error page.
            t.error != null -> web.loadUrl(t.url, signalHeaders())
            else -> web.reload()
        }
        t.error = null
        changed()
    }

    fun stop() {
        val t = active ?: return
        t.web?.stopLoading()
        t.loading = false
        changed()
    }

    fun back() {
        if (leaveFullScreen()) return
        val t = active ?: return
        val web = t.web
        if (web?.canGoBack() == true) web.goBack()
        else if (settings.string("br.backNoHistory") == "close" && tabs.size > 1) close(t.id)
    }

    fun forward() {
        active?.web?.takeIf { it.canGoForward() }?.goForward()
    }

    fun setDesktop(on: Boolean) = changeSite({ it.copy(desktop = on) })

    fun setBlocking(on: Boolean) = changeSite({ it.copy(blocking = on) })

    private fun changeSite(change: (com.grs.trawl.data.SiteRuleEntity) -> com.grs.trawl.data.SiteRuleEntity) {
        val t = active ?: return
        scope.launch {
            data.changeRule(t.pageHost, t.incognito, change)
            t.web?.let { configure(it, t); it.reload() }
            changed()
        }
    }

    fun find(text: String) {
        active?.web?.findAllAsync(text)
    }

    fun findNext(forward: Boolean) {
        active?.web?.findNext(forward)
    }

    fun clearFind() {
        active?.web?.clearMatches()
    }

    // ── state ────────────────────────────────────────────────────────────

    fun state(): PageState {
        val t = active ?: newTab(null, false, background = false)
        return PageState(
            tabId = t.id, url = t.url, title = t.title, loading = t.loading, progress = t.progress.toLong(),
            canBack = t.web?.canGoBack() == true, canForward = t.web?.canGoForward() == true,
            secure = t.error == null && t.url.startsWith("https://"),
            foundCount = if (settings.bool("br.media.badge")) listed(t).size.toLong() else 0,
            blockedCount = t.blocked.get().toLong(), bookmarked = t.bookmarked,
            desktop = desktop(t),
            blocking = blocker.on(t.pageHost, t.incognito), tabCount = tabs.size.toLong(), incognito = t.incognito,
            errorCode = t.error,
        )
    }

    /** Tells Flutter, at most five times a second. Safe on any thread. */
    internal fun changed() {
        scope.launch {
            if (pushing) return@launch
            pushing = true
            delay(PUSH_MS)
            pushing = false
            if (active?.loading != true) spinner?.done()
            Graph.events.publish(PageEvent(state()))
        }
    }

    internal fun refreshBookmarked(t: Tab) {
        val url = t.url
        scope.launch {
            val marked = withContext(Dispatchers.IO) { data.bookmarked(url) }
            if (t.url == url && t.bookmarked != marked) {
                t.bookmarked = marked
                changed()
            }
        }
    }

    fun refreshBookmarks() = tabs.forEach(::refreshBookmarked)

    internal fun message(id: String, args: Map<String, String> = emptyMap()) = Graph.events.publish(MessageEvent(id, args))

    private var countedBlocked = HashMap<Long, Int>()

    /** Adds what was blocked since last time to the month. Private tabs are not counted. */
    internal fun flushBlocked() {
        var n = 0L
        for (t in tabs) {
            if (t.incognito) continue
            val now = t.blocked.get()
            n += (now - (countedBlocked.put(t.id, now) ?: 0)).coerceAtLeast(0)
        }
        if (n > 0) scope.launch(Dispatchers.IO) { data.addBlocked(n) }
    }

    /** A new page in [t]: what the last one had is gone. */
    internal fun newPage(t: Tab) {
        flushBlocked()
        countedBlocked[t.id] = 0
        t.blocked.set(0)
        t.finder = Finder(settings.string("br.media.extraTypes").lowercase().split(',', ' ').map { it.trim().removePrefix(".") }.filter { it.isNotEmpty() }.toSet())
        cancelPrompts(t.id)
    }

    // ── what the page holds ──────────────────────────────────────────────

    /** Safe on any thread. */
    internal fun noticed(t: Tab, found: Found) {
        changed()
        if (found.kind != "video" && found.kind != "music" && found.stream == null) return
        val page = t.url
        val finder = t.finder
        scope.launch {
            val agent = userAgent(t)
            val cookie = cookieManager(t).getCookie(found.url)
            withContext(Dispatchers.IO) { probes.withPermit { inspect(finder, found, page, agent, cookie) } }
            changed()
        }
    }

    /** Asks the server how big a file is, or reads a playlist. Nothing is stored. */
    private fun inspect(finder: Finder, found: Found, page: String, agent: String, cookie: String?) {
        runCatching {
            val request = Request.Builder().url(found.url).header("User-Agent", agent)
            referer(page, found.url)?.let { request.header("Referer", it) }
            cookie?.let { request.header("Cookie", it) }
            if (found.stream == null) request.head()
            core.clients.client().newBuilder().followRedirects(true).build().newCall(request.build()).execute().use { r ->
                if (!r.isSuccessful) return
                if (found.stream != null) finder.playlist(found.url, r.peekBody(MAX_PLAYLIST).string())
                else finder.sized(found.url, r.header("Content-Length")?.toLongOrNull() ?: -1, r.header("Content-Type")?.substringBefore(';'))
            }
        }
    }

    private fun listed(t: Tab) = t.finder.list(settings.long("br.media.minSize"))

    fun found(): List<FoundItem> {
        val t = active ?: return emptyList()
        return listed(t).map {
            FoundItem(
                id = it.id, url = it.url, title = if (settings.bool("br.mediaTitleAsName") && isMedia(it.kind)) t.title.ifBlank { it.title } else it.title,
                kind = FileKind.valueOf(it.kind.uppercase()), size = it.size, isProtected = it.isProtected, likelyAd = it.likelyAd,
                quality = it.quality, streamType = it.stream?.let { s -> DlType.valueOf(s.uppercase()) }, mime = it.mime,
            )
        }
    }

    /** Null when there is no such item. A protected one is refused with E-11. */
    fun specFor(foundId: String): AddSpec {
        val t = active
        val item = t?.finder?.get(foundId) ?: throw com.grs.trawl.channel.FlutterError("E-25")
        if (item.isProtected) throw com.grs.trawl.channel.FlutterError("E-11")
        val title = t.title.takeIf { settings.bool("br.mediaTitleAsName") && isMedia(item.kind) && it.isNotBlank() }
        val name = title?.let {
            val own = item.url.toHttpUrlOrNull()?.pathSegments?.lastOrNull().orEmpty()
            val ext = if (item.stream != null) "mp4" else Names.extension(own).ifEmpty { Kinds.extensionForMime(item.mime).orEmpty() }
            if (ext.isEmpty()) null else "$it.$ext"
        }
        return spec(t, item.url, name, item.kind)
    }

    private fun isMedia(kind: String) = kind == "video" || kind == "music"

    /** The download as the browser would have asked for it: this address's cookies, this page as referer. */
    private fun spec(t: Tab, url: String, name: String?, kind: String?): AddSpec = AddSpec(
        url = url, headers = listOfNotNull(referer(t.url, url)?.let { HeaderPair("Referer", it) }), startNow = true, scheduled = false,
        name = name, kind = kind?.let { FileKind.valueOf(it.uppercase()) }, pageUrl = t.url.ifEmpty { null },
        cookies = cookieManager(t).getCookie(url), userAgent = userAgent(t),
        username = signedIn(t, url)?.username, password = signedIn(t, url)?.password,
    )

    /** What the person signed in to this address's site with, in this tab. Never sent on over a less secure connection. */
    private fun signedIn(t: Tab, url: String): StoredCredential? =
        if (t.pageSecure && !url.startsWith("https:", ignoreCase = true)) null else t.signedIn[host(url)]

    // ── downloads the page starts ────────────────────────────────────────

    internal fun download(t: Tab, url: String, disposition: String?, mime: String?) {
        t.loading = false // no page comes of it, so no page says it has finished
        changed()
        val parsed = url.toHttpUrlOrNull()
        if (parsed == null) {
            message("E-35", mapOf("scheme" to url.substringBefore(':').take(20)))
            return
        }
        if (Finder.unsupported(t.pageHost) || Finder.unsupported(parsed.host)) {
            message("E-35", mapOf("scheme" to "YouTube"))
            return
        }
        val name = Names.resolve(disposition, url, url, mime).value
        val spec = spec(t, url, name, Kinds.of(name, mime))
        if (!settings.bool("br.interceptDownloads")) {
            systemDownload(spec, name)
            return
        }
        prompt(t, "download", parsed.host, name, spec) { allow, _ ->
            if (allow && settings.bool("br.closeTabAfterCapture")) close(t.id)
        }
    }

    /** Android's own downloader, for when the person doesn't want Trawl to take the site's downloads. */
    private fun systemDownload(spec: AddSpec, name: String) {
        runCatching {
            val request = DownloadManager.Request(Uri.parse(spec.url))
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            spec.userAgent?.let { request.addRequestHeader("User-Agent", it) }
            spec.cookies?.let { request.addRequestHeader("Cookie", it) }
            spec.headers.forEach { request.addRequestHeader(it.name, it.value) }
            app.getSystemService(DownloadManager::class.java).enqueue(request)
        }
    }

    // ── prompts ──────────────────────────────────────────────────────────

    internal fun prompt(t: Tab?, type: String, host: String, detail: String? = null, spec: AddSpec? = null, answer: (Boolean, Boolean) -> Unit) {
        val id = "p${++nextPrompt}"
        prompts[id] = (t?.id ?: 0L) to answer
        Graph.events.publish(BrowserPromptEvent(id, type, host, detail, spec))
    }

    fun answerPrompt(id: String, allow: Boolean, remember: Boolean) {
        signIns.remove(id)?.second?.invoke(null, false)
        prompts.remove(id)?.second?.invoke(allow, remember)
    }

    internal fun cancelPrompts(tabId: Long) {
        prompts.filterValues { it.first == tabId }.keys.toList().forEach { prompts.remove(it)?.second?.invoke(false, false) }
    }

    // ── a page's sign-in ─────────────────────────────────────────────────

    /** Kept apart from [prompts]: the page's own start must not answer them, only the person or closing the tab. */
    private val signIns = HashMap<String, Pair<Long, (StoredCredential?, Boolean) -> Unit>>()

    internal fun signIn(t: Tab, host: String, handler: HttpAuthHandler) {
        fun ask() {
            val id = "p${++nextPrompt}"
            signIns[id] = t.id to { who, save ->
                if (who == null) {
                    handler.cancel()
                } else {
                    if (save) scope.launch(Dispatchers.IO) { data.saveSignIn(host, who.username, Vault().seal(who.password), t.incognito) }
                    t.signedIn[host] = who
                    handler.proceed(who.username, who.password)
                }
            }
            Graph.events.publish(BrowserPromptEvent(id, "signIn", host, null, null))
        }
        // A saved one is tried once, and only for the page's own site over a secure connection.
        if (t.incognito || !handler.useHttpAuthUsernamePassword() || host != t.pageHost || !t.pageSecure) return ask()
        scope.launch {
            val saved = withContext(Dispatchers.IO) { core.store.credential(NO_DOWNLOAD, host) }
            if (saved != null) {
                t.signedIn[host] = saved
                handler.proceed(saved.username, saved.password)
            } else ask()
        }
    }

    fun signIn(id: String, username: String, password: String, save: Boolean) {
        signIns.remove(id)?.second?.invoke(StoredCredential(username, password), save)
    }

    /** D12: once, the first time the browser is opened with no list on. */
    private fun askForBlockList() {
        if (askedThisRun || prefs.getBoolean(ASKED, false)) return
        askedThisRun = true
        scope.launch {
            if (withContext(Dispatchers.IO) { blocker.lists().any { it.enabled } }) return@launch
            // The screen subscribes as it builds.
            delay(ASK_DELAY_MS)
            prompt(null, "blockList", "") { allow, _ ->
                prefs.edit().putBoolean(ASKED, true).apply()
                if (allow) scope.launch {
                    withContext(Dispatchers.IO) { blocker.setEnabled(Blocker.DEFAULT_LIST, true) }?.let { message(it.id, it.args) }
                }
            }
        }
    }

    // ── clearing and shortcuts ───────────────────────────────────────────

    suspend fun clearData(what: List<String>) {
        if ("history" in what) {
            withContext(Dispatchers.IO) { data.clearHistory() }
            tabs.forEach { it.web?.clearHistory(); it.saved = null }
        }
        if ("cookies" in what) {
            val done = CompletableDeferred<Unit>()
            cookies.removeAllCookies { done.complete(Unit) }
            done.await()
            cookies.flush()
        }
        if ("cache" in what) {
            val own = tabs.firstOrNull { !it.incognito && it.web != null }?.web
            val web = own ?: WebView(app)
            web.clearCache(true)
            if (own == null) web.destroy()
            tabs.forEach { it.thumbPath = null }
            withContext(Dispatchers.IO) { File(app.cacheDir, THUMBS).deleteRecursively() }
        }
        if ("siteData" in what) {
            WebStorage.getInstance().deleteAllData()
            GeolocationPermissions.getInstance().clearAll()
        }
        changed()
    }

    /** Android's share sheet, with the page's address. */
    fun shareLink() {
        val url = active?.url?.takeIf { it.isNotEmpty() } ?: return
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url)
        app.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    // ── a long press on a picture ────────────────────────────────────────

    /** False when it is not one Trawl can fetch, so the page keeps the long press. */
    internal fun image(t: Tab, url: String): Boolean {
        val parsed = url.toHttpUrlOrNull() ?: return false
        if (Finder.unsupported(t.pageHost) || Finder.unsupported(parsed.host)) return false
        prompt(t, "image", parsed.host, spec = spec(t, url, null, "photo")) { _, _ -> }
        return true
    }

    fun addToHomeScreen() {
        val t = active ?: return
        if (t.incognito || t.url.isEmpty()) return
        val manager = app.getSystemService(ShortcutManager::class.java)
        if (!manager.isRequestPinShortcutSupported) return
        val label = t.title.ifBlank { t.pageHost }.take(30)
        val open = Incoming.open(app, "browser", text = t.url)
        manager.requestPinShortcut(
            ShortcutInfo.Builder(app, "page:${t.url.hashCode()}").setShortLabel(label)
                .setIcon(Icon.createWithResource(app, app.applicationInfo.icon)).setIntent(open).build(),
            null,
        )
    }

    companion object {
        private const val PRIVATE = "incognito-"
        private const val THUMBS = "tabs"
        private const val ASKED = "askedForBlockList"
        private const val MAX_LIVE = 3

        /** A second longer than the message with Undo stays. */
        private const val UNDO_MS = 8000L
        private const val THUMB_SCALE = 3
        private const val PUSH_MS = 200L
        private const val ASK_DELAY_MS = 500L
        private const val MAX_PLAYLIST = 2L * 1024 * 1024
        private const val NO_DOWNLOAD = -1L

        fun host(url: String) = url.toHttpUrlOrNull()?.host.orEmpty()

        /** What a browser sends by default: the whole page address to its own site, only the origin elsewhere. */
        fun referer(page: String, target: String): String? {
            val from = page.toHttpUrlOrNull() ?: return null
            val to = target.toHttpUrlOrNull() ?: return null
            if (from.isHttps && !to.isHttps) return null
            val clean = from.newBuilder().username("").password("").fragment(null)
            if (from.scheme == to.scheme && from.host == to.host && from.port == to.port) return clean.build().toString()
            return clean.encodedPath("/").query(null).build().toString()
        }

        fun blocker(app: Context, core: Core, data: BrowserData) = Blocker(
            File(app.filesDir, "blocklists"), core.db, core.settings, data, { core.clients.client() },
            useFilterLists = { core.settings.set("ad.filterLists", true) },
            schedule = { on -> ListUpdateWorker.schedule(app, on, core.settings.long("ad.updateEvery")) },
            // The settings row counts them. Written only when it differs, as every "ad." change reads the lists again.
            listsOn = { ids -> if (core.settings.list("ad.lists").toSet() != ids.toSet()) core.settings.set("ad.lists", ids) },
        )

        /** Call on the main thread, once. */
        suspend fun create(app: Context, core: Core): Browser {
            val data = BrowserData(core.db, File(app.cacheDir, THUMBS))
            val blocker = blocker(app, core, data)
            withContext(Dispatchers.IO) { data.init() }
            return Browser(app, core, data, blocker).also { it.restore() }
        }
    }
}
