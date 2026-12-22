package com.grs.trawl.system.widget

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.MainActivity
import com.grs.trawl.engine.Live
import com.grs.trawl.system.clipboard.ClipboardWatcher
import com.grs.trawl.system.clipboard.PasteNotice
import com.grs.trawl.system.overlay.FloatingWindow
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Call from `Application.onCreate`, after `Graph.start`. */
fun installSurfaces(app: Application) = Surfaces.install(app)

/**
 * Keeps the widgets and the floating window in step with the engine: after a change, at most once a second,
 * and not at all while nothing happens. Nothing here wakes the phone or needs Flutter.
 */
object Surfaces {
    private const val GAP_MS = 1000L

    val live = ConcurrentHashMap<Long, Live>()
    private val wake = Channel<Unit>(Channel.CONFLATED)

    /** True while one of Trawl's screens is in front: the floating window stays away then. */
    @Volatile var appVisible = false
        private set

    fun install(app: Application) {
        val floating = FloatingWindow(app)
        watchScreens(app, floating)
        Graph.scope.launch(Dispatchers.Default) {
            val c = Graph.core()
            PasteNotice.sync(app, c.settings)
            launch {
                merge(c.engine.rowsChanged.map { }, c.engine.rowsRemoved.map { }).collect { wake.trySend(Unit) }
            }
            launch {
                c.engine.live.collect {
                    live[it.id] = it
                    wake.trySend(Unit)
                }
            }
            launch { c.settings.changes.collect { changed(app, c, it) } }
            for (tick in wake) {
                // A fault in a widget must not take the downloads down with the process.
                try {
                    draw(app, c, floating)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w("Trawl", "Surfaces: ${e.javaClass.simpleName}")
                }
                delay(GAP_MS)
            }
        }
    }

    private suspend fun draw(app: Context, c: Core, floating: FloatingWindow) {
        val rows = c.engine.snapshot()
        live.keys.retainAll(rows.filter { it.state.holdsSlot }.map { it.id }.toSet())
        val glance = Glance.of(rows, live)
        // Nobody sees a progress step with the screen off; the next one after it comes on draws it.
        if (glance.running.isEmpty() || app.getSystemService(PowerManager::class.java).isInteractive) {
            Widgets.update(app, glance)
        }
        withContext(Dispatchers.Main) { floating.show(glance, c.settings) }
    }

    private suspend fun changed(app: Context, c: Core, key: String) {
        if (key.startsWith("au.clip.")) PasteNotice.sync(app, c.settings)
        if (!key.startsWith("ov.")) return
        // Asked for only here, when the person turns the window on.
        if (key == "ov.enabled" && c.settings.bool(key) && !Settings.canDrawOverlays(app)) {
            withContext(Dispatchers.Main) {
                MainActivity.active?.startActivity(
                    Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${app.packageName}")),
                )
            }
        }
        wake.trySend(Unit)
    }

    private fun watchScreens(app: Application, floating: FloatingWindow) {
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            private var started = 0

            override fun onActivityStarted(activity: Activity) {
                if (started++ == 0) {
                    appVisible = true
                    floating.hide()
                    if (activity is MainActivity) ClipboardWatcher.cameToFront(activity)
                }
            }

            override fun onActivityStopped(activity: Activity) {
                if (--started == 0) {
                    appVisible = false
                    wake.trySend(Unit)
                }
            }

            override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
            override fun onActivityResumed(activity: Activity) = Unit
            override fun onActivityPaused(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
            override fun onActivityDestroyed(activity: Activity) = Unit
        })
    }
}
