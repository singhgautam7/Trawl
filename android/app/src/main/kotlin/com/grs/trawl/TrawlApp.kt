package com.grs.trawl

import android.app.Application
import com.grs.trawl.channel.CoreChannels
import com.grs.trawl.browser.installBrowser
import com.grs.trawl.streams.installStreams
import com.grs.trawl.system.backup.installBackup
import com.grs.trawl.system.speed.installSpeed
import com.grs.trawl.system.Hosting
import com.grs.trawl.system.widget.installSurfaces
import com.grs.trawl.torrent.installTorrents

class TrawlApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Graph.modules += CoreChannels(this)
        installStreams(Graph)
        installBrowser(Graph)
        installTorrents(Graph, this)
        installBackup(Graph, this)
        installSpeed(Graph, this)
        Graph.start(this)
        Hosting.start(this)
        installSurfaces(this)
    }
}
