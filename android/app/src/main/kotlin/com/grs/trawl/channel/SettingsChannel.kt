package com.grs.trawl.channel

import com.grs.trawl.data.SettingsStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class SettingsChannel(private val settings: suspend () -> SettingsStore) : SettingsApi {
    override suspend fun getAll(): Map<String, Any?> = withContext(Dispatchers.IO) { settings().getAll() }

    override suspend fun set(key: String, value: Any?): Boolean = withContext(Dispatchers.IO) {
        try {
            settings().set(key, value)
        } catch (e: IllegalArgumentException) {
            false
        }
    }

    override suspend fun resetAll() = withContext(Dispatchers.IO) { settings().reset() }
}
