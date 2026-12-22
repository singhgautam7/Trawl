package com.grs.trawl

import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.lang.ref.WeakReference
import kotlinx.coroutines.CompletableDeferred

class MainActivity : FlutterActivity() {
    private var result: CompletableDeferred<Intent?>? = null
    private var permission: CompletableDeferred<Boolean>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        current = WeakReference(this)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Graph.modules.forEach { it.attach(flutterEngine.dartExecutor.binaryMessenger) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        Graph.modules.forEach { it.detach() }
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        current = WeakReference(this)
        // The person may be back from a settings page.
        Graph.events.systemChanged()
    }

    override fun onDestroy() {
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

        /** The activity on screen, for pickers. Null when there is none. */
        val active: MainActivity? get() = current.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
    }
}
