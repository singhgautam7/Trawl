package com.grs.trawl.system

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.PowerManager
import com.grs.trawl.engine.Conditions
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/**
 * Network and battery as the engine's [Conditions], from callbacks and broadcasts only. Lives as long as the
 * process. The flow drops equal values, so the frequent battery broadcast costs nothing when nothing changed.
 */
class AndroidConditions(private val context: Context) {
    private val cm = context.getSystemService(ConnectivityManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)
    private val flow = MutableStateFlow(Conditions(online = false, validated = false))
    val state: StateFlow<Conditions> = flow.asStateFlow()

    fun start(): AndroidConditions {
        // Read the present first, so the engine never acts on a made-up value.
        cm.activeNetwork?.let { n -> cm.getNetworkCapabilities(n)?.let { network(n, it) } }
        cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(n: Network, c: NetworkCapabilities) = network(n, c)
            override fun onLost(n: Network) = flow.update { it.copy(online = false, validated = false) }
        })
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context?, intent: Intent) {
                if (intent.action == Intent.ACTION_BATTERY_CHANGED) battery(intent) else saver()
            }
        }
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED).apply { addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED) }
        // Both are protected system broadcasts, so no export flag is needed. The battery one is sticky.
        context.registerReceiver(receiver, filter)?.let { battery(it) }
        saver()
        return this
    }

    /** Hook for whoever counts data use (`net.dataLimit.*`). */
    fun setDataLimitReached(reached: Boolean) = flow.update { it.copy(dataLimitReached = reached) }

    private fun network(n: Network, c: NetworkCapabilities) = flow.update {
        it.copy(
            online = c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET),
            validated = c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
            unmetered = c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED),
            roaming = !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING),
            networkId = n.networkHandle,
        )
    }

    private fun battery(i: Intent) = flow.update {
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        it.copy(
            batteryPercent = if (level >= 0 && scale > 0) level * 100 / scale else it.batteryPercent,
            charging = i.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0,
        )
    }

    private fun saver() = flow.update { it.copy(powerSave = power.isPowerSaveMode) }
}
