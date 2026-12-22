package com.grs.trawl.system.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.grs.trawl.Graph
import com.grs.trawl.R
import com.grs.trawl.system.Act
import com.grs.trawl.system.ActionReceiver
import com.grs.trawl.system.Incoming
import kotlinx.coroutines.launch

/** The system asks for a widget: after it is placed or resized, and after a restart. */
abstract class TrawlWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = draw(context)

    private fun draw(context: Context) {
        val done = goAsync()
        Graph.scope.launch {
            try {
                Widgets.update(context.applicationContext, Glance.of(Graph.core().engine.snapshot(), Surfaces.live))
            } finally {
                done?.finish()
            }
        }
    }
}

class SmallWidget : TrawlWidget()
class MediumWidget : TrawlWidget()

object Widgets {
    /** Below this height the medium widget has room for one download, in dp. */
    private const val TWO_ROWS_DP = 170

    fun update(context: Context, g: Glance) {
        val manager = context.getSystemService(AppWidgetManager::class.java) ?: return
        for (id in manager.getAppWidgetIds(ComponentName(context, SmallWidget::class.java))) manager.updateAppWidget(id, small(context, g))
        for (id in manager.getAppWidgetIds(ComponentName(context, MediumWidget::class.java))) {
            val height = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            manager.updateAppWidget(id, medium(context, g, rows = if (height in 1 until TWO_ROWS_DP) 1 else 2))
        }
    }

    fun small(context: Context, g: Glance): RemoteViews {
        val first = g.running.firstOrNull()
        if (first == null) {
            return RemoteViews(context.packageName, R.layout.widget_idle).apply {
                setTextViewText(R.id.title, g.idleTitle)
                val none = !g.busy && g.paused.isEmpty()
                setTextViewText(R.id.sub, if (none) "Tap to add a link" else "Tap to open")
                setOnClickPendingIntent(android.R.id.background, open(context, if (none) "add" else "downloads"))
            }
        }
        return RemoteViews(context.packageName, R.layout.widget_small).apply {
            setProgressBar(R.id.ring, 1000, first.permille.coerceAtLeast(0), false)
            setContentDescription(R.id.ring, first.name)
            setTextViewText(R.id.percent, first.percent)
            setTextViewText(R.id.title, com.grs.trawl.system.Format.speed(first.speed))
            setTextViewText(R.id.sub, first.line)
            setOnClickPendingIntent(android.R.id.background, open(context, "downloads"))
        }
    }

    fun medium(context: Context, g: Glance, rows: Int = 2): RemoteViews = RemoteViews(context.packageName, R.layout.widget_medium).apply {
        setTextViewText(R.id.header, if (g.running.isEmpty()) g.idleTitle else g.speed)
        setViewVisibility(R.id.pause, if (g.busy) View.VISIBLE else View.GONE)
        setViewVisibility(R.id.empty, if (g.running.isEmpty()) View.VISIBLE else View.GONE)
        setTextViewText(R.id.empty, if (!g.busy && g.paused.isEmpty()) "Tap + to add a link" else "Tap to open")
        for ((i, slot) in SLOTS.withIndex()) {
            val item = g.running.getOrNull(i)?.takeIf { i < rows }
            setViewVisibility(slot.row, if (item == null) View.GONE else View.VISIBLE)
            if (item == null) continue
            setTextViewText(slot.name, item.name)
            setTextViewText(slot.percent, item.percent)
            setProgressBar(slot.bar, 1000, item.permille.coerceAtLeast(0), false)
            setTextViewText(slot.line, item.line)
        }
        setOnClickPendingIntent(android.R.id.background, open(context, "downloads"))
        setOnClickPendingIntent(R.id.add, open(context, "add"))
        setOnClickPendingIntent(
            R.id.pause,
            PendingIntent.getBroadcast(
                context, 0, ActionReceiver.intent(context, Act.PAUSE_ALL, emptyList()),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ),
        )
    }

    private class Slot(val row: Int, val name: Int, val percent: Int, val bar: Int, val line: Int)

    private val SLOTS = listOf(
        Slot(R.id.row1, R.id.name1, R.id.percent1, R.id.bar1, R.id.line1),
        Slot(R.id.row2, R.id.name2, R.id.percent2, R.id.bar2, R.id.line2),
    )

    private fun open(context: Context, kind: String): PendingIntent = PendingIntent.getActivity(
        context, 0, Incoming.open(context, kind), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}
