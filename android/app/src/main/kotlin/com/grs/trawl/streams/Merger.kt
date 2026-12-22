package com.grs.trawl.streams

import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.common.util.TimestampAdjuster
import androidx.media3.extractor.DefaultExtractorInput
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.DiscardingTrackOutput
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.extractor.ts.TsExtractor
import androidx.media3.muxer.BufferInfo
import androidx.media3.muxer.Mp4Muxer
import androidx.media3.muxer.SeekableMuxerOutput
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.engine.WorkFile
import java.io.Closeable
import java.io.EOFException
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.nio.ByteBuffer

/** One continuous timeline of one track: an init section, if any, then its pieces in order. */
class Group(val durationUs: Long, val files: List<File>)

/** A track source. [groups] line up across sources by index (discontinuities and periods). */
class Source(val groups: Map<Int, Group>)

/** Several files read as one, so the pieces never need joining on disk. */
private class Files(private val files: List<File>) : DataReader, Closeable {
    val length = files.sumOf { it.length() }
    private var index = 0
    private var stream: FileInputStream? = null

    fun seek(position: Long) {
        close()
        var left = position
        index = 0
        while (index < files.size && left >= files[index].length()) left -= files[index++].length()
        if (index < files.size) stream = FileInputStream(files[index]).also { it.channel.position(left) }
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        while (true) {
            if (index >= files.size) return C.RESULT_END_OF_INPUT
            val s = stream ?: FileInputStream(files[index]).also { stream = it }
            val n = s.read(buffer, offset, length)
            if (n >= 0) return n
            close()
            index++
        }
    }

    override fun close() {
        stream?.close()
        stream = null
    }
}

private const val PRIME_BYTES = 8L shl 20

private class Sample(val type: Int, val timeUs: Long, val flags: Int, val data: ByteArray)

/** Pulls samples out of one [Group] with Media3's extractors. Holds only what has been read and not yet taken. */
private class Demux(files: List<File>) : ExtractorOutput, Closeable {
    val formats = HashMap<Int, Format>()
    val queue = ArrayDeque<Sample>()
    private val types = HashSet<Int>()
    private val seen = HashSet<Int>()
    private val source = Files(files)
    private var tracksDone = false
    private var ended = false
    private val seek = PositionHolder()
    private lateinit var extractor: Extractor
    private lateinit var input: DefaultExtractorInput

    init {
        try {
            open(0)
            extractor = DefaultExtractorsFactory().createExtractors().firstOrNull { e ->
                try { e.sniff(input) } catch (x: EOFException) { false } finally { input.resetPeekPosition() }
            } ?: throw IOException("Unknown media")
            // The real timestamps, so picture and sound from separate files stay together.
            if (extractor is TsExtractor) extractor = TsExtractor(
                TsExtractor.MODE_SINGLE_PMT, TimestampAdjuster(TimestampAdjuster.MODE_NO_OFFSET), DefaultTsPayloadReaderFactory(),
            )
            extractor.init(this)
        } catch (e: Throwable) {
            source.close()
            throw e
        }
    }

    private fun open(position: Long) {
        source.seek(position)
        input = DefaultExtractorInput(source, position, source.length)
    }

    private fun step() {
        when (extractor.read(input, seek)) {
            Extractor.RESULT_END_OF_INPUT -> ended = true
            Extractor.RESULT_SEEK -> open(seek.position)
        }
    }

    /** The next sample without taking it, or null at the end. */
    fun peek(): Sample? {
        while (queue.isEmpty() && !ended) step()
        return queue.firstOrNull()
    }

    /** Reads until every track has said what it is and given a sample. */
    fun prime() {
        // Capped, for a track that is announced and never comes.
        while (!ended && queue.size < 1000 && queuedBytes() < PRIME_BYTES && !(tracksDone && formats.keys.containsAll(types) && seen.containsAll(types))) step()
    }

    private fun queuedBytes() = queue.sumOf { it.data.size.toLong() }

    override fun track(id: Int, type: Int): TrackOutput =
        if (type != C.TRACK_TYPE_VIDEO && type != C.TRACK_TYPE_AUDIO) DiscardingTrackOutput()
        else if (!types.add(type)) DiscardingTrackOutput() // a second track of a kind is left out
        else Out(type)

    override fun endTracks() { tracksDone = true }
    override fun seekMap(seekMap: SeekMap) {}
    override fun close() {
        if (::extractor.isInitialized) extractor.release()
        source.close()
    }

    private inner class Out(private val type: Int) : TrackOutput {
        private var buffer = ByteArray(1 shl 16)
        private var size = 0

        private fun room(extra: Int) {
            if (buffer.size - size < extra) buffer = buffer.copyOf(maxOf(buffer.size * 2, size + extra))
        }

        override fun format(format: Format) { formats[type] = format }

        override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int): Int {
            room(length)
            val n = input.read(buffer, size, length)
            if (n == C.RESULT_END_OF_INPUT) {
                if (allowEndOfInput) return n
                throw EOFException()
            }
            size += n
            return n
        }

        override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
            room(length)
            data.readBytes(buffer, size, length)
            size += length
        }

        override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
            if (cryptoData != null || flags and C.BUFFER_FLAG_ENCRYPTED != 0) throw TrawlError("E-11")
            val start = this.size - offset - size
            if (start < 0) throw IOException("Broken sample")
            queue += Sample(type, timeUs, flags and C.BUFFER_FLAG_KEY_FRAME, buffer.copyOfRange(start, start + size))
            seen += type
            buffer.copyInto(buffer, 0, this.size - offset, this.size)
            this.size = offset
        }
    }
}

private class WorkOutput(private val file: WorkFile) : SeekableMuxerOutput {
    private var at = 0L
    private var length = 0L
    private val chunk = ByteArray(1 shl 16)

    override fun write(src: ByteBuffer): Int {
        val total = src.remaining()
        while (src.hasRemaining()) {
            val n = minOf(chunk.size, src.remaining())
            src.get(chunk, 0, n)
            file.writeAt(at, chunk, n)
            at += n
        }
        length = maxOf(length, at)
        return total
    }

    override fun getPosition() = at
    override fun setPosition(position: Long) { at = position }
    override fun getSize() = length
    override fun truncate(size: Long) {
        file.setLength(size)
        length = size
        at = minOf(at, size)
    }
    override fun isOpen() = true
    override fun close() {}
}

object Merger {
    /** What the first group of each source holds. Throws when it can't be read. */
    fun formats(sources: List<Source>): List<Format> = sources.flatMap { s ->
        Demux(s.groups.toSortedMap().values.first { it.files.isNotEmpty() }.files).use { d ->
            d.prime()
            d.formats.values.toList()
        }
    }

    fun fitsMp4(formats: List<Format>) = formats.isNotEmpty() && formats.all {
        it.sampleMimeType in Mp4Muxer.SUPPORTED_VIDEO_SAMPLE_MIME_TYPES || it.sampleMimeType in Mp4Muxer.SUPPORTED_AUDIO_SAMPLE_MIME_TYPES
    }

    /**
     * Puts the sources into one MP4 without re-encoding. Each group starts where the ones before it end, so a
     * discontinuity plays on and a missing piece inside a group keeps its place. [onBytes] also stops the work.
     */
    fun mp4(out: WorkFile, sources: List<Source>, onBytes: (Long) -> Unit) {
        out.setLength(0)
        val muxer = Mp4Muxer.Builder(WorkOutput(out)).build()
        val tracks = HashMap<Pair<Int, Int>, Int>()
        var startUs = 0L
        var bytes = 0L
        for (g in sources.flatMap { it.groups.keys }.toSortedSet()) {
            val open = ArrayList<Pair<Int, Demux>>()
            try {
                sources.forEachIndexed { i, s -> s.groups[g]?.takeIf { it.files.isNotEmpty() }?.let { open += i to Demux(it.files) } }
                open.forEach { (i, d) ->
                    d.prime()
                    d.formats.forEach { (type, format) -> tracks.getOrPut(i to type) { muxer.addTrack(format) } }
                }
                val base = open.flatMap { (_, d) -> d.queue.map { it.timeUs } }.minOrNull() ?: 0
                while (true) {
                    var best: Int = -1
                    var bestTime = Long.MAX_VALUE
                    open.forEachIndexed { n, (_, d) -> d.peek()?.let { if (it.timeUs < bestTime) { best = n; bestTime = it.timeUs } } }
                    if (best < 0) break
                    val (i, d) = open[best]
                    val s = d.queue.removeFirst()
                    val track = tracks[i to s.type] ?: continue
                    muxer.writeSampleData(track, ByteBuffer.wrap(s.data), BufferInfo(startUs + (s.timeUs - base).coerceAtLeast(0), s.data.size, s.flags))
                    bytes += s.data.size
                    onBytes(bytes)
                }
                startUs += sources.maxOf { it.groups[g]?.durationUs ?: 0 }
            } finally {
                open.forEach { it.second.close() }
            }
        }
        if (tracks.isEmpty()) throw IOException("Nothing to join")
        muxer.close()
        out.flush()
    }

    /** The files of one source, one after the other: what a `.ts` or a single fragmented track is. */
    fun concat(out: WorkFile, source: Source, onBytes: (Long) -> Unit) {
        out.setLength(0)
        val buffer = ByteArray(1 shl 17)
        var at = 0L
        source.groups.toSortedMap().values.flatMap { it.files }.forEach { f ->
            f.inputStream().use { input ->
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    out.writeAt(at, buffer, n)
                    at += n
                    onBytes(at)
                }
            }
        }
        out.flush()
    }
}
