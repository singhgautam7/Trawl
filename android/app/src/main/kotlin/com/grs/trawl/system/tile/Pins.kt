package com.grs.trawl.system.tile

import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.widget.Toast
import com.grs.trawl.R

/** "Add a tile" and "Add a shortcut" in settings: Android asks the person before anything is added. */
object Pins {
    fun addTile(context: Context, tile: String) {
        val (service, label, icon) = when (tile) {
            "downloads" -> Triple(DownloadsTile::class.java, R.string.tile_downloads, R.drawable.ic_stat_trawl)
            "newDownload" -> Triple(NewDownloadTile::class.java, R.string.tile_new, R.drawable.ic_tile_add)
            else -> return
        }
        if (Build.VERSION.SDK_INT < 33) return say(context, "Add it from the Quick Settings edit screen")
        context.getSystemService(StatusBarManager::class.java).requestAddTileService(
            ComponentName(context, service), context.getString(label), Icon.createWithResource(context, icon), context.mainExecutor,
        ) { result ->
            if (result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED) say(context, "Already added")
        }
    }

    /** [shortcut] is the id of one in `res/xml/shortcuts.xml`, so Android already knows the rest. */
    fun pinShortcut(context: Context, shortcut: String) {
        val manager = context.getSystemService(ShortcutManager::class.java)
        if (!manager.isRequestPinShortcutSupported || manager.manifestShortcuts.none { it.id == shortcut }) {
            return say(context, "This home screen can't add it")
        }
        manager.requestPinShortcut(ShortcutInfo.Builder(context, shortcut).build(), null)
    }

    private fun say(context: Context, text: String) = Toast.makeText(context, text, Toast.LENGTH_LONG).show()
}
