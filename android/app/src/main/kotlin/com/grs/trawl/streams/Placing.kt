package com.grs.trawl.streams

import com.grs.trawl.data.Download
import com.grs.trawl.engine.FileStore
import com.grs.trawl.engine.SavedFile
import com.grs.trawl.engine.WorkFile
import java.io.File
import kotlin.coroutines.cancellation.CancellationException

/** A file that is in its place, and its size. */
class Placed(val file: SavedFile, val size: Long)

/**
 * Writes finished files to their place so that a kill at any moment leaves neither a second file nor a half one.
 * A small note per output, in the download's private folder, says which file is being written and how far it got.
 */
internal class Placing(private val files: FileStore, private val dir: File, private val replace: Boolean = false) {
    private class Note(val state: String, val uri: String, val name: String, val size: Long)

    private fun file(key: String) = File(dir, "$PREFIX$key")

    private fun read(f: File): Note? = runCatching {
        val l = f.readLines()
        Note(l[0], l[1], l[2], l[3].toLong())
    }.getOrNull()

    private fun write(key: String, note: Note) {
        val tmp = File(dir, "$PREFIX$key.tmp")
        tmp.outputStream().use {
            it.write("${note.state}\n${note.uri}\n${note.name}\n${note.size}".toByteArray())
            it.fd.sync()
        }
        check(tmp.renameTo(file(key)))
    }

    /**
     * Puts the output [key], named [d].finalName in [d].folderUri, in place. [fill] writes it from the start and may
     * run again after a kill. [opened] hears which file is being written before the first byte.
     */
    suspend fun place(
        key: String, d: Download, known: String? = null, opened: suspend (String) -> Unit = {}, fill: suspend (WorkFile) -> Unit,
    ): Placed {
        val note = read(file(key))
        if (note != null) when (note.state) {
            DONE -> if (files.exists(note.uri)) return Placed(SavedFile(note.uri, note.name), note.size)
            // Every byte is written; only the last step may be missing, and it may be done twice.
            READY -> if (files.exists(note.uri)) return finish(key, d.copy(fileUri = note.uri, finalName = note.name), note.size)
            else files.findFinished(d.copy(fileUri = note.uri, finalName = note.name, totalSize = note.size))?.let {
                write(key, Note(DONE, it.uri, it.name, note.size))
                return Placed(it, note.size)
            }
        }
        val reuse = (note?.uri?.ifEmpty { null } ?: known)?.takeIf { files.exists(it) }
        if (reuse == null) {
            // A kill between creating the file and noting it leaves it empty, under this download's partial name.
            if (note?.state == OPEN && d.tempName != d.finalName) {
                files.findFinished(d.copy(fileUri = null, finalName = d.tempName, totalSize = 0))?.let { files.delete(it.uri) }
            }
            write(key, Note(OPEN, "", d.finalName, -1))
        }
        val work = files.openWork(d.copy(fileUri = reuse, totalSize = -1))
        val size = try {
            work.use {
                // The note first: from then on this file is found again, or removed with the download.
                write(key, Note(WORK, it.uri, d.finalName, -1))
                opened(it.uri)
                fill(it)
                it.length()
            }
        } catch (e: Exception) {
            // A failed output (a full disk, say) would only hold space. A stop keeps it: the next run writes over it.
            if (e !is CancellationException) discard(key)
            throw e
        }
        val named = d.copy(fileUri = work.uri)
        val name = files.finishName(named, replace)
        write(key, Note(READY, work.uri, name, size))
        return finish(key, named.copy(finalName = name), size)
    }

    private fun finish(key: String, d: Download, size: Long): Placed {
        val saved = files.finish(d, replace)
        write(key, Note(DONE, saved.uri, saved.name, size))
        return Placed(saved, size)
    }

    /** Deletes every file written so far: for starting over and for a removed download. */
    fun discard() {
        dir.listFiles().orEmpty().filter { it.name.startsWith(PREFIX) }.forEach { f -> read(f)?.let { files.delete(it.uri) } }
    }

    /** Drops one output, so it can be written again under another name. */
    fun discard(key: String) {
        read(file(key))?.let { files.delete(it.uri) }
        file(key).delete()
    }

    fun forget() {
        dir.listFiles().orEmpty().filter { it.name.startsWith(PREFIX) }.forEach { it.delete() }
    }

    private companion object {
        const val PREFIX = "place-"
        const val OPEN = "open"
        const val WORK = "work"
        const val READY = "ready"
        const val DONE = "done"
    }
}
