package com.grs.trawl

import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.WindowManager
import com.grs.trawl.system.Hosting
import com.grs.trawl.browser.registerBrowserViews
import com.grs.trawl.system.Incoming
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.lang.ref.WeakReference
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch

class MainActivity : FlutterActivity() {
    private var result: CompletableDeferred<Intent?>? = null
    private var permission: CompletableDeferred<Boolean>? = null
    private var screen: Job? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        current = WeakReference(this)
        super.onCreate(savedInstanceState)
        // A rebuilt activity, or one reopened from recents, carries an intent that was already acted on.
        if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) launch(intent)
        // `bg.screenOn`
        screen = Graph.scope.launch(Dispatchers.Main) {
            val settings = Graph.core().settings
            settings.changes.filter { it == "bg.screenOn" }.map { }.onStart { emit(Unit) }.collect {
                if (settings.bool("bg.screenOn")) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    override fun onStart() {
        super.onStart()
        onScreen = true
    }

    override fun onStop() {
        onScreen = false
        super.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        launch(intent)
    }

    private fun launch(intent: Intent) {
        Incoming.read(intent)?.let(Graph::deliver)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerBrowserViews(this, flutterEngine)
        Graph.modules.forEach { it.attach(flutterEngine.dartExecutor.binaryMessenger) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        Graph.modules.forEach { it.detach() }
        Graph.uiUp = false
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        current = WeakReference(this)
        Hosting.resume()
        clearOpened()
        // The person may be back from a settings page.
        Graph.events.systemChanged()
    }

    /** `nt.clearFinished` = when opened. */
    private fun clearOpened() {
        Graph.scope.launch {
            if (Graph.core().settings.string("nt.clearFinished") != "opened") return@launch
            val manager = getSystemService(NotificationManager::class.java)
            manager.activeNotifications.filter { it.tag == "result" || it.tag == "done" }.forEach { manager.cancel(it.tag, it.id) }
        }
    }

    override fun onDestroy() {
        screen?.cancel()
        result?.complete(null)
        permission?.complete(false)
        super.onDestroy()
    }

    /** Opens a system screen and waits for its answer. Null when cancelled. Call on the main thread. */
    suspend fun ask(intent: Intent): Intent? {
        result?.complete(null)
        val d = CompletableDeferred<Intent?>().also { result = it }
        @Suppress("DEPRECATION") // FlutterActivity is not a ComponentActivity.
        if (runCatching { startActivityForResult(intent, RESULT) }.isFailure) d.complete(null)
        return d.await()
    }

    suspend fun request(name: String): Boolean {
        if (checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED) return true
        permission?.complete(false)
        val d = CompletableDeferred<Boolean>().also { permission = it }
        requestPermissions(arrayOf(name), PERMISSION)
        return d.await()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == RESULT) result?.complete(data.takeIf { resultCode == RESULT_OK })
        else super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == PERMISSION) permission?.complete(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        else super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    companion object {
        private const val RESULT = 0x7101
        private const val PERMISSION = 0x7102
        private var current = WeakReference<MainActivity>(null)

        /** Between start and stop. */
        @Volatile var onScreen = false
            private set

        /** `q.finishAction`: takes Trawl out of recents. */
        fun close() {
            current.get()?.let { it.runOnUiThread { if (!onScreen) it.finishAndRemoveTask() } }
        }

        /** The activity on screen, for pickers. Null when there is none. */
        val active: MainActivity? get() = current.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
    }
}
