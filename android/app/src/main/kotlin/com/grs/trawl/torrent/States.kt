package com.grs.trawl.torrent

import com.grs.trawl.channel.TorrentLive
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.State
import java.util.concurrent.ConcurrentHashMap

/** What rows, notifications and the keep-alive rules need to know about torrents, without libtorrent. */
object TorrentStates {
    val live = ConcurrentHashMap<Long, TorrentLive>()
    /** Finished rows that are sharing or wait for Wi-Fi to share, and whether they need Wi-Fi. */
    val sharing = ConcurrentHashMap<Long, Boolean>()
    /** Android's task manager stopped a sharing row. */
    @Volatile var onStop: (Long) -> Unit = {}

    fun idle(gettingInfo: Boolean = false, ratio: Double = 0.0, seedRatio: Double = 0.0) =
        TorrentLive(0, 0, 0, ratio, false, seedRatio, gettingInfo, false)

    fun of(d: Download): TorrentLive? = if (d.type != DownloadType.TORRENT) null
    else live[d.id] ?: idle(gettingInfo = d.state == State.PROBING)

    fun isSharing(d: Download) = d.state == State.COMPLETED && sharing.containsKey(d.id)
}
