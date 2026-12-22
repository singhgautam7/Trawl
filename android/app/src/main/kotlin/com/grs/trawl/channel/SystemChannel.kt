package com.grs.trawl.channel

import android.Manifest
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.grs.trawl.Core
import com.grs.trawl.Graph
import com.grs.trawl.MainActivity
import com.grs.trawl.data.EventLog
import com.grs.trawl.data.EventLogDao
import com.grs.trawl.data.State
import com.grs.trawl.system.tile.Pins
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext

/** Settings pages, pickers, the clipboard and totals. */
class SystemChannel(private val context: Context, private val core: suspend () -> Core) : SystemApi {
    private suspend fun <T> io(block: suspend (Core) -> T): T = withContext(Dispatchers.IO) { block(core()) }

    override suspend fun state(): SystemState = io { systemState(context, it) }

    override suspend fun requestNotifications(): Boolean {
        if (Build.VERSION.SDK_INT >= 33) MainActivity.active?.request(Manifest.permission.POST_NOTIFICATIONS)
        Graph.events.systemChanged()
        return notificationsOn(context)
    }

    override fun openSettings(page: String) {
        val own = Uri.parse("package:${context.packageName}")
        val app = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, own)
        val intent = when (page) {
            "battery" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            "exactAlarm" -> if (Build.VERSION.SDK_INT >= 31) Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, own) else app
            "overlay" -> Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, own)
            "usageAccess" -> Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
            "notifications", "notificationSounds" ->
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            "network" -> Intent(Settings.ACTION_WIRELESS_SETTINGS)
            "storage" -> Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS)
            else -> app
        }
        if (!start(intent)) start(app)
    }

    private fun start(intent: Intent) = runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess

    override suspend fun pickFolder(): FolderPick? {
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(flags or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        val uri = MainActivity.active?.ask(intent)?.data ?: return null
        return io { c ->
            try {
                context.contentResolver.takePersistableUriPermission(uri, flags)
                c.files.checkRoom(uri.toString(), 0)
                FolderPick(uri.toString(), c.files.label(uri.toString()), c.files.freeBytes(uri.toString()))
            } catch (e: Exception) {
                FolderPick("", "", 0) // Android refuses the folder.
            }
        }
    }

    override suspend fun pickTextFile(): String? {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
        val uri = MainActivity.active?.ask(intent)?.data ?: return null
        return io {
            runCatching {
                context.contentResolver.openInputStream(uri)?.bufferedReader()?.use { r ->
                    val buffer = CharArray(MAX_TEXT)
                    var n = 0
                    while (n < MAX_TEXT) n += r.read(buffer, n, MAX_TEXT - n).takeIf { it > 0 } ?: break
                    String(buffer, 0, n)
                }
            }.getOrNull()
        }
    }

    override suspend fun saveTextFile(name: String, text: String): Boolean {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("text/plain").putExtra(Intent.EXTRA_TITLE, name)
        val uri = MainActivity.active?.ask(intent)?.data ?: return false
        return io {
            runCatching { context.contentResolver.openOutputStream(uri, "wt")!!.use { it.write(text.toByteArray()) } }.isSuccess
        }
    }

    /** Only ever called from a tap, on the main thread. */
    override suspend fun readClipboard(): String? =
        context.getSystemService(ClipboardManager::class.java).primaryClip?.getItemAt(0)?.coerceToText(context)?.toString()

    override suspend fun storageUse(): List<KindBytes> = io { c ->
        c.engine.snapshot().filter { it.state == State.COMPLETED }.groupBy { Rows.kind(it.kind) }
            .map { (kind, l) -> KindBytes(kind, l.sumOf { it.totalSize.coerceAtLeast(0) }, l.size.toLong()) }
    }

    override suspend fun clearWorkFiles(): Unit = io { c ->
        c.files.cleanLeftovers(c.engine.snapshot().filter { it.state != State.COMPLETED }.map { it.id }.toSet())
    }

    override suspend fun stats(days: Long): Stats = io { c ->
        val span = days.toInt().coerceIn(1, 3660)
        val from = LocalDate.now().toEpochDay().toInt() - span + 1
        val rows = c.db.stats().since(from).first()
        val bytes = rows.sumOf { it.bytes }
        val ms = rows.sumOf { it.activeMs }
        val perDay = LongArray(span)
        for (r in rows) if (r.day - from in perDay.indices) perDay[r.day - from] += r.bytes
        Stats(
            bytes = bytes, files = rows.sumOf { it.files }.toLong(), failed = rows.sumOf { it.failed }.toLong(),
            avgSpeed = if (ms > 0) bytes * 1000 / ms else 0, days = perDay.toList(),
            byKind = rows.groupBy { Rows.kind(it.kind) }.map { (k, l) -> KindBytes(k, l.sumOf { it.bytes }, l.sumOf { it.files }.toLong()) },
            topHosts = rows.groupBy { it.host }.map { (h, l) -> HostBytes(h, l.sumOf { it.bytes }) }
                .filter { it.host.isNotEmpty() && it.bytes > 0 }.sortedByDescending { it.bytes }.take(TOP_HOSTS),
        )
    }

    /** The log as text, newest kept. Links went in without queries or passwords; nothing else needs removing. */
    override suspend fun shareLog(): CommandResult {
        val text = io { c -> logText(c.db.events().latest(EventLogDao.LOG_LIMIT)) }
        if (text.isEmpty()) return CommandResult(ok = false)
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        return CommandResult(ok = start(Intent.createChooser(send, null)))
    }

    override fun openUrl(url: String) {
        start(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }

    override fun addTile(tile: String) = Pins.addTile(context, tile)
    override fun pinShortcut(shortcut: String) = Pins.pinShortcut(context, shortcut)

    override suspend fun takeLaunchAction(): LaunchAction? = Graph.takeLaunchAction()

    private companion object {
        const val MAX_TEXT = 1 shl 20
        /** An intent carries under 1 MiB, two bytes a character. */
        const val SHARE_CHARS = 100_000

        fun logText(newestFirst: List<EventLog>) = newestFirst.asReversed()
            .joinToString("\n") { "${Instant.ofEpochMilli(it.at)} #${it.downloadId} ${it.kind} ${it.text}" }.takeLast(SHARE_CHARS)
        const val TOP_HOSTS = 10
    }
}
