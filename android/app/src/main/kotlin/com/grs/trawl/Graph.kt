package com.grs.trawl

import android.content.Context
import com.grs.trawl.channel.EventHub
import com.grs.trawl.channel.LaunchAction
import com.grs.trawl.channel.LaunchEvent
import com.grs.trawl.data.DownloadType
import com.grs.trawl.data.SettingsStore
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.engine.DownloadEngine
import com.grs.trawl.engine.HttpClients
import com.grs.trawl.engine.NamePicker
import com.grs.trawl.engine.RoomEngineStore
import com.grs.trawl.engine.Runner
import com.grs.trawl.files.DiskFileStore
import com.grs.trawl.files.Names
import com.grs.trawl.system.AndroidConditions
import io.flutter.plugin.common.BinaryMessenger
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** One set of Flutter channels. Attached when a Flutter engine starts, detached when it goes. */
interface ChannelModule {
    fun attach(messenger: BinaryMessenger)
    fun detach()
}

/** What exists once the app has started. None of it needs Flutter. */
class Core(
    val settings: SettingsStore,
    val db: TrawlDb,
    val files: DiskFileStore,
    val store: RoomEngineStore,
    val clients: HttpClients,
    val namePicker: NamePicker,
    val conditions: AndroidConditions,
    val engine: DownloadEngine,
)

/** The app's objects, one per process. */
object Graph {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val events = EventHub(scope)
    val modules = CopyOnWriteArrayList<ChannelModule>()

    private val runners = ConcurrentHashMap<DownloadType, Runner>()

    /** Plugs a runner into the engine. Register in `TrawlApp.onCreate`, before recovery can start such a row. */
    fun registerRunner(type: DownloadType, runner: Runner) {
        runners[type] = runner
    }

    /** A link or shortcut from outside (step 7). The UI takes it once, at start or through [deliver]. */
    @Volatile var pendingLaunch: LaunchAction? = null

    /** True from the UI's first [takeLaunchAction] until it goes: it then hears [deliver]. */
    @Volatile var uiUp = false

    fun takeLaunchAction(): LaunchAction? {
        uiUp = true
        return pendingLaunch.also { pendingLaunch = null }
    }

    /** For an action that arrives while the app is running. Kept for the start of a UI that is not up yet. */
    fun deliver(action: LaunchAction) {
        if (uiUp) events.publish(LaunchEvent(action)) else pendingLaunch = action
    }

    private val built = CompletableDeferred<Core>()
    private var started = false

    /** Waits until the engine is up and has recovered its rows. */
    suspend fun core(): Core = built.await()

    /** Call once from the main thread; the work happens off it. A failure here is a bug and crashes. */
    @Synchronized
    fun start(context: Context) {
        if (started) return
        started = true
        val app = context.applicationContext
        scope.launch(Dispatchers.IO) {
            val settings = SettingsStore.create(app).also { it.init() }
            val db = TrawlDb.open(app)
            val files = DiskFileStore(app, settings)
            val store = RoomEngineStore(db)
            val clients = HttpClients(settings)
            val namePicker = namePicker(settings)
            val conditions = AndroidConditions(app).start()
            val engine = DownloadEngine(
                store, files, settings, scope, conditions.state, clients, namePicker,
                runnerFor = { runners[it] },
            )
            val core = Core(settings, db, files, store, clients, namePicker, conditions, engine)
            events.bind(app, core)
            engine.hold() // Until a screen, a job, a service or a tap can keep it running (system/Hosting).
            engine.start()
            engine.awaitReady()
            built.complete(core)
        }
    }

    private fun namePicker(settings: SettingsStore): NamePicker = { i ->
        val disposition = i.headers.firstOrNull { it.first.equals("Content-Disposition", true) }?.second
        val keep = settings.bool("fs.keepEmoji")
        val name = Names.resolve(disposition, i.finalUrl, i.originalUrl, i.contentType, keepEmoji = keep).value
        if (Names.extension(name).isEmpty() && i.sniffedExt != null) Names.sanitise("$name.${i.sniffedExt}", keep) else name
    }
}
