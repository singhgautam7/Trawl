package com.grs.trawl.channel

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.grs.trawl.Core
import com.grs.trawl.MainActivity
import com.grs.trawl.engine.AddRequest
import com.grs.trawl.system.backup.BackupError
import com.grs.trawl.system.backup.BackupFile
import com.grs.trawl.system.backup.BackupPrefs
import com.grs.trawl.system.backup.E_NOT_BACKUP
import com.grs.trawl.system.backup.E_NO_LINKS
import com.grs.trawl.system.backup.Made
import com.grs.trawl.system.backup.Manifest
import com.grs.trawl.system.backup.Section
import com.grs.trawl.system.backup.backupFor
import com.grs.trawl.system.backup.displayName
import java.io.File
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class BackupApiImpl(
    private val context: Context,
    private val core: suspend () -> Core,
    /** Site settings are cached by a running browser. */
    private val restored: suspend () -> Unit,
    private val ask: suspend (Intent) -> Uri? = { MainActivity.active?.ask(it)?.data },
) : BackupApi {
    private val prefs by lazy { BackupPrefs(context) }

    /** A copy of the file picked for a restore, kept until it has been restored or another is picked. */
    private val picked get() = File(context.cacheDir, "restore.zip")
    private var pickedName = ""

    override suspend fun export(sections: List<String>, password: String?, uiSettings: Map<String, Any?>): BackupResult {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/zip").putExtra(Intent.EXTRA_TITLE, "trawl-backup-${LocalDate.now()}.zip")
        val uri = ask(intent) ?: return BackupResult(ok = false)
        return attempt {
            val c = core()
            val (bytes, manifest) = backupFor(context, c).create(sections, password, uiSettings)
            // The system made an empty file when the person chose the name.
            context.contentResolver.openOutputStream(uri, "wt")!!.use { it.write(bytes) }
            val made = Made(context.contentResolver.displayName(uri) ?: "Backup", bytes.size.toLong(), manifest)
            prefs.last = made
            prefs.ui = uiSettings
            prefs.password = password?.takeIf { it.isNotEmpty() }
            BackupResult(ok = true, info = made.info())
        }
    }

    override suspend fun pickAndPreview(password: String?): BackupResult {
        // With a password it is the second look at the file already picked.
        if (password == null || !withContext(Dispatchers.IO) { picked.exists() }) {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            val uri = ask(intent) ?: return BackupResult(ok = false)
            val copied = attempt {
                picked.delete()
                pickedName = context.contentResolver.displayName(uri) ?: "Backup"
                val bytes = context.contentResolver.openInputStream(uri)!!.use { BackupFile.capped(it, BackupFile.MAX_FILE) }
                picked.writeBytes(bytes)
                BackupResult(ok = true)
            }
            if (!copied.ok) return copied
        }
        return attempt {
            val manifest = if (password == null) BackupFile.manifest(picked) else BackupFile.data(picked, password).first
            BackupResult(ok = true, info = Made(pickedName, picked.length(), manifest).info())
        }
    }

    override suspend fun restore(sections: List<String>, replace: Boolean, password: String?): BackupResult = attempt {
        if (!picked.exists()) throw BackupError(E_NOT_BACKUP)
        val c = core()
        val backup = backupFor(context, c)
        val (manifest, text) = BackupFile.data(picked, password)
        // Sign-ins only ever come out of a protected file.
        val chosen = if (manifest.kdf == null) sections - Section.SIGNINS else sections
        val ui = backup.restore(backup.parse(text), chosen, replace)
        picked.delete()
        restored()
        BackupResult(ok = true, uiSettings = ui)
    }

    override suspend fun lastBackup(): BackupInfo? = withContext(Dispatchers.IO) { prefs.last?.info() }

    /** Links from a text file, added paused: nothing is fetched until the person starts them. */
    override suspend fun importFromOtherApp(): CommandResult {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
        val uri = ask(intent) ?: return CommandResult(ok = false)
        return withContext(Dispatchers.IO) {
            val text = runCatching {
                context.contentResolver.openInputStream(uri)!!.use { String(BackupFile.capped(it, MAX_TEXT)) }
            }.getOrNull() ?: return@withContext CommandResult(ok = false, errorId = E_NO_LINKS)
            val links = LINK.findAll(text).map { it.value }.distinct().take(MAX_LINKS).toList()
            if (links.isEmpty()) return@withContext CommandResult(ok = false, errorId = E_NO_LINKS)
            val engine = core().engine
            val have = engine.snapshot().mapTo(HashSet()) { it.url }
            for (url in links) if (url !in have) engine.add(AddRequest(url, autoStart = false))
            CommandResult(ok = true)
        }
    }

    private suspend fun attempt(block: suspend () -> BackupResult): BackupResult = withContext(Dispatchers.IO) {
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: BackupError) {
            BackupResult(ok = false, errorId = e.id)
        } catch (e: Exception) {
            BackupResult(ok = false, errorId = "E-60")
        }
    }

    private fun Made.info() = BackupInfo(
        fileName, bytes, manifest.createdAt, manifest.appVersion, manifest.schema.toLong(),
        manifest.counts.mapValues { it.value.toLong() }, manifest.kdf != null,
    )

    private companion object {
        const val MAX_TEXT = 1 shl 20
        const val MAX_LINKS = 1000
        val LINK = Regex("""(?i)\bhttps?://[^\s"'<>]+""")
    }
}
