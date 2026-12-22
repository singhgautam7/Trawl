package com.grs.trawl

import android.app.Application
import com.grs.trawl.channel.CoreChannels
import com.grs.trawl.browser.installBrowser
import com.grs.trawl.streams.installStreams
import com.grs.trawl.system.Hosting
import com.grs.trawl.system.widget.installSurfaces

class TrawlApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Graph.modules += CoreChannels(this)
        installStreams(Graph)
        installBrowser(Graph)
        Graph.start(this)
        Hosting.start(this)
        installSurfaces(this)
    }
}
