package com.grs.trawl.browser

import android.content.Context
import android.graphics.Color
import android.view.View
import android.widget.FrameLayout
import com.grs.trawl.ChannelModule
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.channel.BrowserApi
import com.grs.trawl.channel.BrowserApiImpl
import com.grs.trawl.channel.GrabberApi
import com.grs.trawl.channel.GrabberApiImpl
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** The browser and grabber channels. The browser itself is made when first needed and lives with the process. */
class BrowserModule(private val graph: Graph) : ChannelModule {
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var made: CompletableDeferred<Browser>? = null
    private var messenger: BinaryMessenger? = null
    private val grabber = GrabberApiImpl(graph)

    /** Set on the first attach or by [ListUpdateWorker], which has no activity. */
    @Volatile private var app: Context? = null

    suspend fun browser(context: Context? = null): Browser {
        context?.let { app = it.applicationContext }
        val pending = made ?: CompletableDeferred<Browser>().also { d ->
            made = d
            main.launch {
                val core: Core = graph.core()
                d.complete(Browser.create(checkNotNull(app), core))
            }
        }
        return pending.await()
    }

    override fun attach(messenger: BinaryMessenger) {
        this.messenger = messenger
        BrowserApi.setUp(messenger, BrowserApiImpl(::browser))
        GrabberApi.setUp(messenger, grabber)
    }

    override fun detach() {
        val m = messenger ?: return
        BrowserApi.setUp(m, null)
        GrabberApi.setUp(m, null)
        messenger = null
    }

    /** A running browser keeps site settings in memory. */
    internal suspend fun reloadRules() {
        made?.takeIf { it.isCompleted }?.await()?.data?.init()
    }

    /** A blocker with no tabs or WebViews, for the weekly update. */
    internal suspend fun listBlocker(context: Context): Blocker {
        made?.takeIf { it.isCompleted }?.let { return it.await().blocker }
        val core = graph.core()
        val data = BrowserData(core.db, java.io.File(context.cacheDir, "tabs"))
        return Browser.blocker(context, core, data)
    }

    internal fun viewFactory(): PlatformViewFactory = object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            val container = FrameLayout(context)
            val colors = args as? Map<*, *>
            fun color(key: String, other: Int) = (colors?.get(key) as? Number)?.toInt() ?: other
            val spinner = PullSpinner(context, color("disc", Color.WHITE), color("arc", Color.DKGRAY))
            var gone = false
            main.launch {
                val browser = browser(context)
                if (!gone) browser.attach(container, spinner)
            }
            return object : PlatformView {
                override fun getView(): View = container
                override fun dispose() {
                    gone = true
                    leaveFullScreen()
                    main.launch { browser(context).detach(container) }
                }
            }
        }
    }

    /** The application context, before any screen asks. */
    internal fun remember(context: Context) {
        app = context.applicationContext
    }
}

private var module: BrowserModule? = null

/** Plugs the browser and grabber in. Call from `TrawlApp.onCreate`, next to `Graph.start`. */
fun installBrowser(graph: Graph) {
    val m = BrowserModule(graph).also { module = it }
    graph.modules += m
    ListUpdateWorker.source = { context -> m.listBlocker(context) }
}

/** After a restore wrote site settings to the database. */
suspend fun reloadBrowserRules() {
    module?.reloadRules()
}

/** Registers the `trawl/browser` view. Call from `MainActivity.configureFlutterEngine`. */
fun registerBrowserViews(activity: Context, engine: FlutterEngine) {
    val m = module ?: return
    m.remember(activity)
    engine.platformViewsController.registry.registerViewFactory("trawl/browser", m.viewFactory())
}
