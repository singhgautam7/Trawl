package com.grs.trawl.torrent

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import com.grs.trawl.ChannelModule
import com.grs.trawl.Graph
import com.grs.trawl.channel.TorrentsApi
import com.grs.trawl.channel.TorrentsApiImpl
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.engine.Runner
import com.grs.trawl.engine.RunnerHost
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Read once, when the first torrent call arrives. Tests shorten the waits. */
@Volatile internal var torrentTimes = TorrentTimes()

private val lock = Mutex()
@Volatile private var instance: Torrents? = null

internal suspend fun torrents(app: Context): Torrents {
    val core = Graph.core()
    return lock.withLock { instance ?: Torrents(app.applicationContext, core, torrentTimes).also { instance = it } }
}

/** The alias in the manifest that claims magnet links and torrent files. */
private fun claimLinks(context: Context, on: Boolean) = context.packageManager.setComponentEnabledSetting(
    ComponentName(context.packageName, "${context.packageName}.TorrentLinks"),
    if (on) PackageManager.COMPONENT_ENABLED_STATE_DEFAULT else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
    PackageManager.DONT_KILL_APP,
)

/** Plugs torrents into the engine and Flutter. Call from `TrawlApp.onCreate`, next to `Graph.start`. */
fun installTorrents(graph: Graph, context: Context) {
    val app = context.applicationContext
    graph.registerRunner(DownloadType.TORRENT, object : Runner {
        override suspend fun run(download: Download, host: RunnerHost) = torrents(app).run(download, host)
    })
    graph.modules += object : ChannelModule {
        private var messenger: BinaryMessenger? = null
        override fun attach(messenger: BinaryMessenger) {
            this.messenger = messenger
            TorrentsApi.setUp(messenger, TorrentsApiImpl(app) { torrents(app) })
        }
        override fun detach() {
            messenger?.let { TorrentsApi.setUp(it, null) }
            messenger = null
        }
    }
    graph.scope.launch(Dispatchers.IO) {
        val core = graph.core()
        val t = torrents(app)
        TorrentStates.onStop = { id -> graph.scope.launch(Dispatchers.IO) { t.stopSharing(id) } }
        claimLinks(app, t.enabled)
        launch(start = CoroutineStart.UNDISPATCHED) { core.engine.rowsChanged.collect { t.rowChanged(it) } }
        launch(start = CoroutineStart.UNDISPATCHED) { core.engine.rowsRemoved.collect { t.cleanUp(it) } }
        launch {
            core.settings.changes.collect { key ->
                if (!key.startsWith("tr.") && key != "dl.speedLimit") return@collect
                if (key == "tr.enabled") {
                    claimLinks(app, t.enabled)
                    if (!t.enabled) core.engine.snapshot().filter { it.type == DownloadType.TORRENT && it.state.isActive }
                        .forEach { core.engine.pause(it.id) }
                }
                t.session.apply()
                if (key == "tr.trackerListUrl") t.refreshTrackerList()
                t.wakeSharing()
            }
        }
        launch { core.conditions.state.map { listOf(it.online, it.unmetered, it.charging, it.roaming) }.collect { t.wakeSharing() } }
        t.startUp()
        t.shareLoop()
    }
}
