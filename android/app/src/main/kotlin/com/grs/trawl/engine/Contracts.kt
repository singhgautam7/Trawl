package com.grs.trawl.engine

import com.grs.trawl.data.Download
import java.io.Closeable
import java.io.IOException

/** A problem from the study's error catalogue. [id] is `E-03` and so on; [args] fill the message. */
class TrawlError(val id: String, val args: Map<String, String> = emptyMap(), val httpCode: Int? = null, cause: Throwable? = null) :
    IOException(id, cause)

/** An open work file. Writes to different places may run at the same time. */
interface WorkFile : Closeable {
    val uri: String
    fun writeAt(position: Long, buffer: ByteArray, count: Int)
    /** Makes everything written so far safe on disk. */
    fun flush()
    fun length(): Long
    fun setLength(bytes: Long)
    fun readAt(position: Long, buffer: ByteArray): Int
}

data class SavedFile(val uri: String, val name: String)

/** Everything that touches storage. Failures are [TrawlError]: E-03 full, E-04 FAT32, E-14 folder lost, E-60 other. */
interface FileStore {
    /** Creates the work file, or opens it again when [Download.fileUri] is set. E-40 when it has gone. */
    fun openWork(download: Download): WorkFile
    /** Gives the finished file its real name and makes it visible. Never overwrites unless [replace]. */
    fun finish(download: Download, replace: Boolean): SavedFile
    /** The name [finish] is going to use. The engine saves it first, so that [findFinished] can look for it. */
    fun finishName(download: Download, replace: Boolean): String = download.finalName
    /** The file a [finish] left behind before the row could say so: the final name with exactly the expected size, else null. */
    fun findFinished(download: Download): SavedFile? = null
    fun delete(uri: String): Boolean
    fun exists(uri: String): Boolean
    fun rename(uri: String, name: String): SavedFile
    fun move(uri: String, toFolder: String): SavedFile
    /** The first half of a move: a checked copy, safe against a kill. [dropSource] ends it once the copy is noted. */
    fun copy(uri: String, toFolder: String): SavedFile
    fun dropSource(uri: String) { delete(uri) }
    /** At start: deletes a source whose copy is in [inUse] while the source itself no longer is. */
    fun settleCopies(inUse: Set<String>) {}
    /** A name free in the folder and not in [taken]: `name (1).ext`. */
    fun freeName(folderUri: String, name: String, taken: Set<String>): String
    fun freeBytes(folderUri: String): Long
    /** Throws E-14, E-04 or E-03 when [bytes] can't be saved there. */
    fun checkRoom(folderUri: String, bytes: Long)
    /** The folder for a file type, following `fs.*`. */
    fun folderFor(kind: String): String
    fun label(folderUri: String): String
}

/** Reads settings by key. Defaults come from assets/settings.json. */
interface Settings {
    fun bool(key: String): Boolean
    fun long(key: String): Long
    fun int(key: String): Int = long(key).toInt()
    fun string(key: String): String
    fun list(key: String): List<String>
    val changes: kotlinx.coroutines.flow.Flow<String>
}

/** Live numbers for a running download. Never saved. */
data class Live(val id: Long, val doneBytes: Long, val speed: Long, val etaSec: Long, val permille: Int)

/** Runs one download from start to end. HTTP and stream runners implement it. */
interface Runner {
    /**
     * Returns when every byte is saved and the file is in place. Throws [TrawlError] when it can't go on,
     * and CancellationException when stopped, after saving a checkpoint.
     */
    suspend fun run(download: Download, host: RunnerHost)
}

/** What the engine offers a [Runner]. */
interface RunnerHost {
    suspend fun update(change: (Download) -> Download): Download
    suspend fun setState(state: com.grs.trawl.data.State, subState: String? = null)
    fun progress(live: Live)
    /** Waits until [bytes] may be read, for the global and per-download speed limits. */
    suspend fun throttle(downloadId: Long, bytes: Int)

    // ── Added by the HTTP engine (both have a default so other implementers keep compiling) ──

    /**
     * Saves the row as it is now (with [downloadedBytes]) together with [parts], in one transaction, and returns when it is written.
     * The caller has already flushed the file (study 04 R-FILE-4). Changing `finalName` through [update]
     * while `fileUri` is still null moves the name reservation and `tempName` with it.
     */
    suspend fun checkpoint(parts: List<com.grs.trawl.data.Part>, downloadedBytes: Long) {}

    /** A short message for the person, an error id from the catalogue (for example E-10 when a site limit was learned). */
    fun note(errorId: String, args: Map<String, String> = emptyMap()) {}
}
