package com.grs.trawl.channel

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import com.grs.trawl.Core
import com.grs.trawl.data.SpeedResultEntity
import com.grs.trawl.system.speed.SpeedTest
import com.grs.trawl.system.speed.SpeedTestConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class SpeedApiImpl(
    private val context: Context,
    private val scope: CoroutineScope,
    private val core: suspend () -> Core,
    private val publish: (TrawlEvent) -> Unit,
    private val config: SpeedTestConfig = SpeedTestConfig(),
) : SpeedApi {
    private var job: Job? = null

    @Synchronized
    override fun start(pauseDownloads: Boolean) {
        val before = job?.apply { cancel() }
        job = scope.launch(Dispatchers.IO) {
            before?.join()
            try {
                val c = core()
                if (pauseDownloads) c.engine.frozen { test(c) } else test(c)
            } catch (e: CancellationException) {
                throw e // Stopped: the screen has already gone back to the start.
            } catch (e: Exception) {
                publish(SpeedEvent("failed", 0, 0.0))
            }
        }
    }

    @Synchronized
    override fun stop() {
        job?.cancel()
    }

    private suspend fun test(c: Core) {
        val speeds = SpeedTest(c.clients.client(), config).run { r ->
            publish(SpeedEvent(r.phase, r.bps, r.fraction, pingMs = r.pingMs?.toLong(), secondsLeft = r.secondsLeft?.toLong()))
        }
        val result = SpeedResultEntity(System.currentTimeMillis(), speeds.downBps, speeds.upBps, speeds.pingMs, network())
        c.db.stats().addSpeed(result)
        publish(SpeedEvent("done", speeds.downBps, 1.0, result = result.api()))
    }

    override suspend fun history(): List<SpeedResult> = withContext(Dispatchers.IO) {
        core().db.stats().speeds(HISTORY).first().map { it.api() }
    }

    private fun network(): String {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return "other"
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            else -> "other"
        }
    }

    private fun SpeedResultEntity.api() = SpeedResult(at, downBps, upBps, pingMs.toLong(), network)

    private companion object { const val HISTORY = 20 }
}
