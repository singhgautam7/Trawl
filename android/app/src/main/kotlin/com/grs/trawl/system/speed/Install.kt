package com.grs.trawl.system.speed

import android.content.Context
import com.grs.trawl.ChannelModule
import com.grs.trawl.Graph
import com.grs.trawl.channel.SpeedApi
import com.grs.trawl.channel.SpeedApiImpl
import io.flutter.plugin.common.BinaryMessenger

/** Plugs the speed test into Flutter. Call from `TrawlApp.onCreate`, next to `Graph.start`. */
fun installSpeed(graph: Graph, context: Context) {
    val api = SpeedApiImpl(context.applicationContext, Graph.scope, Graph::core, Graph.events::publish)
    graph.modules += object : ChannelModule {
        private var messenger: BinaryMessenger? = null
        override fun attach(messenger: BinaryMessenger) {
            this.messenger = messenger
            SpeedApi.setUp(messenger, api)
        }
        override fun detach() {
            // Nobody is left to watch it.
            api.stop()
            messenger?.let { SpeedApi.setUp(it, null) }
            messenger = null
        }
    }
}
