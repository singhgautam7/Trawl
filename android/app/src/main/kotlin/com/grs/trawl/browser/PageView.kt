package com.grs.trawl.browser

import android.content.Context
import android.view.MotionEvent
import android.webkit.WebView
import kotlin.math.abs

/**
 * Whether a touch was a pull to refresh: it started with the page at its top, went down [distance], and the page
 * had nothing left to scroll. A page that scrolls something of its own, or takes the touch, never says it ran out.
 */
class Pull(private val distance: Float) {
    private var x = 0f
    private var y = 0f
    private var armed = false
    private var ranOut = false

    fun down(x: Float, y: Float, atTop: Boolean) {
        this.x = x
        this.y = y
        armed = atTop
        ranOut = false
    }

    fun overscrolled(scrollY: Int, clamped: Boolean) {
        if (clamped && scrollY <= 0) ranOut = true
    }

    fun cancel() {
        armed = false
    }

    fun up(x: Float, y: Float): Boolean {
        val down = y - this.y
        return (armed && ranOut && down >= distance && down > 2 * abs(x - this.x)).also { armed = false }
    }
}

/** A WebView that can be pulled down to reload. Scrolling itself is left alone. */
class PageWebView(context: Context, private val canPull: () -> Boolean, private val pulled: () -> Unit) : WebView(context) {
    private val pull = Pull(resources.displayMetrics.density * PULL_DP)

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> pull.down(event.x, event.y, scrollY == 0 && canPull())
            MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_CANCEL -> pull.cancel()
            MotionEvent.ACTION_UP -> if (pull.up(event.x, event.y)) pulled()
        }
        return super.onTouchEvent(event)
    }

    override fun onOverScrolled(scrollX: Int, scrollY: Int, clampedX: Boolean, clampedY: Boolean) {
        super.onOverScrolled(scrollX, scrollY, clampedX, clampedY)
        pull.overscrolled(scrollY, clampedY)
    }

    private companion object {
        const val PULL_DP = 128
    }
}
