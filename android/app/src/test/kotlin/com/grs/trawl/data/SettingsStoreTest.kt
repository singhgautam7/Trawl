package com.grs.trawl.data

import com.grs.trawl.files.Kinds
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.stringPreferencesKey
import java.io.File
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SettingsStoreTest {
    @get:Rule val tmp = TemporaryFolder()
    private val json = File("../../assets/settings.json").readText()
    private val rows = Json.parseToJsonElement(json).jsonArray.map { it.jsonObject }
    private val vault = Vault { SecretKeySpec(ByteArray(32) { it.toByte() }, "AES") }
    private val scope = CoroutineScope(Dispatchers.IO + Job())
    private lateinit var file: File

    @Before fun setUp() { file = File(tmp.root, "s.preferences_pb") }
    @After fun tearDown() = scope.coroutineContext[Job]!!.cancel()

    private fun open(scope: CoroutineScope = this.scope) = runBlocking {
        SettingsStore(PreferenceDataStoreFactory.create(scope = scope, produceFile = { file }), { json }, vault).also { it.init() }
    }

    private fun JsonObject.s(k: String) = this[k]?.jsonPrimitive
    private fun fail(s: SettingsStore, key: String, v: Any?) = try { runBlocking { s.set(key, v) }; fail("$key accepted $v") } catch (e: IllegalArgumentException) { }

    private val valueRows get() = rows.filter { it.s("store")?.content == "engine" && it.s("type")!!.content in setOf("toggle", "slider", "number", "time", "choice", "multi", "text", "folder") }

    @Test fun everyEngineRowReadsItsDefaultAndTakesOnlyValidValues() {
        val s = open()
        assertTrue(valueRows.size > 150)
        for (r in valueRows) {
            val key = r.s("key")!!.content
            val keys = if (key == "fs.typeFolder.*") listOf("fs.typeFolder.videos") else listOf(key)
            for (k in keys) runBlocking {
                when (r.s("type")!!.content) {
                    "toggle" -> {
                        val d = r["default"]!!.jsonPrimitive.boolean
                        assertEquals(k, d, s.bool(k))
                        assertTrue(s.set(k, !d)); assertEquals(k, !d, s.bool(k))
                        fail(s, k, "yes"); fail(s, k, 1)
                    }
                    "slider", "number", "time" -> {
                        val d = r["default"]!!.jsonPrimitive.double
                        assertEquals(k, d.toLong(), s.long(k))
                        val min = r.s("min")?.double ?: if (r.s("type")!!.content == "time") 0.0 else null
                        val max = r.s("max")?.double ?: if (r.s("type")!!.content == "time") 1439.0 else null
                        if (min != null) { s.set(k, min); assertEquals(k, min.toLong(), s.long(k)); fail(s, k, min - 1) }
                        if (max != null) { s.set(k, max); assertEquals(k, max.toLong(), s.long(k)); fail(s, k, max + 1) }
                        fail(s, k, "abc"); fail(s, k, true)
                    }
                    "choice" -> {
                        val opts = r["options"]!!.jsonArray.map { it.jsonObject["v"]!!.jsonPrimitive }
                        for (o in opts) { s.set(k, if (o.isString) o.content else o.double.toLong()); assertEquals(k, o.content.removeSuffix(".0"), s.string(k)) }
                        fail(s, k, "__no_such_choice__"); fail(s, k, 123456789012L)
                    }
                    "multi" -> {
                        val opts = r["options"]!!.jsonArray.map { it.jsonObject["v"]!!.jsonPrimitive.content }
                        s.set(k, opts); assertEquals(k, opts, s.list(k))
                        s.set(k, emptyList<String>()); assertEquals(k, emptyList<String>(), s.list(k))
                        if (opts.isNotEmpty()) fail(s, k, listOf("__no_such__"))
                        fail(s, k, "text")
                    }
                    else -> {
                        val max = r.s("maxLength")?.content?.toInt()
                        val x = if (k == "fs.typeMap") "apk:video" else "x" // a format of its own
                        s.set(k, x); assertEquals(k, x, s.string(k))
                        if (max != null) { s.set(k, "y".repeat(max)); fail(s, k, "y".repeat(max + 1)) }
                        fail(s, k, 5)
                    }
                }
                s.reset(k)
                if (r.s("secret")?.boolean != true && (r["default"] as? kotlinx.serialization.json.JsonPrimitive)?.isString == true) assertEquals(k, r["default"]!!.jsonPrimitive.content, s.string(k))
            }
        }
    }

    @Test fun theSavedTypeChangesDecideKindsAndAreCheckedOnTheWayIn() {
        val s = open()
        for (bad in listOf("apk", "apk:nothing", "a b:video", "x:video,y")) fail(s, "fs.typeMap", bad)
        runBlocking { s.set("fs.typeMap", "apk:document,xyz:video") }
        assertEquals("document", Kinds.of("a.apk"))
        assertEquals("video", Kinds.of("a.XYZ"))
        assertEquals("document", Kinds.of("download", "application/vnd.android.package-archive"))
        runBlocking { s.reset("fs.typeMap") }
        assertEquals("program", Kinds.of("a.apk"))
        val builtin = rows.first { it.s("key")?.content == "fs.typeMap" }.getValue("builtin").jsonObject
        assertEquals(Kinds.BUILT_IN, builtin.mapValues { it.value.jsonPrimitive.content })
    }

    @Test fun typeFolderRowExpandsToNineKeys() {
        val s = open()
        val keys = listOf("videos", "music", "photos", "documents", "compressed", "programs", "torrents", "subtitles", "others").map { "fs.typeFolder.$it" }
        keys.forEach { assertEquals("", s.string(it)) }
        runBlocking { s.set("fs.typeFolder.music", "content://x/tree/y") }
        assertEquals("content://x/tree/y", s.string("fs.typeFolder.music"))
        assertTrue(s.getAll().keys.containsAll(keys))
        assertFalse(s.getAll().containsKey("fs.typeFolder.*"))
    }

    @Test fun flutterKeysAreIgnoredAndUnknownKeysRejected() {
        val s = open()
        assertFalse(runBlocking { s.set("ui.theme", "dark") })
        assertFalse(s.getAll().containsKey("ui.theme"))
        fail(s, "no.such.key", true)
        try { s.bool("no.such.key"); fail() } catch (e: IllegalArgumentException) { }
    }

    @Test fun valuesSurviveARestartAndChangesAreAnnounced() {
        val first = CoroutineScope(Dispatchers.IO + Job())
        val s = open(first)
        runBlocking {
            val seen = async(start = CoroutineStart.UNDISPATCHED) { withTimeout(5000) { s.changes.first() } }
            s.set("dl.parts", 12)
            assertEquals("dl.parts", seen.await())
            s.set("q.schedule.days", listOf(1, 3))
            s.set("fs.lowSpace", 1073741824L)
        }
        runBlocking { first.coroutineContext[Job]!!.cancelAndJoin() }
        val again = open()
        assertEquals(12, again.int("dl.parts"))
        assertEquals(listOf("1", "3"), again.list("q.schedule.days"))
        assertEquals(1073741824L, again.long("fs.lowSpace"))
    }

    @Test fun secretsAreSealedAtRestAndHiddenFromGetAll() {
        val ds = PreferenceDataStoreFactory.create(scope = scope, produceFile = { file })
        val s = SettingsStore(ds, { json }, vault)
        runBlocking { s.init(); s.set("net.proxy.password", "hunter2") }
        assertEquals("hunter2", s.string("net.proxy.password"))
        assertEquals(true, s.getAll()["net.proxy.password"])
        assertFalse(s.export().containsKey("net.proxy.password"))
        val stored = runBlocking { ds.data.first()[stringPreferencesKey("net.proxy.password")]!! }
        assertFalse(stored.contains("hunter2"))
        val again = SettingsStore(ds, { json }, vault)
        runBlocking { again.init() }
        assertEquals("hunter2", again.string("net.proxy.password"))
        runBlocking { again.reset("net.proxy.password") }
        assertEquals(false, again.getAll()["net.proxy.password"])
    }

    @Test fun exportHoldsOnlyChangesAndImportChecksThem() {
        val s = open()
        runBlocking {
            s.set("dl.parts", 5); s.set("dl.dynamicSplit", false); s.set("net.proxy.host", "p")
            val backup = s.export()
            assertEquals(setOf("dl.parts", "dl.dynamicSplit", "net.proxy.host"), backup.keys)
            s.reset()
            assertEquals(8, s.int("dl.parts"))
            val n = s.import(backup + mapOf("dl.maxConcurrent" to 99, "nope" to 1, "ui.theme" to "x", "net.proxy.password" to "z"))
            assertEquals(3, n)
        }
        assertEquals(5, s.int("dl.parts"))
        assertFalse(s.bool("dl.dynamicSplit"))
        assertEquals(3, s.int("dl.maxConcurrent"))
    }

    @Test fun vaultRoundTripsAndDetectsTampering() {
        val blob = vault.seal("secret")
        assertEquals("secret", vault.open(blob))
        assertNotEquals(blob.toList(), vault.seal("secret").toList())
        blob[blob.size - 1] = (blob.last() + 1).toByte()
        try { vault.open(blob); fail() } catch (e: javax.crypto.AEADBadTagException) { }
    }
}
