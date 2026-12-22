package com.grs.trawl.data

import android.content.Context
import android.util.Base64
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.grs.trawl.engine.Settings
import com.grs.trawl.files.Kinds
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.first
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

private val Context.settingsStore: DataStore<Preferences> by preferencesDataStore("trawl_settings")

/**
 * The engine side of `assets/settings.json`. Definitions give type, default and limits; DataStore holds only
 * what the person changed, as text under the setting's key. Call [init] once, then reads are plain map lookups.
 * `ui.*` rows that live in Flutter are ignored. Secrets are sealed with [Vault] and never leave [getAll].
 */
class SettingsStore(
    private val store: DataStore<Preferences>,
    private val readDefinitions: () -> String,
    private val vault: Vault = Vault(),
) : Settings {
    private enum class T { BOOL, NUM, CHOICE, LIST, TEXT }

    private class Def(
        val key: String, val type: T, val default: String, val min: Double?, val max: Double?,
        val options: Set<String>, val maxLength: Int?, val secret: Boolean,
    )

    private val defs: Map<String, Def>
    private val uiKeys: Set<String>
    private val cache = ConcurrentHashMap<String, String>()
    private val flow = MutableSharedFlow<String>(extraBufferCapacity = 64)
    override val changes: Flow<String> get() = flow

    init {
        val d = HashMap<String, Def>()
        val ui = HashSet<String>()
        for (row in Json.parseToJsonElement(readDefinitions()).jsonArray) {
            val o = row.jsonObject
            val key = o.getValue("key").jsonPrimitive.content
            if (o["store"]?.jsonPrimitive?.contentOrNull == "ui") { ui += key; continue }
            val type = when (o.getValue("type").jsonPrimitive.content) {
                "toggle" -> T.BOOL
                "slider", "number", "time" -> T.NUM
                "choice" -> T.CHOICE
                "multi" -> T.LIST
                "text", "folder" -> T.TEXT
                else -> continue // action and screen rows hold no value
            }
            val isTime = o.getValue("type").jsonPrimitive.content == "time"
            val def = Def(
                key, type, text(o["default"]),
                o["min"]?.jsonPrimitive?.doubleOrNull ?: if (isTime) 0.0 else null,
                o["max"]?.jsonPrimitive?.doubleOrNull ?: if (isTime) 1439.0 else null, // minutes of the day
                o["options"]?.jsonArray?.map { text(it.jsonObject["v"]) }?.toSet().orEmpty(),
                o["maxLength"]?.jsonPrimitive?.intOrNull, o["secret"]?.jsonPrimitive?.boolean == true,
            )
            if (key == TYPE_FOLDERS) Kinds.TYPE_KEYS.forEach { d["fs.typeFolder.$it"] = Def("fs.typeFolder.$it", type, def.default, null, null, emptySet(), null, false) }
            else d[key] = def
        }
        defs = d
        uiKeys = ui
    }

    private fun changed(key: String) {
        if (key == TYPE_MAP) Kinds.changes = Kinds.parseChanges(raw(key)).orEmpty()
        flow.tryEmit(key)
    }

    suspend fun init() {
        for ((k, v) in store.data.first().asMap()) {
            val def = defs[k.name] ?: continue
            val raw = v as? String ?: continue
            if (def.secret) runCatching { vault.open(Base64.decode(raw, Base64.NO_WRAP)) }.onSuccess { cache[def.key] = it }
            else cache[def.key] = raw
        }
        Kinds.changes = Kinds.parseChanges(cache[TYPE_MAP].orEmpty()).orEmpty()
    }

    private fun def(key: String) = defs[key] ?: throw IllegalArgumentException("Unknown setting $key")
    private fun raw(key: String) = cache[key] ?: def(key).default

    override fun bool(key: String) = raw(key) == "true"
    override fun long(key: String) = raw(key).let { it.toLongOrNull() ?: it.toDoubleOrNull()?.toLong() ?: 0L }
    override fun string(key: String) = raw(key)
    override fun list(key: String) = raw(key).split(',').filter { it.isNotEmpty() }

    /** Saves [value] after checking type, choices and limits. False when the key belongs to Flutter and was ignored. */
    suspend fun set(key: String, value: Any?): Boolean {
        if (key in uiKeys) return false
        val def = def(key)
        val text = validate(def, value)
        store.edit { it[stringPreferencesKey(key)] = if (def.secret && text.isNotEmpty()) Base64.encodeToString(vault.seal(text), Base64.NO_WRAP) else text }
        cache[key] = text
        changed(key)
        return true
    }

    /** One key, or every setting when [key] is null. */
    suspend fun reset(key: String? = null) {
        val keys = if (key == null) defs.keys.toList() else listOf(def(key).key)
        store.edit { p -> keys.forEach { p.remove(stringPreferencesKey(it)) } }
        keys.forEach { if (cache.remove(it) != null) changed(it) }
    }

    /** Every setting with its current value. A secret shows only whether it is set. */
    fun getAll(): Map<String, Any?> = defs.values.associate { d ->
        d.key to when {
            d.secret -> raw(d.key).isNotEmpty()
            d.type == T.BOOL -> bool(d.key)
            d.type == T.NUM -> raw(d.key).let { it.toLongOrNull() ?: it.toDoubleOrNull() ?: 0L }
            d.type == T.LIST -> list(d.key)
            else -> raw(d.key)
        }
    }

    /** What changed from the default, for a backup. Secrets are left out. */
    fun export(): Map<String, Any?> = getAll().filter { (k, _) -> !defs.getValue(k).secret && cache[k]?.let { it != defs.getValue(k).default } == true }

    /**
     * Applies a backup in one write: [reset] keys go back to their default, then [values] are saved. Unknown,
     * Flutter-side, secret and invalid entries are skipped. Returns how many were saved.
     */
    suspend fun restore(values: Map<String, Any?>, reset: Set<String> = emptySet()): Int {
        val valid = values.mapNotNull { (k, v) ->
            val d = defs[k]?.takeUnless { it.secret } ?: return@mapNotNull null
            runCatching { k to validate(d, v) }.getOrNull()
        }.toMap()
        val gone = reset.filter { defs[it]?.secret == false }
        store.edit { p ->
            gone.forEach { p.remove(stringPreferencesKey(it)) }
            valid.forEach { (k, v) -> p[stringPreferencesKey(k)] = v }
        }
        gone.forEach { cache.remove(it) }
        cache.putAll(valid)
        (gone + valid.keys).toSet().forEach(::changed)
        return valid.size
    }

    suspend fun import(values: Map<String, Any?>): Int = restore(values)

    /** Every key kept here, secrets left out. */
    fun keys(): Set<String> = defs.values.filter { !it.secret }.mapTo(HashSet()) { it.key }

    private fun validate(d: Def, v: Any?): String = when (d.type) {
        T.BOOL -> (v as? Boolean ?: bad(d)).toString()
        T.NUM -> {
            val n = when (v) { is Number -> v.toDouble(); is String -> v.toDoubleOrNull(); else -> null }
            if (n == null || !n.isFinite() || (d.min != null && n < d.min) || (d.max != null && n > d.max)) bad(d)
            num(n)
        }
        T.CHOICE -> canon(v).also { if (v == null || v is Boolean || v is Collection<*> || (d.options.isNotEmpty() && it !in d.options)) bad(d) }
        T.LIST -> (v as? Collection<*> ?: bad(d)).map { canon(it) }.also { l ->
            if (l.any { it.isEmpty() || ',' in it || (d.options.isNotEmpty() && it !in d.options) }) bad(d)
        }.joinToString(",")
        T.TEXT -> (v as? String ?: bad(d)).also {
            if (d.maxLength != null && it.length > d.maxLength) bad(d)
            if (d.key == TYPE_MAP && Kinds.parseChanges(it) == null) bad(d)
        }
    }

    private fun bad(d: Def): Nothing = throw IllegalArgumentException("Bad value for ${d.key}")

    private fun canon(v: Any?) = if (v is Number) num(v.toDouble()) else v?.toString().orEmpty()
    private fun num(n: Double) = if (n == Math.floor(n) && Math.abs(n) < 9e15) n.toLong().toString() else n.toString()

    private fun text(e: JsonElement?): String = when (e) {
        null, JsonNull -> ""
        is JsonArray -> e.joinToString(",") { text(it) }
        is JsonPrimitive -> if (e.isString) e.content else e.doubleOrNull?.let { num(it) } ?: e.content
        else -> ""
    }

    companion object {
        private const val TYPE_FOLDERS = "fs.typeFolder.*"
        private const val TYPE_MAP = "fs.typeMap"

        fun create(context: Context) = SettingsStore(
            context.applicationContext.settingsStore,
            { context.assets.open("flutter_assets/assets/settings.json").bufferedReader().use { it.readText() } },
        )
    }
}
