package com.grs.trawl.system.overlay

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.os.Build
import android.provider.Settings
import android.view.Display
import android.view.Gravity
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import com.grs.trawl.R
import com.grs.trawl.system.Format
import com.grs.trawl.system.Incoming
import com.grs.trawl.system.widget.Glance
import com.grs.trawl.system.widget.Surfaces
import com.grs.trawl.engine.Settings as Prefs
import kotlin.math.abs

/** The small progress window over other apps (`ov.*`). Main thread only. */
class FloatingWindow(private val app: Context) {
    private var shown: LinearLayout? = null
    private var context: Context? = null
    private var x = 0
    private var y = 0
    private var night = 0

    fun hide() {
        val view = shown ?: return
        shown = null
        runCatching { context?.getSystemService(WindowManager::class.java)?.removeView(view) }
    }

    fun show(glance: Glance, s: Prefs) {
        if (!s.bool("ov.enabled") || Surfaces.appVisible || glance.running.isEmpty() || !Settings.canDrawOverlays(app)) return hide()
        val mode = app.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        if (mode != night) {
            hide() // The colours are read once, when the views are made.
            context = null
            night = mode
        }
        val c = context ?: windowContext().also { context = it }
        val view = shown ?: LinearLayout(c).apply { orientation = LinearLayout.VERTICAL }
        fill(view, glance, s)
        if (shown == null) add(c, view)
    }

    private fun windowContext(): Context {
        if (Build.VERSION.SDK_INT < 30) return app
        val display = app.getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
        return app.createDisplayContext(display).createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
    }

    private fun fill(view: LinearLayout, glance: Glance, s: Prefs) {
        val c = view.context
        val density = c.resources.displayMetrics.density
        fun px(dp: Int) = (dp * density).toInt()
        val (width, text) = when (s.string("ov.size")) {
            "small" -> 184 to 11f
            "large" -> 256 to 14f
            else -> 216 to 12f
        }
        val info = s.list("ov.info").toSet()
        val combine = s.bool("ov.combine")
        val items = glance.running.take(MAX)
        view.removeAllViews()
        view.alpha = s.int("ov.opacity") / 100f
        view.background = if (combine) c.getDrawable(R.drawable.float_card) else null
        for ((i, item) in items.withIndex()) {
            val card = LayoutInflater.from(c).inflate(R.layout.float_item, view, false)
            card.background = if (combine) null else c.getDrawable(R.drawable.float_card)
            fun label(id: Int, value: String, on: Boolean) = card.findViewById<TextView>(id).apply {
                this.text = value
                textSize = text
                visibility = if (on && value.isNotEmpty()) View.VISIBLE else View.GONE
            }
            label(R.id.name, item.name, "name" in info)
            val size = if (item.total > 0) "${Format.bytes(item.done)} of ${Format.bytes(item.total)}" else Format.bytes(item.done)
            label(R.id.speed, listOfNotNull(Format.speed(item.speed).takeIf { "speed" in info }, size.takeIf { "size" in info }).joinToString(" · "), true)
            label(R.id.eta, item.line, "eta" in info)
            card.findViewById<ProgressBar>(R.id.bar).apply {
                progress = item.permille.coerceAtLeast(0)
                visibility = if ("progress" in info) View.VISIBLE else View.GONE
                contentDescription = item.percent
            }
            view.addView(card, LinearLayout.LayoutParams(px(width), LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                topMargin = if (i > 0 && !combine) px(8) else 0
            })
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun add(c: Context, view: LinearLayout) {
        val density = c.resources.displayMetrics.density
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT,
        )
        if (x == 0 && y == 0) {
            x = (16 * density).toInt()
            y = (120 * density).toInt()
        }
        params.gravity = Gravity.TOP or Gravity.END
        params.x = x
        params.y = y
        val manager = c.getSystemService(WindowManager::class.java)
        val slop = ViewConfiguration.get(c).scaledTouchSlop
        var downX = 0f
        var downY = 0f
        var dragged = false
        view.setOnClickListener { app.startActivity(Incoming.open(app, "downloads")) }
        view.setOnTouchListener { v, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX
                    downY = e.rawY
                    dragged = false
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = e.rawX - downX
                    val dy = e.rawY - downY
                    if (dragged || abs(dx) > slop || abs(dy) > slop) {
                        dragged = true
                        params.x = (x - dx).toInt() // Measured from the right edge.
                        params.y = (y + dy).toInt()
                        manager.updateViewLayout(v, params)
                    }
                }
                MotionEvent.ACTION_UP -> if (dragged) {
                    x = params.x
                    y = params.y
                } else {
                    v.performClick()
                }
            }
            true
        }
        // The permission can be taken away between the check and here.
        if (runCatching { manager.addView(view, params) }.isSuccess) shown = view
    }

    private companion object {
        const val MAX = 3
    }
}
