package com.grs.trawl.data

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class MigrationTest {
    private val ctx: Context = ApplicationProvider.getApplicationContext()

    /** A database as version 1 left it, built from the exported schema, with one download in it. */
    private fun version1(name: String) {
        val schema = Json.parseToJsonElement(File("schemas/com.grs.trawl.data.TrawlDb/1.json").readText()).jsonObject["database"]!!.jsonObject
        val file = ctx.getDatabasePath(name).apply { parentFile!!.mkdirs() }
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            for (e in schema["entities"]!!.jsonArray.map { it.jsonObject }) {
                val table = e["tableName"]!!.jsonPrimitive.content
                fun sql(s: String) = db.execSQL(s.replace("\${TABLE_NAME}", table))
                sql(e["createSql"]!!.jsonPrimitive.content)
                e["indices"]?.jsonArray?.forEach { sql(it.jsonObject["createSql"]!!.jsonPrimitive.content) }
            }
            schema["setupQueries"]!!.jsonArray.forEach { db.execSQL(it.jsonPrimitive.content) }
            db.execSQL(
                "INSERT INTO download (type, url, state, folderUri, finalName, tempName, kind, totalSize, downloadedBytes, priority, sortIndex, queuedAt, " +
                    "addedAt, retryCount, lastProgressAt, activeMs, avgSpeed, scheduled, recovered, allowHtml, allowBadCert, removeFile) " +
                    "VALUES ('HTTP', 'https://h/a', 'PAUSED', 'f', 'a', 'a', 'other', 10, 5, 0, 1, 2, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0)",
            )
            db.version = 1
        }
    }

    @Test fun `version 1 to 2 keeps the rows and adds the torrent tables`() = runBlocking {
        version1("m.db")
        val db = TrawlDb.open(ctx, "m.db")
        assertFalse(db.wasReset) // Room checked the migrated tables against the entities.
        val row = db.downloads().all().single()
        assertEquals("a" to 5L, row.finalName to row.downloadedBytes)

        db.torrents().insert(Torrent(row.id, "ab", resume = byteArrayOf(1)))
        assertArrayEquals(byteArrayOf(1), db.torrents().byHash("ab")!!.resume)
        db.torrents().putSession(TorrentSessionState(state = byteArrayOf(2)))
        assertArrayEquals(byteArrayOf(2), db.torrents().session()!!.state)
        db.downloads().delete(listOf(row.id))
        assertNull(db.torrents().get(row.id)) // cascade
        db.close()
    }
}
