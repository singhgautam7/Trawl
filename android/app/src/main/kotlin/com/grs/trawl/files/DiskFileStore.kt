package com.grs.trawl.files

import android.content.Context
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import com.grs.trawl.data.Download
import com.grs.trawl.engine.FileStore
import com.grs.trawl.engine.SavedFile
import com.grs.trawl.engine.Settings
import com.grs.trawl.engine.TrawlError
import com.grs.trawl.engine.WorkFile
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel

/** Maps what storage throws to the study's errors. [missing] is what "not found" means for the call. */
internal fun mapIo(e: Throwable, missing: String = "E-60"): TrawlError {
    var t: Throwable? = e
    while (t != null) {
        if (t is TrawlError) return t
        val n = (t as? ErrnoException)?.errno
        val m = t.message.orEmpty()
        when {
            n == OsConstants.ENOSPC || n == OsConstants.EDQUOT || "No space left" in m || "ENOSPC" in m || "EDQUOT" in m ->
                return TrawlError("E-03", cause = e)
            n == OsConstants.EFBIG -> return TrawlError("E-04", cause = e)
            n == OsConstants.ESPIPE -> return TrawlError("E-41", cause = e)
            t is SecurityException -> return TrawlError("E-14", cause = e)
            t is FileNotFoundException || n == OsConstants.ENOENT -> return TrawlError(missing, cause = e)
        }
        t = t.cause?.takeIf { it !== t }
    }
    return TrawlError("E-60", cause = e)
}

private inline fun <T> guard(missing: String = "E-60", block: () -> T): T =
    try { block() } catch (e: Exception) { throw mapIo(e, missing) }

/**
 * Files on the phone: MediaStore for `media:` folders, SAF trees through [Volume], and a private folder for
 * stream pieces. [media], [saf] and [local] can be swapped for tests.
 */
class DiskFileStore(
    private val context: Context,
    private val settings: Settings,
    private val workRoot: File = File(context.filesDir, "work"),
    private val media: Volume = MediaVolume(context),
    private val saf: Volume = SafVolume(context),
    private val local: Volume = FileVolume(),
    private val mounts: () -> String = { runCatching { File("/proc/mounts").readText() }.getOrDefault("") },
) : FileStore {
    private fun forFolder(f: String) = when {
        f.startsWith("media:") -> media
        f.startsWith("content:") -> saf
        else -> local
    }
    private fun forUri(u: String) = when {
        u.startsWith("content://media/") -> media
        u.startsWith("content:") -> saf
        else -> local
    }

    private fun workName(d: Download) = if (settings.bool("dl.partSuffix")) d.tempName.ifBlank { d.finalName + ".trawlpart" } else d.finalName

    override fun openWork(download: Download): WorkFile {
        val known = download.fileUri
        if (known != null) {
            val vol = forUri(known)
            if (!vol.exists(known)) throw TrawlError("E-40")
            return open(vol, known, download.totalSize)
        }
        if (settings.string("fs.tempLocation") != "phone") {
            val vol = forFolder(download.folderUri)
            val uri = create(vol, download.folderUri, download)
            try {
                if (seekable(vol, uri)) return open(vol, uri, download.totalSize)
                vol.delete(uri)
            } catch (e: Throwable) { runCatching { vol.delete(uri) }; throw e }
        }
        // `fs.tempLocation` = phone, E-41, or no mode "rw" at all (some cloud and USB providers):
        // the file is built in private storage and [finish] copies it over in order.
        val own = create(local, streamDir(download.id).path, download)
        return try { open(local, own, download.totalSize) } catch (e: Throwable) { runCatching { local.delete(own) }; throw e }
    }

    /**
     * Written around a copy: the source, the folder, the name and then the new file. A kill leaves it behind, and the
     * half-made copy goes before the next try. While the source exists, the copy is never the only one.
     */
    private val copying = File(workRoot.parentFile, "copying")
    private fun copyNote(source: String) = File(copying, source.hashCode().toUInt().toString(16))

    private fun dropHalfCopy(source: String) {
        val note = copyNote(source)
        val lines = runCatching { note.readLines() }.getOrNull() ?: return
        if (lines.size >= 3 && lines[0] == source && forUri(source).exists(source)) {
            val made = lines.getOrNull(3)
            if (made != null) forUri(made).let { if (it.exists(made)) it.delete(made) }
            // Killed between creating the file and noting it: it is still empty.
            else forFolder(lines[1]).let { v -> v.children(lines[1])[lines[2].lowercase()]?.takeIf { v.size(it) == 0L }?.let(v::delete) }
        }
        note.delete()
    }

    private fun create(vol: Volume, folder: String, d: Download): String = guard("E-14") {
        try { vol.create(folder, workName(d), OCTET, true) } catch (e: IOException) { throw TrawlError("E-42", cause = e) }
    }

    // ponytail: only asks for the position. A provider that seeks but refuses positional writes still ends as E-60.
    private fun seekable(vol: Volume, uri: String): Boolean = try {
        vol.open(uri).use(::seekable)
    } catch (e: SecurityException) {
        throw mapIo(e)
    } catch (e: Exception) {
        false
    }

    private fun seekable(pfd: ParcelFileDescriptor) = runCatching { FileInputStream(pfd.fileDescriptor).channel.position() }.isSuccess

    private fun open(vol: Volume, uri: String, size: Long): WorkFile {
        val pfd = guard("E-40") { vol.open(uri) }
        val file = FdWork(uri, pfd)
        try {
            if (size > 0 && settings.bool("dl.preallocate") && file.length() < size) file.reserve(size)
        } catch (e: Throwable) { file.close(); throw e }
        return file
    }

    override fun finish(download: Download, replace: Boolean): SavedFile {
        val uri = download.fileUri ?: throw TrawlError("E-40")
        val src = forUri(uri)
        val dst = forFolder(download.folderUri)
        if (!guard("E-40") { src.exists(uri) }) throw TrawlError("E-40")
        return guard("E-42") {
            val name = finishName(download, replace)
            val old = if (replace) dst.children(download.folderUri)[name.lowercase()]?.takeIf { it != uri } else null
            val mime = mimeOf(download, name)
            fun copyOver(): String {
                val note = copyNote(uri).also { copying.mkdirs() }
                // The file being replaced goes only when the new one is whole, so that one is written beside it first.
                val first = if (old == null) name else "$name.trawlpart"
                val head = "$uri\n${download.folderUri}\n$first"
                note.writeText(head)
                var made = copyTo(src, uri, dst, download.folderUri, first, mime) { note.writeText("$head\n$it") }
                if (old != null) {
                    dst.delete(old)
                    made = dst.rename(made, name) ?: throw TrawlError("E-42")
                    dst.publish(made, mime)
                }
                src.delete(uri)
                note.delete()
                return made
            }
            val saved = if (src === dst) {
                val current = src.name(uri)
                old?.let(dst::delete) // the new file is whole already
                val moved = if (current == name) uri else src.rename(uri, name)
                if (moved != null) { src.publish(moved, mime); moved } else copyOver()
            } else copyOver()
            if (settings.string("fs.mediaLibrary") == "hide") runCatching { dst.hide(download.folderUri) }
            SavedFile(saved, dst.name(saved) ?: name)
        }
    }

    override fun finishName(download: Download, replace: Boolean): String = guard("E-42") {
        download.fileUri?.let(::dropHalfCopy)
        val kids = forFolder(download.folderUri).children(download.folderUri)
        fun taken(n: String) = kids[n.lowercase()].let { it != null && it != download.fileUri }
        if (replace || !taken(download.finalName)) download.finalName else Names.freeName(download.finalName, ::taken)
    }

    override fun findFinished(download: Download): SavedFile? = guard("E-14") {
        val dst = forFolder(download.folderUri)
        val uri = dst.children(download.folderUri)[download.finalName.lowercase()]
        if (uri == null || download.totalSize < 0 || dst.size(uri) != download.totalSize) return@guard null
        dst.publish(uri, mimeOf(download, download.finalName)) // the kill may have come between rename and publish
        SavedFile(uri, dst.name(uri) ?: download.finalName)
    }

    private fun mimeOf(d: Download, name: String) = d.mimeType?.takeIf { it.isNotBlank() } ?: Kinds.mimeForExtension(Names.extension(name))

    override fun delete(uri: String) = runCatching { dropHalfCopy(uri); forUri(uri).delete(uri) }.getOrDefault(false)
    override fun exists(uri: String) = runCatching { forUri(uri).exists(uri) }.getOrDefault(false)

    override fun rename(uri: String, name: String): SavedFile {
        val vol = forUri(uri)
        val clean = Names.sanitise(name)
        return guard("E-40") {
            val moved = vol.rename(uri, clean) ?: throw TrawlError("E-42")
            SavedFile(moved, vol.name(moved) ?: clean)
        }
    }

    override fun move(uri: String, toFolder: String): SavedFile = copy(uri, toFolder).also { dropSource(uri) }

    /**
     * Copies a file to another folder, on any volume, and checks the size. The source stays, and so does the note:
     * a kill before [dropSource] leaves the copy to be removed by the next try.
     */
    override fun copy(uri: String, toFolder: String): SavedFile {
        dropHalfCopy(uri)
        val src = forUri(uri)
        val dst = forFolder(toFolder)
        return guard("E-40") {
            val original = src.name(uri) ?: throw TrawlError("E-40")
            val name = Names.freeName(original) { it.lowercase() in dst.children(toFolder) }
            val note = copyNote(uri).also { copying.mkdirs() }
            val head = "$uri\n$toFolder\n$name"
            note.writeText(head)
            val made = copyTo(src, uri, dst, toFolder, name, Kinds.mimeForExtension(Names.extension(name))) { note.writeText("$head\n$it") }
            SavedFile(made, dst.name(made) ?: name)
        }
    }

    // Not [delete]: that takes the source's half copy with it.
    override fun dropSource(uri: String) {
        runCatching { forUri(uri).delete(uri) }
        copyNote(uri).delete()
    }

    override fun settleCopies(inUse: Set<String>) {
        for (note in copying.listFiles().orEmpty()) {
            val lines = runCatching { note.readLines() }.getOrNull() ?: continue
            val source = lines.getOrNull(0) ?: continue
            if (lines.getOrNull(3) in inUse && source !in inUse) dropSource(source)
        }
    }

    private fun copyTo(src: Volume, uri: String, dst: Volume, folder: String, name: String, mime: String, created: (String) -> Unit = {}): String {
        val made = try { dst.create(folder, name, mime, true) } catch (e: IOException) { throw TrawlError("E-42", cause = e) }
        try {
            created(made)
            // One way each: a provider may refuse "rw" and still take a plain write.
            src.open(uri, "r").use { from ->
                dst.open(made, "w").use { to ->
                    val input = FileInputStream(from.fileDescriptor).channel
                    val out = FileOutputStream(to.fileDescriptor).channel
                    var pos = 0L
                    val size = input.size()
                    while (pos < size) pos += input.transferTo(pos, size - pos, out)
                    try { out.force(false) } catch (e: IOException) { if (seekable(to)) throw e } // a pipe can't sync
                }
            }
            if (dst.size(made) != src.size(uri)) throw IOException("Copy is short")
            dst.publish(made, mime)
            return made
        } catch (e: Throwable) { runCatching { dst.delete(made) }; throw e }
    }

    override fun freeName(folderUri: String, name: String, taken: Set<String>): String {
        val kids = guard("E-14") { forFolder(folderUri).children(folderUri) }
        val others = taken.map { it.lowercase() }.toSet()
        return Names.freeName(name) { n ->
            val l = n.lowercase()
            l in kids || l + ".trawlpart" in kids || l in others
        }
    }

    override fun freeBytes(folderUri: String) = guard("E-14") { forFolder(folderUri).free(folderUri) }

    override fun checkRoom(folderUri: String, bytes: Long) {
        val vol = forFolder(folderUri)
        if (!guard("E-14") { vol.reachable(folderUri) }) throw TrawlError("E-14")
        if (bytes <= 0) return
        if (bytes >= FAT_LIMIT && Mounts.isFat(vol.path(folderUri), mounts())) throw TrawlError("E-04")
        val need = bytes + bytes / 20 + 16L * 1024 * 1024
        val free = vol.free(folderUri)
        if (free < need) throw TrawlError("E-03", mapOf("need" to need.toString(), "free" to free.toString()))
    }

    /** True when free space is under `fs.lowSpace`, so a running download should pause. */
    fun isLow(folderUri: String): Boolean {
        val keep = settings.long("fs.lowSpace")
        return keep > 0 && freeBytes(folderUri) < keep
    }

    override fun folderFor(kind: String): String {
        val base = settings.string("fs.defaultFolder").ifEmpty { DEFAULT_BASE }
        if (!settings.bool("fs.useTypeFolders")) return base
        settings.string("fs.typeFolder." + Kinds.typeKey(kind)).takeIf { it.isNotEmpty() }?.let { return it }
        return guard("E-14") { forFolder(base).child(base, Kinds.folderName(kind)) }
    }

    override fun label(folderUri: String) = forFolder(folderUri).label(folderUri)

    /** A subfolder of [folder], for a torrent with several files. */
    fun child(folder: String, name: String): String = guard("E-14") { forFolder(folder).child(folder, name) }

    /** A file the person picked, for reading. */
    fun openInput(uri: android.net.Uri): java.io.InputStream = context.contentResolver.openInputStream(uri) ?: throw FileNotFoundException()

    fun hasFiles(folder: String): Boolean = guard("E-14") { forFolder(folder).children(folder).isNotEmpty() }

    /** A private folder for the pieces of a stream download. */
    fun streamDir(downloadId: Long): File = File(workRoot, downloadId.toString()).also { it.mkdirs() }

    /** Deletes the piece folders of downloads not in [keep]. Returns the bytes freed. */
    fun cleanLeftovers(keep: Set<Long>): Long = workRoot.listFiles().orEmpty()
        .filter { it.name.toLongOrNull() !in keep }
        .sumOf { d -> d.walkBottomUp().filter { it.isFile }.sumOf { it.length() }.also { d.deleteRecursively() } }

    private class FdWork(override val uri: String, private val pfd: ParcelFileDescriptor) : WorkFile {
        private val out: FileChannel = FileOutputStream(pfd.fileDescriptor).channel
        private val inp: FileChannel = FileInputStream(pfd.fileDescriptor).channel

        override fun writeAt(position: Long, buffer: ByteArray, count: Int) = guard("E-40") {
            val b = ByteBuffer.wrap(buffer, 0, count)
            var p = position
            while (b.hasRemaining()) p += out.write(b, p)
        }
        override fun flush() = guard { out.force(false) }
        override fun length() = guard("E-40") { out.size() }
        override fun setLength(bytes: Long) {
            guard("E-40") {
                val now = out.size()
                if (bytes < now) out.truncate(bytes) else if (bytes > now) out.write(ByteBuffer.wrap(ByteArray(1)), bytes - 1)
            }
        }
        override fun readAt(position: Long, buffer: ByteArray) = guard("E-40") { inp.read(ByteBuffer.wrap(buffer), position) }
        override fun close() = pfd.close()

        /** Takes the space now so a full disk shows before the first byte (R-FILE-3); sparse where that is unsupported. */
        fun reserve(size: Long) {
            try {
                Os.posix_fallocate(pfd.fileDescriptor, 0, size)
                if (length() < size) setLength(size)
            } catch (e: ErrnoException) {
                if (e.errno == OsConstants.ENOSPC || e.errno == OsConstants.EDQUOT) throw mapIo(e)
                setLength(size)
            } catch (e: Exception) {
                setLength(size)
            }
        }
    }

    private companion object {
        const val OCTET = "application/octet-stream"
        const val DEFAULT_BASE = "media:Download/Trawl"
        const val FAT_LIMIT = (4L shl 30) - 1
    }
}
