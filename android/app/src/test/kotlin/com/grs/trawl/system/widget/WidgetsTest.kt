package com.grs.trawl.system.widget

import android.view.View
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.test.core.app.ApplicationProvider
import com.grs.trawl.R
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Applying the RemoteViews catches a view or method a launcher would refuse. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class WidgetsTest {
    private val context = ApplicationProvider.getApplicationContext<android.app.Application>()
    private val item = Glance.Item(1, "ubuntu.iso", 630, 630, 1000, 8808038, "4 min left")
    private fun apply(v: android.widget.RemoteViews) = v.apply(context, FrameLayout(context))
    private fun View.text(id: Int) = findViewById<TextView>(id).text.toString()

    @Test fun `the medium widget shows one or two rows, and hides pause when idle`() {
        val two = Glance(listOf(item, item.copy(id = 2, name = "debian.iso")), emptyList(), emptyList())
        val view = apply(Widgets.medium(context, two))
        assertEquals("ubuntu.iso", view.text(R.id.name1))
        assertEquals("63%", view.text(R.id.percent1))
        assertEquals(630, view.findViewById<ProgressBar>(R.id.bar1).progress)
        assertEquals(View.VISIBLE, view.findViewById<View>(R.id.row2).visibility)
        assertEquals(View.GONE, apply(Widgets.medium(context, two, rows = 1)).findViewById<View>(R.id.row2).visibility)
        val idle = apply(Widgets.medium(context, Glance(emptyList(), emptyList(), emptyList())))
        assertEquals("Nothing running", idle.text(R.id.header))
        assertEquals(View.GONE, idle.findViewById<View>(R.id.pause).visibility)
    }

    @Test fun `the small widget is a ring while running and an add button when idle`() {
        val busy = apply(Widgets.small(context, Glance(listOf(item), emptyList(), emptyList())))
        assertEquals("63%", busy.text(R.id.percent))
        assertEquals("8.4 MB/s", busy.text(R.id.title))
        val idle = apply(Widgets.small(context, Glance(emptyList(), emptyList(), listOf(3))))
        assertEquals("1 paused", idle.text(R.id.title))
        assertEquals("Tap to open", idle.text(R.id.sub))
    }
}
