package com.grs.trawl.browser

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Outline
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import android.view.ViewOutlineProvider
import android.view.animation.LinearInterpolator
import android.webkit.WebView
import kotlin.math.abs

/**
 * Whether a touch is a pull to refresh: it started with the page at its top, goes down [distance], and the page
 * had nothing left to scroll. A page that scrolls something of its own, or takes the touch, never says it ran out.
 */
class Pull(private val distance: Float) {
    private var x = 0f
    private var y = 0f
    private var armed = false

    /** Where the finger was when the page ran out: only what it moves from there counts. */
    private var from = Float.NaN
    private var last = 0f

    fun down(x: Float, y: Float, atTop: Boolean) {
        this.x = x
        this.y = y
        last = y
        armed = atTop
        from = Float.NaN
    }

    fun overscrolled(scrollY: Int, clamped: Boolean) {
        if (clamped && scrollY <= 0 && from.isNaN()) from = last
    }

    fun cancel() {
        armed = false
    }

    /** How far the pull is, 1 when letting go reloads. 0 when it is no pull. */
    fun move(x: Float, y: Float): Float {
        last = y
        if (!armed || from.isNaN() || y - this.y <= 2 * abs(x - this.x)) return 0f
        return ((y - from) / distance).coerceAtLeast(0f)
    }

    fun up(x: Float, y: Float): Boolean = (move(x, y) >= 1f).also { armed = false }
}

/** A WebView that can be pulled down to reload. Scrolling itself is left alone. */
class PageWebView(
    context: Context,
    private val canPull: () -> Boolean,
    /** 0 to 1 and on while the finger pulls, 0 when it stops being a pull. */
    private val pulling: (Float) -> Unit,
    private val pulled: () -> Unit,
) : WebView(context) {
    private val pull = Pull(resources.displayMetrics.density * PULL_DP)

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> pull.down(event.x, event.y, scrollY == 0 && canPull())
            MotionEvent.ACTION_MOVE -> pulling(pull.move(event.x, event.y))
            MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_CANCEL -> {
                pull.cancel()
                pulling(0f)
            }
            MotionEvent.ACTION_UP -> if (pull.up(event.x, event.y)) pulled() else pulling(0f)
        }
        return super.onTouchEvent(event)
    }

    override fun onOverScrolled(scrollX: Int, scrollY: Int, clampedX: Boolean, clampedY: Boolean) {
        super.onOverScrolled(scrollX, scrollY, clampedX, clampedY)
        pull.overscrolled(scrollY, clampedY)
    }

    private companion object {
        const val PULL_DP = 96
    }
}

/** The circle that comes down with a pull and turns while the page loads. */
class PullSpinner(context: Context, disc: Int, arc: Int) : View(context) {
    private val density = resources.displayMetrics.density
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = disc }
    private val arc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = arc
        style = Paint.Style.STROKE
        strokeWidth = 3 * density
        strokeCap = Paint.Cap.ROUND
    }
    private var sweep = 0f
    private val turn = ValueAnimator.ofFloat(0f, 360f).apply {
        duration = 900
        repeatCount = ValueAnimator.INFINITE
        interpolator = LinearInterpolator()
        addUpdateListener { rotation = it.animatedValue as Float }
    }

    val size = (40 * density).toInt()

    init {
        visibility = GONE
        elevation = 3 * density
        outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(view: View, outline: Outline) = outline.setOval(0, 0, view.width, view.height)
        }
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    fun pull(by: Float) {
        if (turn.isStarted) return
        if (by <= 0f) {
            visibility = GONE
            return
        }
        animate().cancel()
        val p = by.coerceAtMost(1f)
        visibility = VISIBLE
        alpha = p
        translationY = -size + p * (size + REST_DP * density)
        sweep = 300 * p
        rotation = 180 * p
        // Full strength only once letting go reloads.
        arc.alpha = if (by >= 1f) 255 else 130
        invalidate()
    }

    fun load() {
        visibility = VISIBLE
        alpha = 1f
        translationY = REST_DP * density
        sweep = 270f
        arc.alpha = 255
        invalidate()
        if (!turn.isStarted) turn.start()
    }

    fun done() {
        if (!turn.isStarted) return
        animate().alpha(0f).setDuration(150).withEndAction {
            turn.cancel()
            visibility = GONE
        }
    }

    override fun onDraw(canvas: Canvas) {
        val r = width / 2f
        canvas.drawCircle(r, r, r, disc)
        val in2 = 12 * density
        canvas.drawArc(in2, in2, width - in2, height - in2, 0f, sweep, false, arc)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        turn.cancel()
        visibility = GONE
    }

    private companion object {
        const val REST_DP = 16
    }
}
