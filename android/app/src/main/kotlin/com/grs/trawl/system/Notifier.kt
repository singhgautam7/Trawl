package com.grs.trawl.system

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.grs.trawl.R
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadType
import com.grs.trawl.engine.Settings

/** Turns a [Notice] into an Android notification. */
class Notifier(private val context: Context) {
    val manager: NotificationManager = context.getSystemService(NotificationManager::class.java)

    init {
        fun channel(c: Channel, name: String, importance: Int) = NotificationChannel(c.name.lowercase(), name, importance)
        manager.createNotificationChannels(
            listOf(
                channel(Channel.PROGRESS, "Progress", NotificationManager.IMPORTANCE_LOW),
                channel(Channel.RESULTS, "Results", NotificationManager.IMPORTANCE_DEFAULT),
                channel(Channel.WAITING, "Waiting", NotificationManager.IMPORTANCE_LOW),
            ),
        )
    }

    /** [settings] is null before the app has started; names are then left out of the lock screen. */
    fun build(n: Notice, settings: Settings?, row: Download? = null, ongoing: Boolean = false): Notification {
        val lock = settings?.string("nt.lockScreen") ?: "hideNames"
        fun base() = Notification.Builder(context, n.channel.name.lowercase())
            .setSmallIcon(R.drawable.ic_stat_trawl)
            .setOnlyAlertOnce(true)
            .setContentIntent(activity(Incoming.open(context, n.open, n.id)))
        val b = base().setContentTitle(n.title).setOngoing(ongoing).setAutoCancel(!ongoing)
        if (n.text.isNotEmpty()) b.setContentText(n.text).setStyle(Notification.BigTextStyle().bigText(n.text))
        n.permille?.let { b.setProgress(1000, it.coerceAtLeast(0), it < 0) }
        if (n.channel == Channel.PROGRESS) b.setCategory(Notification.CATEGORY_PROGRESS)
        if (ongoing) b.setGroup(GROUP)
        if (n.channel == Channel.RESULTS && settings?.string("nt.clearFinished") == "hour") b.setTimeoutAfter(HOUR_MS)
        for (button in n.buttons) pending(button, row)?.let { b.addAction(Notification.Action.Builder(null, button.act.label, it).build()) }
        b.setVisibility(
            when (lock) {
                "show" -> Notification.VISIBILITY_PUBLIC
                "hideAll" -> Notification.VISIBILITY_SECRET
                else -> Notification.VISIBILITY_PRIVATE
            },
        )
        if (lock == "hideNames") b.setPublicVersion(base().setContentTitle(if (n.channel == Channel.PROGRESS) "Downloading" else "Trawl").build())
        return b.build()
    }

    private fun activity(intent: Intent): PendingIntent =
        PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    private fun pending(button: Button, row: Download?): PendingIntent? = when (button.act) {
        Act.FIX -> activity(Incoming.open(context, "fix", button.ids.firstOrNull()))
        Act.OPEN_APP -> activity(Incoming.open(context, "downloads"))
        Act.OPEN_FILE, Act.SHARE -> file(button.act, row)
        else -> PendingIntent.getBroadcast(
            context, 0, ActionReceiver.intent(context, button.act, button.ids), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun file(act: Act, row: Download?): PendingIntent? {
        val uri = row?.fileUri?.let(Uri::parse)?.takeIf { it.scheme == "content" } ?: return null
        // A torrent file opens in Trawl, not in whatever else claims it.
        if (act == Act.OPEN_FILE && row.type != DownloadType.TORRENT && row.finalName.endsWith(".torrent", true)) {
            return activity(Incoming.open(context, "torrent", text = uri.toString()))
        }
        val type = row.mimeType ?: "*/*"
        val intent = if (act == Act.OPEN_FILE) {
            Intent(Intent.ACTION_VIEW).setDataAndType(uri, type)
        } else {
            val send = Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            send.clipData = ClipData.newRawUri("", uri)
            Intent.createChooser(send, null).setData(uri)
        }
        return activity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }

    companion object {
        const val GROUP = "progress"
        private const val HOUR_MS = 3_600_000L

        /** Notification ids: the one summary, one per download, and tags for the rest. */
        const val SUMMARY = 1
        const val PER_DOWNLOAD = 1000
        fun perDownload(id: Long) = PER_DOWNLOAD + (id % 1_000_000).toInt()
    }
}
