package com.grs.trawl.channel

import android.app.ActivityManager
import android.app.AlarmManager
import android.app.AppOpsManager
import android.app.NotificationManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.os.Process
import android.os.StatFs
import android.provider.Settings
import com.grs.trawl.Core

internal fun notificationsOn(c: Context) = c.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

internal fun batteryUnrestricted(c: Context) = c.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(c.packageName)

internal fun exactAllowed(c: Context) =
    Build.VERSION.SDK_INT < 31 || c.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

private fun usageAccess(c: Context): Boolean = runCatching {
    @Suppress("DEPRECATION")
    c.getSystemService(AppOpsManager::class.java)
        .unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName) == AppOpsManager.MODE_ALLOWED
}.getOrDefault(false)

private fun network(c: Context): String {
    val cm = c.getSystemService(ConnectivityManager::class.java)
    val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return "none"
    return when {
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
        else -> "other"
    }
}

/** Reads the phone and the download folder, so call it off the main thread. */
internal fun systemState(context: Context, core: Core): SystemState {
    val folder = core.settings.string("fs.defaultFolder").ifEmpty { "media:Download/Trawl" }
    return SystemState(
        notifications = notificationsOn(context),
        batteryUnrestricted = batteryUnrestricted(context),
        exactAlarm = exactAllowed(context),
        overlay = Settings.canDrawOverlays(context),
        usageAccess = usageAccess(context),
        folderOk = runCatching { core.files.checkRoom(folder, 0) }.isSuccess,
        folderLabel = runCatching { core.files.label(folder) }.getOrDefault(""),
        freeBytes = runCatching { core.files.freeBytes(folder) }.getOrDefault(0),
        totalBytes = runCatching { StatFs(Environment.getExternalStorageDirectory().path).totalBytes }.getOrDefault(0),
        network = network(context),
        version = context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty(),
        lowRam = context.getSystemService(ActivityManager::class.java).isLowRamDevice,
    )
}
