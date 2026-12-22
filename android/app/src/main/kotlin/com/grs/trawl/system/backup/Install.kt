package com.grs.trawl.system.backup

import android.content.Context
import com.grs.trawl.ChannelModule
import com.grs.trawl.Graph
import com.grs.trawl.browser.reloadBrowserRules
import com.grs.trawl.channel.BackupApi
import com.grs.trawl.channel.BackupApiImpl
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch

/** Plugs backup into Flutter and keeps the weekly one booked. Call from `TrawlApp.onCreate`, next to `Graph.start`. */
fun installBackup(graph: Graph, context: Context) {
    val app = context.applicationContext
    graph.modules += object : ChannelModule {
        private var messenger: BinaryMessenger? = null
        override fun attach(messenger: BinaryMessenger) {
            this.messenger = messenger
            BackupApi.setUp(messenger, BackupApiImpl(app, Graph::core, ::reloadBrowserRules))
        }
        override fun detach() {
            messenger?.let { BackupApi.setUp(it, null) }
            messenger = null
        }
    }
    graph.scope.launch {
        val core = graph.core()
        fun arm() = runCatching { AutoBackup.arm(app, core) }
        arm()
        core.settings.changes.filter { it == "bk.auto" || it == "bk.autoFolder" }.collect { arm() }
    }
}
