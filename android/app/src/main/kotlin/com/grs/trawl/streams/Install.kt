package com.grs.trawl.streams

import com.grs.trawl.ChannelModule
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.channel.StreamsApi
import com.grs.trawl.channel.StreamsApiImpl
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.engine.HostGate
import com.grs.trawl.engine.Runner
import com.grs.trawl.engine.RunnerHost
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

private fun runnerFor(core: Core) = StreamRunner(
    core.db, core.store, core.files, core.files::streamDir, core.settings, core.clients,
    // ponytail: its own gate, so streams and plain files count connections to a host separately.
    HostGate(core.store, core.settings, System::currentTimeMillis),
    conditions = { core.conditions.state.value },
)

/** Plugs HLS and DASH into the engine and Flutter. Call from `TrawlApp.onCreate`, next to `Graph.start`. */
fun installStreams(graph: Graph) {
    val runner = object : Runner {
        @Volatile private var real: StreamRunner? = null
        suspend fun get(): StreamRunner = real ?: runnerFor(graph.core()).also { real = it }
        override suspend fun run(download: Download, host: RunnerHost) = get().run(download, host)
    }
    graph.registerRunner(DownloadType.HLS, runner)
    graph.registerRunner(DownloadType.DASH, runner)
    graph.modules += object : ChannelModule {
        private var messenger: BinaryMessenger? = null
        override fun attach(messenger: BinaryMessenger) {
            this.messenger = messenger
            StreamsApi.setUp(messenger, StreamsApiImpl(Graph::core))
        }
        override fun detach() {
            messenger?.let { StreamsApi.setUp(it, null) }
            messenger = null
        }
    }
    // A removed download takes its pieces with it; the engine only knows about the finished file.
    graph.scope.launch(Dispatchers.IO) {
        val core = graph.core()
        launch(start = CoroutineStart.UNDISPATCHED) { core.engine.rowsRemoved.collect { runner.get().discard(it) } }
        // Removals this process missed.
        core.files.cleanLeftovers(core.db.downloads().all().map { it.id }.toSet())
    }
}
