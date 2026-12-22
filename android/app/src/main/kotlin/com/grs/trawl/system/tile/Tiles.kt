package com.grs.trawl.system.tile

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import com.grs.trawl.Graph
import com.grs.trawl.system.Act
import com.grs.trawl.system.ActionReceiver
import com.grs.trawl.system.Incoming
import com.grs.trawl.system.widget.Glance
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Says what is running. A tap pauses all of it, or carries the paused ones on. */
class DownloadsTile : TileService() {
    private var watching: Job? = null

    override fun onStartListening() {
        watching?.cancel()
        watching = Graph.scope.launch {
            val engine = Graph.core().engine
            merge(engine.rowsChanged.map { }, engine.rowsRemoved.map { }).onStart { emit(Unit) }.collect {
                val g = Glance.of(engine.snapshot(), emptyMap())
                withContext(Dispatchers.Main) { draw(g) }
            }
        }
    }

    override fun onStopListening() {
        watching?.cancel()
    }

    private fun draw(g: Glance) {
        val tile = qsTile ?: return
        tile.state = if (g.busy) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.subtitle = if (g.running.isNotEmpty()) "${g.running.size} running" else g.idleTitle
        tile.updateTile()
    }

    override fun onClick() {
        Graph.scope.launch {
            val g = Glance.of(Graph.core().engine.snapshot(), emptyMap())
            // The same path as the notification buttons.
            when {
                g.busy -> sendBroadcast(ActionReceiver.intent(this@DownloadsTile, Act.PAUSE_ALL, emptyList()))
                g.paused.isNotEmpty() -> sendBroadcast(ActionReceiver.intent(this@DownloadsTile, Act.RESUME_ALL, g.paused))
                else -> withContext(Dispatchers.Main) { openApp("downloads") }
            }
        }
    }
}

/** Opens the app, which reads the clipboard: only ever on this tap. */
class NewDownloadTile : TileService() {
    override fun onStartListening() {
        val tile = qsTile ?: return
        tile.state = Tile.STATE_INACTIVE
        tile.subtitle = "Paste a link"
        tile.updateTile()
    }

    override fun onClick() {
        if (isLocked) unlockAndRun { openApp("pasteLink") } else openApp("pasteLink")
    }
}

@SuppressLint("StartActivityAndCollapseDeprecated")
private fun TileService.openApp(kind: String) {
    val intent: Intent = Incoming.open(this, kind)
    if (Build.VERSION.SDK_INT >= 34) {
        startActivityAndCollapse(
            PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
        )
    } else {
        @Suppress("DEPRECATION")
        startActivityAndCollapse(intent)
    }
}
