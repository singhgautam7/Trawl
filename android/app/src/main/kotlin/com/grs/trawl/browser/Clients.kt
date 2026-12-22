package com.grs.trawl.browser

import com.grs.trawl.Graph
import com.grs.trawl.channel.LaunchAction
import android.Manifest
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.net.http.SslError
import android.os.Message
import android.view.View
import android.view.ViewGroup
import android.webkit.GeolocationPermissions
import android.webkit.HttpAuthHandler
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.ServiceWorkerClient
import android.webkit.ServiceWorkerController
import android.webkit.SslErrorHandler
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.grs.trawl.MainActivity
import java.io.ByteArrayInputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonPrimitive

/** An empty answer for a blocked request. */
private fun nothing() = WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))

/** Runs on WebView's request thread: decides at once and never waits. */
internal fun Browser.intercept(t: Tab?, request: WebResourceRequest): WebResourceResponse? {
    val uri = request.url
    if (t == null || (uri.scheme != "http" && uri.scheme != "https")) return null
    val url = uri.toString()
    val host = uri.host.orEmpty()
    if (request.isForMainFrame) {
        t.pageHost = host // the page's own requests follow, before onPageStarted
        t.pageSecure = uri.scheme == "https"
        return null
    }
    val accept = request.requestHeaders["Accept"]
    if (blocker.blocks(Req(url, host, t.pageHost, ReqType.guess(url, accept)), t.incognito)) {
        t.blocked.incrementAndGet()
        changed()
        return nothing()
    }
    if (settings.bool("br.media.detect") && !Finder.unsupported(t.pageHost)) t.finder.offer(url)?.let { noticed(t, it) }
    return null
}

private const val WIDEN = """(function(){
function widen(){document.querySelectorAll('meta[name=viewport]').forEach(function(m){if(m.content!=='width=980')m.content='width=980'})}
var o=new MutationObserver(widen);o.observe(document,{childList:true,subtree:true});widen();
addEventListener('load',function(){widen();o.disconnect()});
})()"""

/**
 * Desktop mode lays the page out 980 wide, as other browsers do. WebView always obeys a page that asks for the
 * phone's width, so the page's wish is rewritten. The user agent tells the mode: the script is added only once.
 */
private const val WIDE_PAGE = "if(self===top&&!/Android|Mobile/.test(navigator.userAgent))$WIDEN"

private var finderScript: String? = null

/** Gives a new WebView its clients and the one channel the page script may talk through. */
internal fun Browser.connect(web: WebView, t: Tab) {
    web.webViewClient = PageClient(this, t)
    web.webChromeClient = ChromeClient(this, t)
    web.setDownloadListener { url, _, disposition, mime, _ -> download(t, url, disposition, mime) }
    web.setOnLongClickListener {
        val hit = web.hitTestResult
        val picture = hit.type == WebView.HitTestResult.IMAGE_TYPE || hit.type == WebView.HitTestResult.SRC_IMAGE_ANCHOR_TYPE
        picture && image(t, hit.extra.orEmpty())
    }

    val script = finderScript ?: app.assets.open("finder.js").bufferedReader().use { it.readText() }.also { finderScript = it }
    if (settings.bool("br.media.detect") && WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
        WebViewCompat.addWebMessageListener(web, "trawlFound", setOf("*")) { _, message, _, _, _ ->
            val text = runCatching { message.data }.getOrNull() ?: return@addWebMessageListener
            if (Finder.unsupported(t.pageHost)) return@addWebMessageListener
            val found = t.finder.fromScript(text)
            found.forEach { noticed(t, it) }
            if (found.isEmpty()) changed()
        }
        // Reaches frames too, where many players live.
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(web, script, setOf("*"))
        }
    }

    if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
        WebViewCompat.addDocumentStartJavaScript(web, WIDE_PAGE, setOf("*"))
    }

    if (!t.incognito) watchServiceWorkers(ServiceWorkerController.getInstance())
}

/** A site's service worker makes requests of its own, which must be blocked too. */
internal fun Browser.watchServiceWorkers(controller: ServiceWorkerController) {
    controller.serviceWorkerWebSettings.allowFileAccess = false
    controller.serviceWorkerWebSettings.allowContentAccess = false
    controller.setServiceWorkerClient(object : ServiceWorkerClient() {
        override fun shouldInterceptRequest(request: WebResourceRequest) = intercept(active, request)
    })
}

private class PageClient(private val browser: Browser, private val tab: Tab) : WebViewClient() {
    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) = browser.intercept(tab, request)

    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
        val scheme = request.url.scheme?.lowercase()
        if (request.isForMainFrame) tab.pageSecure = scheme == "https" // a redirect is not intercepted again
        if (scheme == "http" || scheme == "https" || scheme == "about") return false
        when (scheme) {
            "file", "content", "javascript", "data", "blob" -> Unit
            "magnet" -> if (browser.settings.bool("tr.enabled")) Graph.deliver(LaunchAction("torrent", request.url.toString()))
            else browser.message("E-35", mapOf("scheme" to scheme))
            // A frame may not send the person to another app unless they tapped in it.
            else -> if (request.isForMainFrame || request.hasGesture()) browser.otherApp(tab, request.url.toString(), request.hasGesture())
        }
        return true
    }

    override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) {
        browser.newPage(tab)
        tab.url = url.takeUnless { it == "about:blank" }.orEmpty()
        tab.pageHost = Browser.host(url)
        tab.title = ""
        tab.error = null
        tab.loading = true
        tab.progress = 0
        browser.configure(view, tab) // desktop mode is per site
        if (Finder.unsupported(tab.pageHost)) browser.message("E-35", mapOf("scheme" to "YouTube"))
        browser.refreshBookmarked(tab)
        browser.changed()
    }

    override fun onPageCommitVisible(view: WebView, url: String) {
        hide(view)
        // These keep the phone's user agent, so the script that goes by it leaves them narrow.
        if (tab.pageHost in browser.phoneOnly && browser.desktop(tab)) view.evaluateJavascript(WIDEN, null)
    }

    /** A WebView can't pass a robot check as a computer: it would ask again without end. */
    override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
        if (!request.isForMainFrame || request.method != "GET" || !isRobotCheck(response.responseHeaders.orEmpty())) return
        val host = Browser.host(request.url.toString())
        tab.pageHost = host // a redirect may have led here
        if (!browser.desktop(tab) || !browser.phoneOnly.add(host)) return
        view.stopLoading()
        browser.configure(view, tab)
        view.loadUrl(request.url.toString(), browser.signalHeaders())
    }

    override fun onPageFinished(view: WebView, url: String) {
        tab.loading = false
        hide(view)
        if (browser.settings.bool("br.forceZoom") && !browser.desktop(tab)) view.evaluateJavascript(FORCE_ZOOM, null)
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) && browser.settings.bool("br.media.detect")) {
            view.evaluateJavascript(browser.app.assets.open("finder.js").bufferedReader().use { it.readText() }, null)
        }
        browser.flushBlocked()
        browser.save()
        browser.changed()
    }

    /** Also the only call for pages that change their address without loading. */
    override fun doUpdateVisitedHistory(view: WebView, url: String, isReload: Boolean) {
        if (tab.error != null || url == "about:blank") return
        tab.url = url
        val title = view.title.orEmpty().takeUnless { it == url }.orEmpty()
        browser.scope.launch(Dispatchers.IO) { browser.data.visit(url, title, tab.incognito) }
        browser.refreshBookmarked(tab)
        browser.changed()
    }

    private fun hide(view: WebView) {
        val host = tab.pageHost
        browser.scope.launch {
            val css = withContext(Dispatchers.Default) { browser.blocker.css(host, tab.incognito) } ?: return@launch
            if (tab.web !== view || tab.pageHost != host) return@launch
            view.evaluateJavascript(
                "(function(c){var s=document.getElementById('trawl-hide');if(!s){s=document.createElement('style');s.id='trawl-hide';" +
                    "(document.head||document.documentElement).appendChild(s)}s.textContent=c})(${JsonPrimitive(css)})",
                null,
            )
        }
    }

    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
        if (!request.isForMainFrame) return
        tab.loading = false
        tab.error = when {
            !browser.core.conditions.state.value.online -> "E-01"
            error.errorCode == ERROR_HOST_LOOKUP -> "E-21"
            error.errorCode == ERROR_FAILED_SSL_HANDSHAKE -> "E-23"
            error.errorCode == ERROR_UNSUPPORTED_SCHEME || error.errorCode == ERROR_BAD_URL -> "E-35"
            else -> "E-22"
        }
        browser.changed()
    }

    /** Never accepted. There is no "go on anyway" in the browser. */
    override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
        handler.cancel()
        if (error.url == tab.url || Browser.host(error.url) == tab.pageHost) {
            tab.error = "E-23"
            tab.loading = false
            browser.changed()
        }
    }

    override fun onReceivedHttpAuthRequest(view: WebView, handler: HttpAuthHandler, host: String, realm: String?) {
        // Nobody can be asked with no screen. The realm is the page's own words, so it is not shown.
        if (MainActivity.active == null) handler.cancel() else browser.signIn(tab, host, handler)
    }

    /** The page's process died, often for memory. The tab loads again when it is next shown. */
    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
        browser.drop(tab)
        tab.error = "E-22"
        browser.changed()
        return true
    }

    private companion object {
        const val FORCE_ZOOM = "(function(){var m=document.querySelector('meta[name=viewport]');if(m)m.content='width=device-width,initial-scale=1,user-scalable=yes,maximum-scale=10'})()"
    }
}

/** "Allow" opens without asking only what a tap asked for, and never a link that picks the exact part of an app. */
internal fun opensUnasked(setting: String, tapped: Boolean, namesComponent: Boolean) = setting == "allow" && tapped && !namesComponent

/** Another app, after the person says yes unless [opensUnasked]. */
internal fun Browser.otherApp(t: Tab, url: String, tapped: Boolean) {
    if (settings.string("br.externalApps") == "block") return
    val intent = runCatching {
        if (url.startsWith("intent:")) Intent.parseUri(url, Intent.URI_INTENT_SCHEME) else Intent(Intent.ACTION_VIEW, Uri.parse(url))
    }.getOrNull() ?: return
    val fallback = intent.getStringExtra("browser_fallback_url")?.takeIf { Address.url(it) == it }
    val named = intent.component != null || intent.selector != null
    // A page may only reach what a link could: browsable activities, chosen by Android, with nothing granted.
    intent.addCategory(Intent.CATEGORY_BROWSABLE)
    intent.component = null
    intent.selector = null
    intent.clipData = null as ClipData?
    intent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
    fun open() {
        if (runCatching { app.startActivity(intent) }.isFailure) fallback?.let { if (active === t) load(it) }
    }
    if (opensUnasked(settings.string("br.externalApps"), tapped, named)) return open()
    prompt(t, "externalApp", t.pageHost, intent.scheme ?: intent.`package`) { allow, _ -> if (allow) open() }
}

private class ChromeClient(private val browser: Browser, private val tab: Tab) : WebChromeClient() {
    override fun onProgressChanged(view: WebView, newProgress: Int) {
        tab.progress = newProgress
        browser.changed()
    }

    override fun onReceivedTitle(view: WebView, title: String) {
        tab.title = title
        browser.scope.launch(Dispatchers.IO) { browser.data.retitle(tab.url, title, tab.incognito) }
        browser.changed()
    }

    override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
        val activity = MainActivity.active ?: return false
        browser.scope.launch {
            val intent = params.createIntent()
            if (params.mode == FileChooserParams.MODE_OPEN_MULTIPLE) intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            val data = activity.ask(intent)
            val clip = data?.clipData
            val picked = if (clip != null) (0 until clip.itemCount).map { clip.getItemAt(it).uri } else listOfNotNull(data?.data)
            // Only what the system picker hands out: never a path to Trawl's own files.
            callback.onReceiveValue(picked.filter { it.scheme == "content" }.toTypedArray().takeIf { it.isNotEmpty() })
        }
        return true
    }

    // ── camera, microphone, location ─────────────────────────────────────

    private var waiting: PermissionRequest? = null

    override fun onPermissionRequest(request: PermissionRequest) {
        val wanted = request.resources.mapNotNull {
            when (it) {
                PermissionRequest.RESOURCE_VIDEO_CAPTURE -> Triple(it, "camera", listOf(Manifest.permission.CAMERA))
                PermissionRequest.RESOURCE_AUDIO_CAPTURE ->
                    Triple(it, "microphone", listOf(Manifest.permission.RECORD_AUDIO))
                else -> null // protected media ids and MIDI are not offered
            }
        }
        if (wanted.isEmpty()) return request.deny()
        waiting = request
        askEach(request.origin.host.orEmpty(), wanted.map { it.second to it.third }) { ok ->
            if (waiting !== request) return@askEach
            waiting = null
            if (ok) request.grant(wanted.map { it.first }.toTypedArray()) else request.deny()
        }
    }

    override fun onPermissionRequestCanceled(request: PermissionRequest) {
        if (waiting === request) waiting = null
    }

    override fun onGeolocationPermissionsShowPrompt(origin: String, callback: GeolocationPermissions.Callback) {
        askEach(Uri.parse(origin).host.orEmpty(), listOf("location" to listOf(Manifest.permission.ACCESS_COARSE_LOCATION))) { ok ->
            callback.invoke(origin, ok, false) // Trawl remembers, not WebView
        }
    }

    /** The site's saved answer or the person's, for each thing, then Android's own permission. */
    private fun askEach(host: String, wanted: List<Pair<String, List<String>>>, done: (Boolean) -> Unit) {
        val (kind, android) = wanted.firstOrNull() ?: return done(true)
        fun system() {
            browser.scope.launch {
                val activity = MainActivity.active
                val ok = activity != null && android.all { activity.request(it) }
                if (ok) askEach(host, wanted.drop(1), done) else done(false)
            }
        }
        val saved = SitePermissions.get(browser.data.rule(host, tab.incognito)?.permissions, kind)
        when {
            browser.settings.string("br.perm") == "block" || saved == false -> done(false)
            saved == true -> system()
            else -> browser.prompt(tab, kind, host) { allow, remember ->
                if (remember) browser.scope.launch {
                    browser.data.changeRule(host, tab.incognito) { it.copy(permissions = SitePermissions.set(it.permissions, kind, allow)) }
                }
                if (allow) system() else done(false)
            }
        }
    }

    // ── new windows ──────────────────────────────────────────────────────

    override fun onCreateWindow(view: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message): Boolean {
        val popups = browser.data.rule(tab.pageHost, tab.incognito)?.popups ?: browser.settings.string("br.popups")
        val newTabs = browser.settings.string("br.newTabs")
        // A tapped link that wants a new tab is not a pop-up, unless the person wants to be asked.
        val wanted = if (isUserGesture) newTabs != "ask" else popups == "allow"
        if (!wanted && !isUserGesture && popups == "block") return false

        fun open(message: Message?) {
            val next = browser.newTab(null, tab.incognito, background = true, home = false)
            next.url = "about:blank"
            val web = browser.web(next, load = false)
            val transport = message?.obj as? WebView.WebViewTransport ?: return
            transport.webView = web
            message.sendToTarget()
            if (!isUserGesture || newTabs != "back") browser.select(next.id)
        }
        if (wanted) {
            open(resultMsg)
        } else {
            // WebView won't wait for the person, so take the address first and open it if they say yes.
            val probe = WebView(view.context)
            probe.settings.javaScriptEnabled = false
            probe.webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(v: WebView, request: WebResourceRequest) = nothing()
                override fun onPageStarted(v: WebView, url: String, favicon: android.graphics.Bitmap?) {
                    v.stopLoading()
                    v.post { v.destroy() }
                    if (!url.startsWith("http") || Address.url(url) == null) return
                    browser.prompt(tab, "popup", tab.pageHost, url) { allow, remember ->
                        if (remember) browser.scope.launch {
                            browser.data.changeRule(tab.pageHost, tab.incognito) { it.copy(popups = if (allow) "allow" else "block") }
                        }
                        if (allow) browser.newTab(url, tab.incognito, background = false)
                    }
                }
            }
            (resultMsg.obj as WebView.WebViewTransport).webView = probe
            resultMsg.sendToTarget()
        }
        return true
    }

    override fun onCloseWindow(window: WebView) = browser.close(tab.id)

    // ── full-screen video ────────────────────────────────────────────────

    override fun onShowCustomView(view: View, callback: CustomViewCallback) {
        val activity = MainActivity.active ?: return callback.onCustomViewHidden()
        leaveFullScreen()
        val window = activity.window
        (window.decorView as ViewGroup).addView(view, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        view.setBackgroundColor(android.graphics.Color.BLACK)
        view.keepScreenOn = true
        WindowCompat.getInsetsController(window, view).hide(WindowInsetsCompat.Type.systemBars())
        fullScreen = Triple(view, callback, window)
    }

    override fun onHideCustomView() {
        leaveFullScreen()
    }
}

private var fullScreen: Triple<View, WebChromeClient.CustomViewCallback, android.view.Window>? = null

/** True when there was a full-screen video to leave. */
internal fun leaveFullScreen(): Boolean {
    val (view, callback, window) = fullScreen ?: return false
    fullScreen = null
    (view.parent as? ViewGroup)?.removeView(view)
    WindowCompat.getInsetsController(window, window.decorView).show(WindowInsetsCompat.Type.systemBars())
    callback.onCustomViewHidden()
    return true
}
