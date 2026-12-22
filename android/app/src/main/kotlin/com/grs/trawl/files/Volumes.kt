package com.grs.trawl.files

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import java.io.File
import java.io.IOException

/**
 * One kind of place files can live. Folders and files are named by strings: `media:Download/Trawl/Videos`,
 * a SAF tree or document URI, or a plain path. Failures are plain exceptions; [DiskFileStore] turns them into errors.
 */
interface Volume {
    /** False when the folder is gone or no longer allowed. */
    fun reachable(folder: String): Boolean
    /** A subfolder, made if missing. Safe against two callers at once. */
    fun child(folder: String, name: String): String
    /** File name in lower case to its URI. Includes unfinished entries. Empty when the folder has no files yet. */
    fun children(folder: String): Map<String, String>
    /** New empty file. [pending] files stay out of gallery apps until [publish]. */
    fun create(folder: String, name: String, mime: String, pending: Boolean): String
    fun open(uri: String, mode: String = "rw"): ParcelFileDescriptor
    fun exists(uri: String): Boolean
    fun delete(uri: String): Boolean
    fun name(uri: String): String?
    fun size(uri: String): Long
    /** The new URI, or null when the provider cannot rename. */
    fun rename(uri: String, name: String): String?
    fun publish(uri: String, mime: String)
    /** Asks gallery and music apps to skip the folder, where the place allows it. */
    fun hide(folder: String)
    /** Bytes free for the folder, or Long.MAX_VALUE when it cannot be told. */
    fun free(folder: String): Long
    /** The folder as a file path when there is one, to look up its file system. */
    fun path(folder: String): String?
    fun label(folder: String): String
}

/** Plain files. Serves `file://` paths, and with a [root] it also stands in for MediaStore (`media:` folders) in tests. */
class FileVolume(private val root: File? = null, private val freeBytes: (File) -> Long = { it.usableSpace }) : Volume {
    private fun dir(folder: String) = when {
        folder.startsWith("media:") -> File(root ?: error("No media root"), folder.removePrefix("media:"))
        else -> File(folder.removePrefix("file://"))
    }
    private fun file(uri: String) = File(uri.removePrefix("file://"))
    private fun uri(f: File) = "file://" + f.path

    override fun reachable(folder: String) = dir(folder).let { it.isDirectory || it.mkdirs() }
    override fun child(folder: String, name: String) = folder.trimEnd('/') + "/" + name
    override fun children(folder: String) = dir(folder).listFiles().orEmpty().associate { it.name.lowercase() to uri(it) }
    override fun create(folder: String, name: String, mime: String, pending: Boolean): String {
        val d = dir(folder)
        if (!d.isDirectory && !d.mkdirs()) throw IOException("No folder")
        // Like MediaStore and SAF, a taken name gets a number instead of failing.
        val f = File(d, Names.freeName(name) { File(d, it).exists() })
        if (!f.createNewFile()) throw IOException("Exists")
        return uri(f)
    }
    override fun open(uri: String, mode: String): ParcelFileDescriptor = ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.parseMode(mode))
    override fun exists(uri: String) = file(uri).exists()
    override fun delete(uri: String) = file(uri).delete()
    override fun name(uri: String) = file(uri).takeIf { it.exists() }?.name
    override fun size(uri: String) = file(uri).length()
    override fun rename(uri: String, name: String): String? {
        val f = file(uri)
        val to = File(f.parentFile, name)
        return if (f.renameTo(to)) uri(to) else null
    }
    override fun publish(uri: String, mime: String) = Unit
    override fun hide(folder: String) { File(dir(folder), ".nomedia").createNewFile() }
    override fun free(folder: String) = freeBytes(dir(folder).let { if (it.exists()) it else it.parentFile ?: it })
    override fun path(folder: String) = dir(folder).path
    override fun label(folder: String) = folder.removePrefix("media:").removePrefix("file://")
}

/** `Download/Trawl/...` through MediaStore: no permission, and unfinished files carry IS_PENDING. */
class MediaVolume(private val context: Context) : Volume {
    private val resolver get() = context.contentResolver
    private val table: Uri = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    private fun rel(folder: String) = folder.removePrefix("media:").trim('/') + "/"
    private fun pendingToo() = Bundle().apply { putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE) }

    override fun reachable(folder: String) = true
    override fun child(folder: String, name: String) = folder.trimEnd('/') + "/" + name
    override fun children(folder: String): Map<String, String> {
        val out = HashMap<String, String>()
        val args = pendingToo().apply {
            putString(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION, "${MediaStore.MediaColumns.RELATIVE_PATH} = ?")
            putStringArray(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf(rel(folder)))
        }
        resolver.query(table, arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME), args, null)?.use {
            while (it.moveToNext()) out[it.getString(1).lowercase()] = ContentUris.withAppendedId(table, it.getLong(0)).toString()
        }
        return out
    }
    override fun create(folder: String, name: String, mime: String, pending: Boolean): String {
        val v = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, rel(folder))
            if (pending) {
                put(MediaStore.MediaColumns.IS_PENDING, 1)
                // Android deletes pending entries after a week unless told otherwise.
                put(MediaStore.MediaColumns.DATE_EXPIRES, System.currentTimeMillis() / 1000 + 365L * 24 * 3600)
            }
        }
        return (resolver.insert(table, v) ?: throw IOException("Insert refused")).toString()
    }
    override fun open(uri: String, mode: String) = resolver.openFileDescriptor(Uri.parse(uri), mode) ?: throw IOException("No descriptor")
    override fun exists(uri: String) = query(uri, MediaStore.MediaColumns._ID) { true } == true
    override fun delete(uri: String) = resolver.delete(Uri.parse(uri), null, null) > 0
    override fun name(uri: String) = query(uri, MediaStore.MediaColumns.DISPLAY_NAME) { it.getString(0) }
    override fun size(uri: String) = query(uri, MediaStore.MediaColumns.SIZE) { it.getLong(0) } ?: -1
    override fun rename(uri: String, name: String): String? {
        val v = ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, name) }
        return if (resolver.update(Uri.parse(uri), v, null) > 0) uri else null
    }
    override fun publish(uri: String, mime: String) {
        val v = ContentValues().apply {
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.IS_PENDING, 0)
            putNull(MediaStore.MediaColumns.DATE_EXPIRES)
        }
        resolver.update(Uri.parse(uri), v, null)
    }
    override fun hide(folder: String) = Unit // MediaStore refuses a .nomedia file; the hide setting only applies to other places
    override fun free(folder: String): Long = runCatching {
        context.getSystemService(StorageManager::class.java).getAllocatableBytes(StorageManager.UUID_DEFAULT)
    }.getOrElse { runCatching { StatFs(Environment.getExternalStorageDirectory().path).availableBytes }.getOrDefault(Long.MAX_VALUE) }
    override fun path(folder: String): String? = null
    override fun label(folder: String) = folder.removePrefix("media:").trim('/')

    private fun <T> query(uri: String, column: String, read: (android.database.Cursor) -> T): T? =
        resolver.query(Uri.parse(uri), arrayOf(column), pendingToo(), null)?.use { if (it.moveToFirst()) read(it) else null }
}

/** A folder the person picked (a tree URI), or a folder inside it (a document URI in that tree). */
class SafVolume(private val context: Context) : Volume {
    private val resolver get() = context.contentResolver
    private val lock = Any()

    private fun isDoc(u: Uri) = u.pathSegments.size == 4
    private fun doc(folder: String): Uri = Uri.parse(folder).let {
        if (isDoc(it)) it else DocumentsContract.buildDocumentUriUsingTree(it, DocumentsContract.getTreeDocumentId(it))
    }
    private fun docId(folder: String) = DocumentsContract.getDocumentId(doc(folder))

    override fun reachable(folder: String) = runCatching { query(doc(folder).toString(), DocumentsContract.Document.COLUMN_DOCUMENT_ID) { true } == true }.getOrDefault(false)
    override fun children(folder: String): Map<String, String> {
        val tree = Uri.parse(folder)
        val out = HashMap<String, String>()
        val kids = DocumentsContract.buildChildDocumentsUriUsingTree(tree, docId(folder))
        val cols = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        resolver.query(kids, cols, null, null, null)?.use {
            while (it.moveToNext()) out[it.getString(1).lowercase()] = DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0)).toString()
        } ?: throw IOException("No listing")
        return out
    }
    override fun child(folder: String, name: String): String = synchronized(lock) {
        children(folder)[name.lowercase()]?.let { return it }
        DocumentsContract.createDocument(resolver, doc(folder), DocumentsContract.Document.MIME_TYPE_DIR, name)?.toString()
            ?: throw IOException("Folder refused")
    }
    override fun create(folder: String, name: String, mime: String, pending: Boolean) =
        (DocumentsContract.createDocument(resolver, doc(folder), mime, name) ?: throw IOException("Create refused")).toString()
    override fun open(uri: String, mode: String) = resolver.openFileDescriptor(Uri.parse(uri), mode) ?: throw IOException("No descriptor")
    override fun exists(uri: String) = runCatching { query(uri, DocumentsContract.Document.COLUMN_DOCUMENT_ID) { true } == true }.getOrDefault(false)
    override fun delete(uri: String) = DocumentsContract.deleteDocument(resolver, Uri.parse(uri))
    override fun name(uri: String) = query(uri, DocumentsContract.Document.COLUMN_DISPLAY_NAME) { it.getString(0) }
    override fun size(uri: String) = query(uri, DocumentsContract.Document.COLUMN_SIZE) { it.getLong(0) } ?: -1
    override fun rename(uri: String, name: String) = DocumentsContract.renameDocument(resolver, Uri.parse(uri), name)?.toString()
    override fun publish(uri: String, mime: String) = Unit
    override fun hide(folder: String) {
        if (".nomedia" !in children(folder)) create(folder, ".nomedia", "application/octet-stream", false)
    }
    override fun free(folder: String) = path(folder)?.let { runCatching { StatFs(it).availableBytes }.getOrNull() } ?: Long.MAX_VALUE
    override fun path(folder: String): String? {
        val (vol, rel) = docId(folder).split(':', limit = 2).let { it[0] to it.getOrElse(1) { "" } }
        val base = if (vol == "primary") Environment.getExternalStorageDirectory().path else "/storage/$vol"
        return "$base/$rel"
    }
    override fun label(folder: String) = docId(folder).substringAfter(':').ifEmpty { "Storage" }

    private fun <T> query(uri: String, column: String, read: (android.database.Cursor) -> T): T? =
        resolver.query(Uri.parse(uri), arrayOf(column), null, null, null)?.use { if (it.moveToFirst()) read(it) else null }
}

/** The Files app's id for a `media:` folder, or null for any other kind of folder. */
internal fun mediaDocumentId(folder: String): String? =
    if (folder.startsWith("media:")) "primary:" + folder.removePrefix("media:").trim('/') else null

/** Finds a file system type in the text of `/proc/mounts`. */
internal object Mounts {
    fun typeOf(path: String, mounts: String): String? = mounts.lineSequence()
        .map { it.split(' ') }
        .filter { it.size >= 3 && (path == it[1] || path.startsWith(it[1].trimEnd('/') + "/")) }
        .sortedBy { it[1].length }.lastOrNull()?.get(2) // a later mount on the same path covers the earlier one

    /** FAT cannot hold a file of 4 GiB or more. exFAT can. */
    fun isFat(path: String?, mounts: String) = path != null && typeOf(path, mounts) in setOf("vfat", "msdos")
}
