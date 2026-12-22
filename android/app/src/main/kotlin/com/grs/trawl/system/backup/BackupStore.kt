package com.grs.trawl.system.backup

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Base64
import androidx.documentfile.provider.DocumentFile
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.grs.trawl.BuildConfig
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.data.Vault
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlinx.serialization.Serializable

fun backupFor(context: Context, core: Core): Backup {
    val app = context.applicationContext
    return Backup(
        core.db, core.settings, core.engine, BuildConfig.VERSION_NAME,
        isFile = { uri, name -> app.contentResolver.displayName(Uri.parse(uri)) == name },
        canUseFolder = { uri -> app.contentResolver.persistedUriPermissions.any { it.isWritePermission && it.uri.toString() == uri } },
    )
}

/** Null when the file can't be read. */
fun ContentResolver.displayName(uri: Uri): String? = runCatching {
    val column = if (uri.authority == MediaStore.AUTHORITY) MediaStore.MediaColumns.DISPLAY_NAME else OpenableColumns.DISPLAY_NAME
    query(uri, arrayOf(column), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
}.getOrNull()

/** The last backup made, as the Backup page shows it. */
@Serializable
class Made(val fileName: String, val bytes: Long, val manifest: Manifest)

/** What a backup remembers between runs: the last one, and what the weekly one needs that Kotlin can't ask for then. */
class BackupPrefs(context: Context, private val vault: Vault = Vault()) {
    private val prefs = context.getSharedPreferences("backup", Context.MODE_PRIVATE)

    var last: Made?
        get() = prefs.getString("last", null)?.let { runCatching { BackupFile.json.decodeFromString(Made.serializer(), it) }.getOrNull() }
        set(v) = prefs.edit().putString("last", v?.let { BackupFile.json.encodeToString(Made.serializer(), it) }).apply()

    /** Flutter's settings as they were at the last manual backup. */
    var ui: Map<String, Any?>
        get() = prefs.getString("ui", null)?.let { text ->
            runCatching { org.json.JSONObject(text).let { o -> o.keys().asSequence().associateWith { k -> plain(o.get(k)) } } }.getOrNull()
        }.orEmpty()
        set(v) = prefs.edit().putString("ui", org.json.JSONObject(v).toString()).apply()

    /** Sealed with a Keystore key, so that the weekly backup can be protected like the ones made by hand. */
    var password: String?
        get() = prefs.getString("password", null)?.let { runCatching { vault.open(Base64.decode(it, Base64.NO_WRAP)) }.getOrNull() }
        set(v) = prefs.edit().putString("password", v?.let { Base64.encodeToString(vault.seal(it), Base64.NO_WRAP) }).apply()

    private fun plain(v: Any): Any = if (v is org.json.JSONArray) List(v.length()) { v.get(it) } else v
}

/** The weekly backup (`bk.auto`). */
object AutoBackup {
    private const val WORK = "backup"
    private const val PREFIX = "trawl-auto-"
    private val STAMP = DateTimeFormatter.ofPattern("yyyy-MM-dd-HHmmss", Locale.ROOT)

    fun arm(context: Context, core: Core) {
        val work = WorkManager.getInstance(context)
        if (core.settings.bool("bk.auto") && core.settings.string("bk.autoFolder").isNotEmpty()) {
            work.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, PeriodicWorkRequestBuilder<BackupWorker>(7, TimeUnit.DAYS).build())
        } else {
            work.cancelUniqueWork(WORK)
        }
    }

    /**
     * One backup into the chosen folder, then only the newest `bk.keep` of them stay. False when nothing was
     * written: it is off, the folder is gone, or it should be protected and no password has been given yet.
     */
    suspend fun run(context: Context, core: Core, prefs: BackupPrefs = BackupPrefs(context)): Boolean {
        val s = core.settings
        if (!s.bool("bk.auto")) return false
        val uri = s.string("bk.autoFolder").ifEmpty { return false }
        val password = if (s.bool("bk.encrypt")) prefs.password ?: return false else null
        val folder = DocumentFile.fromTreeUri(context, Uri.parse(uri))?.takeIf { it.canWrite() } ?: return false
        val (bytes, manifest) = backupFor(context, core).create(s.list("bk.include"), password, prefs.ui)
        val name = PREFIX + STAMP.format(Instant.ofEpochMilli(manifest.createdAt).atZone(ZoneId.systemDefault())) + ".zip"
        val file = folder.createFile("application/zip", name) ?: return false
        val written = runCatching { context.contentResolver.openOutputStream(file.uri, "wt")!!.use { it.write(bytes) } }.isSuccess
        if (!written) {
            file.delete()
            return false
        }
        prefs.last = Made(file.name ?: name, bytes.size.toLong(), manifest)
        folder.listFiles().filter { it.name?.startsWith(PREFIX) == true }.sortedByDescending { it.name }
            .drop(s.int("bk.keep")).forEach { it.delete() }
        return true
    }
}

class BackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    // A failure waits for next week's run rather than retrying.
    override suspend fun doWork(): Result =
        if (runCatching { AutoBackup.run(applicationContext, Graph.core()) }.getOrDefault(false)) Result.success() else Result.failure()
}
