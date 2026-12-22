package com.grs.trawl.system

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.grs.trawl.channel.FixAction
import com.grs.trawl.data.State
import com.grs.trawl.engine.DownloadEngine

/** Notification buttons, straight to the engine. */
class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val act = Act.entries.firstOrNull { it.name == intent.getStringExtra(ACT) } ?: return
        val ids = intent.getLongArrayExtra(IDS)?.toList().orEmpty()
        val done = goAsync()
        Hosting.command { engine ->
            try {
                run(engine, act, ids)
                engine.settle()
            } finally {
                done.finish()
            }
        }
    }

    private suspend fun run(engine: DownloadEngine, act: Act, ids: List<Long>) {
        when (act) {
            Act.PAUSE -> { Hosting.pausedFromNotification(ids); ids.forEach { engine.pause(it) } }
            Act.PAUSE_ALL -> {
                Hosting.pausedFromNotification(engine.snapshot().filter { it.state.isActive && it.state != State.NEEDS_ACTION && it.state != State.PAUSED }.map { it.id })
                engine.pauseAll()
            }
            // Pauses and takes the notification away; nothing is deleted.
            Act.STOP_ALL -> { Hosting.forgetPaused(); engine.pauseAll() }
            Act.RESUME, Act.RESUME_ALL, Act.RETRY -> { Hosting.forgetPaused(ids); ids.forEach { engine.start(it) } }
            Act.CANCEL -> { Hosting.forgetPaused(ids); ids.forEach { engine.remove(it) } }
            Act.MOBILE_ONCE -> ids.forEach { engine.fix(it, FixAction.USE_MOBILE_DATA_ONCE) }
            Act.RESUME_ANYWAY -> ids.forEach { engine.fix(it, FixAction.RESUME_ANYWAY) }
            Act.CONTINUE, Act.FIX, Act.OPEN_FILE, Act.SHARE, Act.OPEN_APP -> {}
        }
    }

    companion object {
        private const val ACT = "act"
        private const val IDS = "ids"

        fun intent(context: Context, act: Act, ids: List<Long>): Intent =
            Intent(context, ActionReceiver::class.java)
                .setData(Uri.parse("trawl://act/${act.name}/${ids.joinToString(",")}"))
                .putExtra(ACT, act.name).putExtra(IDS, ids.toLongArray())
    }
}
