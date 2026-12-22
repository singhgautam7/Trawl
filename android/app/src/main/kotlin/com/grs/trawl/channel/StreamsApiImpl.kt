package com.grs.trawl.channel

import com.grs.trawl.Core
import com.grs.trawl.engine.RequestContext
import com.grs.trawl.streams.PlaylistFetch
import com.grs.trawl.streams.StreamInspector
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

class StreamsApiImpl(private val core: suspend () -> Core) : StreamsApi {
    override suspend fun inspect(url: String, headers: List<HeaderPair>, cookies: String?, userAgent: String?): StreamInfo =
        withContext(Dispatchers.IO) {
            val c = core()
            fun refused(id: String) = StreamInfo(DlType.HLS, "", emptyList(), emptyList(), emptyList(), 0, id)
            val start = url.trim().toHttpUrlOrNull() ?: return@withContext refused("E-35")
            try {
                val ctx = RequestContext(
                    url.trim(), headers.map { it.name to it.value }, cookies?.let { listOf(start.host to it) }.orEmpty(), null,
                    c.clients.userAgent(userAgent), c.store.credential(-1, start.host),
                )
                val fetch = PlaylistFetch(c.clients, c.settings, ctx)
                StreamInspector.inspect(start, c.settings) { fetch(it) }
            } catch (e: IllegalArgumentException) {
                refused("E-35") // a header OkHttp refuses
            }
        }
}
