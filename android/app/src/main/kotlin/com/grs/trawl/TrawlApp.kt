package com.grs.trawl

import android.app.Application
import com.grs.trawl.channel.CoreChannels

class TrawlApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // Later steps add their modules, runners and Graph.keepAlive here, before start.
        Graph.modules += CoreChannels(this)
        Graph.start(this)
    }
}
