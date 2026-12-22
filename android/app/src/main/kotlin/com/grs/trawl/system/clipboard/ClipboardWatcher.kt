package com.grs.trawl.system.clipboard

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.view.ViewTreeObserver
import com.grs.trawl.Graph
import com.grs.trawl.R
import com.grs.trawl.channel.LaunchAction
import com.grs.trawl.channel.Links
import com.grs.trawl.engine.Settings
import com.grs.trawl.files.Names
import com.grs.trawl.system.Incoming
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * `au.clip.enabled`: when Trawl comes to the front, looks at the clipboard once and offers what is new there.
 * This is the only read without a tap. What was copied is never logged or kept: only the time of the last
 * clip looked at, so the same one is not offered twice.
 */
object ClipboardWatcher {
    private const val SEEN = "trawl.clipSeen"
    private val PAGES = setOf("htm", "html", "xhtml", "php", "asp", "aspx", "jsp")

    /** The links worth offering: files only, unless every address is wanted, and never an ignored extension. */
    fun offers(text: String, allUrls: Boolean, exclude: String): List<String> {
        val ignored = exclude.split(',').map { it.trim().removePrefix(".").lowercase() }.toSet()
        return Links.parse(text).filter { link ->
            val ext = Names.extension(Uri.parse(link).lastPathSegment.orEmpty())
            if (ext.isNotEmpty() && ext in ignored) false else allUrls || ext.isNotEmpty() && ext !in PAGES
        }
    }

    /** Android gives the clipboard to the window in focus only, so this waits for that. */
    fun cameToFront(activity: Activity) {
        // Opened by a share or a shortcut: that is what the person wants now.
        val intent = activity.intent
        if (Incoming.read(intent) != null && !intent.getBooleanExtra(SEEN, false)) {
            intent.putExtra(SEEN, true)
            return
        }
        val view = activity.window.decorView
        if (view.hasWindowFocus()) return check(activity)
        view.viewTreeObserver.addOnWindowFocusChangeListener(object : ViewTreeObserver.OnWindowFocusChangeListener {
            override fun onWindowFocusChanged(focused: Boolean) {
                if (!focused) return
                view.viewTreeObserver.removeOnWindowFocusChangeListener(this)
                check(activity)
            }
        })
    }

    private fun check(activity: Activity) {
        Graph.scope.launch(Dispatchers.Main) {
            val s = Graph.core().settings
            if (!s.bool("au.clip.enabled")) return@launch
            val clipboard = activity.getSystemService(ClipboardManager::class.java)
            // The description says whether it is new text without reading it.
            val about = clipboard.primaryClipDescription ?: return@launch
            if (!about.hasMimeType("text/*") && !about.hasMimeType(ClipDescription.MIMETYPE_TEXT_URILIST)) return@launch
            val prefs = activity.getSharedPreferences("clipboard", Context.MODE_PRIVATE)
            if (about.timestamp == prefs.getLong("seen", -1)) return@launch
            val item = clipboard.primaryClip?.getItemAt(0) ?: return@launch
            prefs.edit().putLong("seen", about.timestamp).apply()
            val links = offers((item.text ?: item.uri)?.toString().orEmpty(), s.bool("au.clip.allUrls"), s.string("au.clip.exclude"))
            if (links.isEmpty()) return@launch
            Graph.deliver(
                if (links.size == 1) LaunchAction("add", links[0]) else LaunchAction("addMany", links.joinToString("\n")),
            )
        }
    }
}

/** `au.clip.persistent`: a silent notification whose Paste button opens the app, which reads the clipboard then. */
object PasteNotice {
    private const val CHANNEL = "paste"

    fun sync(context: Context, s: Settings) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!s.bool("au.clip.persistent")) return manager.cancel(CHANNEL, 0)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Paste link", NotificationManager.IMPORTANCE_LOW))
        val paste = PendingIntent.getActivity(
            context, 0, Incoming.open(context, "pasteLink"), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        manager.notify(
            CHANNEL, 0,
            Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_trawl)
                .setContentTitle("Paste a link")
                .setContentIntent(paste)
                .addAction(Notification.Action.Builder(null, "Paste", paste).build())
                .setOngoing(true)
                .setShowWhen(false)
                .build(),
        )
    }
}
