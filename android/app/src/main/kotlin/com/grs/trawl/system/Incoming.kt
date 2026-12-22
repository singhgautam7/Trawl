package com.grs.trawl.system

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import com.grs.trawl.MainActivity
import com.grs.trawl.channel.LaunchAction
import com.grs.trawl.channel.Links
import com.grs.trawl.engine.Settings

/** What an intent asks the app to show. Magnet links and torrent files become `torrent` (D20). */
object Incoming {
    private const val KIND = "trawl.kind"
    private const val TEXT = "trawl.text"
    private const val ID = "trawl.id"
    private val OWN = setOf("add", "addMany", "browser", "download", "downloads", "queue", "fix", "pasteLink", "newTab", "incognito", "torrent")

    const val TORRENT_MIME = "application/x-bittorrent"
    private const val FILES = ".FileLinks"
    private const val PAGES = ".PageLinks"

    /** `au.handleLinks` and `au.handleBrowser`: whether Trawl is offered for file links and for web pages. */
    fun claimLinks(context: Context, settings: Settings) {
        for ((alias, key) in listOf(FILES to "au.handleLinks", PAGES to "au.handleBrowser")) {
            context.packageManager.setComponentEnabledSetting(
                ComponentName(context.packageName, "com.grs.trawl$alias"),
                if (settings.bool(key)) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    private val MAGNET = Regex("magnet:\\?\\S+", RegexOption.IGNORE_CASE)

    private fun torrent(text: String) = LaunchAction("torrent", text)

    /** A web or content address that names a torrent file, by its type or its ending. */
    private fun isTorrentFile(uri: String, mime: String?) =
        (mime == TORRENT_MIME || uri.substringBefore('?').substringBefore('#').endsWith(".torrent", true)) &&
            (uri.startsWith("content:") || uri.startsWith("http://", true) || uri.startsWith("https://", true))

    fun parse(
        action: String?, sharedText: String?, data: String?, mime: String? = null, stream: String? = null,
        /** Came in through the [PAGES] alias: a web page to browse, not a file to add. */
        page: Boolean = false,
    ): LaunchAction? = when (action) {
        Intent.ACTION_SEND -> if (stream != null && isTorrentFile(stream, mime)) torrent(stream)
        else sharedText?.trim()?.takeIf { it.isNotEmpty() }?.let { text ->
            MAGNET.find(text)?.let { return torrent(it.value) }
            val links = Links.parse(text)
            if (links.size > 1) LaunchAction("addMany", links.joinToString("\n")) else LaunchAction("add", links.firstOrNull() ?: text)
        }
        Intent.ACTION_VIEW -> data?.let {
            when {
                it.startsWith("magnet:", true) || isTorrentFile(it, mime) -> torrent(it)
                it.startsWith("http://", true) || it.startsWith("https://", true) -> LaunchAction(if (page) "browser" else "add", it)
                else -> null
            }
        }
        else -> null
    }

    fun read(intent: Intent): LaunchAction? {
        val own = intent.getStringExtra(KIND)
        if (own != null) {
            val id = intent.getLongExtra(ID, -1).takeIf { it >= 0 }
            return if (own in OWN) LaunchAction(own, intent.getStringExtra(TEXT), id) else null
        }
        @Suppress("DEPRECATION")
        val stream = intent.getParcelableExtra<android.net.Uri>(Intent.EXTRA_STREAM)?.toString()
        return parse(
            intent.action, intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(), intent.dataString, intent.type, stream,
            intent.component?.className?.endsWith(PAGES) == true,
        )
    }

    /** Opens the app on a screen: notification taps, and later tiles, shortcuts and widgets. */
    fun open(context: Context, kind: String, id: Long? = null, text: String? = null): Intent =
        Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            // The data makes each PendingIntent its own.
            .setData(android.net.Uri.parse("trawl://open/$kind/${id ?: 0}"))
            .putExtra(KIND, kind).putExtra(TEXT, text).putExtra(ID, id ?: -1L)
}
