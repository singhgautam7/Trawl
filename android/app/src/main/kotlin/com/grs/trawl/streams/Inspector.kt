package com.grs.trawl.streams

import com.grs.trawl.channel.DlType
import com.grs.trawl.channel.StreamInfo
import com.grs.trawl.channel.StreamOption
import com.grs.trawl.engine.Settings
import com.grs.trawl.engine.TrawlError
import okhttp3.HttpUrl

/** What the quality sheet shows for a playlist. Problems come back in `errorId`, never as a failure. */
object StreamInspector {
    suspend fun inspect(url: HttpUrl, settings: Settings, fetch: Fetch): StreamInfo {
        val guess = if (url.encodedPath.endsWith(".mpd")) DlType.DASH else DlType.HLS
        return try {
            val m = readManifest(url, fetch)
            val video = Selection.video(m.videos, null, settings)
            // Reading the pick's own playlist gives the length, and refuses protected or live media before anything is queued.
            val pieces = video.pieces()
            val duration = pieces.sumOf { it.durationMs }
            val audios = m.audiosFor(video)
            val audio = Selection.audio(audios, null, settings)
            val subtitles = m.subtitlesFor(video)
            val picked = Selection.subtitles(subtitles, null, settings)
            val ranged = pieces.all { it.chunk.length != null }
            fun size(o: Option) = when {
                ranged && o.id == video.id -> pieces.sumOf { it.chunk.length!! }
                o.bandwidth != null && duration > 0 -> o.bandwidth * duration / 8000
                else -> -1
            }
            fun option(o: Option, selected: Boolean) = StreamOption(
                id = o.id, label = o.label, bytes = size(o), selected = selected, height = o.height?.toLong(),
                bandwidth = o.bandwidth?.toLong(), language = o.language, codecs = o.codecs,
            )
            StreamInfo(
                type = DlType.entries[m.type.ordinal], title = StreamNames.fromUrl(url, m.title),
                video = m.videos.sortedByDescending { (it.height ?: 0) * 100_000_000L + (it.bandwidth ?: 0) }.map { option(it, it.id == video.id) },
                audio = audios.map { option(it, it.id == audio?.id) },
                subtitles = subtitles.map { s -> option(s, picked.any { it.id == s.id }) },
                durationMs = duration,
            )
        } catch (e: TrawlError) {
            StreamInfo(guess, StreamNames.fromUrl(url), emptyList(), emptyList(), emptyList(), 0, e.id)
        }
    }
}
