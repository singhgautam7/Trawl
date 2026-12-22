package com.grs.trawl.system

import android.content.Context
import android.content.Intent
import com.grs.trawl.MainActivity
import com.grs.trawl.channel.LaunchAction
import com.grs.trawl.channel.Links

/** What an intent asks the app to show. Magnet and torrent links are not claimed (D7). */
object Incoming {
    private const val KIND = "trawl.kind"
    private const val TEXT = "trawl.text"
    private const val ID = "trawl.id"
    private val OWN = setOf("add", "addMany", "browser", "download", "downloads", "queue", "fix", "pasteLink", "newTab", "incognito")

    fun parse(action: String?, sharedText: String?, data: String?): LaunchAction? = when (action) {
        Intent.ACTION_SEND -> sharedText?.trim()?.takeIf { it.isNotEmpty() }?.let { text ->
            val links = Links.parse(text)
            if (links.size > 1) LaunchAction("addMany", links.joinToString("\n")) else LaunchAction("add", links.firstOrNull() ?: text)
        }
        Intent.ACTION_VIEW -> data?.takeIf { it.startsWith("http://", true) || it.startsWith("https://", true) }?.let { LaunchAction("add", it) }
        else -> null
    }

    fun read(intent: Intent): LaunchAction? {
        val own = intent.getStringExtra(KIND)
        if (own != null) {
            val id = intent.getLongExtra(ID, -1).takeIf { it >= 0 }
            return if (own in OWN) LaunchAction(own, intent.getStringExtra(TEXT), id) else null
        }
        return parse(intent.action, intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(), intent.dataString)
    }

    /** Opens the app on a screen: notification taps, and later tiles, shortcuts and widgets. */
    fun open(context: Context, kind: String, id: Long? = null, text: String? = null): Intent =
        Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            // The data makes each PendingIntent its own.
            .setData(android.net.Uri.parse("trawl://open/$kind/${id ?: 0}"))
            .putExtra(KIND, kind).putExtra(TEXT, text).putExtra(ID, id ?: -1L)
}
