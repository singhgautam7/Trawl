package com.grs.trawl.channel

import android.content.Context
import com.grs.trawl.ChannelModule
import com.grs.trawl.Graph
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.flow.Flow

/** The downloads, queue, settings, phone, visibility and event channels. */
class CoreChannels(private val context: Context) : ChannelModule {
    private var messenger: BinaryMessenger? = null

    override fun attach(messenger: BinaryMessenger) {
        this.messenger = messenger
        DownloadsApi.setUp(messenger, DownloadsChannel(context, Graph::core))
        QueueApi.setUp(messenger, QueueChannel(context, Graph::core))
        SettingsApi.setUp(messenger, SettingsChannel { Graph.core().settings })
        SystemApi.setUp(messenger, SystemChannel(context, Graph::core))
        VisibilityApi.setUp(messenger, object : VisibilityApi {
            override fun setVisible(ids: List<Long>, foreground: Boolean) = Graph.events.setVisible(ids, foreground)
        })
        TrawlEvents.setUp(messenger, object : TrawlEvents {
            override fun events(): Flow<TrawlEvent> = Graph.events.events()
        })
    }

    override fun detach() {
        val m = messenger ?: return
        DownloadsApi.setUp(m, null)
        QueueApi.setUp(m, null)
        SettingsApi.setUp(m, null)
        SystemApi.setUp(m, null)
        VisibilityApi.setUp(m, null)
        TrawlEvents.setUp(m, null)
        // Nobody is watching: stop progress until the next UI says what is on screen.
        Graph.events.setVisible(emptyList(), false)
        messenger = null
    }
}
