package com.grs.trawl

import android.app.Application
import com.grs.trawl.channel.CoreChannels
import com.grs.trawl.streams.installStreams
import com.grs.trawl.system.Hosting

class TrawlApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // Later steps add their modules and runners here, before start.
        Graph.modules += CoreChannels(this)
        installStreams(Graph)
        Graph.start(this)
        Hosting.start(this)
    }
}
