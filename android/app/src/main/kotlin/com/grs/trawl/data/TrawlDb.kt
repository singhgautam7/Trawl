package com.grs.trawl.data

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import java.io.File

@Database(
    entities = [
        Download::class, Part::class, Segment::class, StreamKey::class, StreamPlan::class, HostPolicy::class,
        DownloadHeader::class, DownloadCookie::class, Credential::class, EventLog::class, DailyStat::class,
        BookmarkEntity::class, HistoryEntry::class, TabEntity::class, SiteRuleEntity::class,
        BlockListEntity::class, BlockedDay::class, SpeedResultEntity::class,
        Torrent::class, TorrentSessionState::class,
    ],
    version = 2,
    exportSchema = true,
)
abstract class TrawlDb : RoomDatabase() {
    abstract fun downloads(): DownloadDao
    abstract fun segments(): SegmentDao
    abstract fun hostPolicies(): HostPolicyDao
    abstract fun events(): EventLogDao
    abstract fun stats(): StatDao
    abstract fun bookmarks(): BookmarkDao
    abstract fun history(): HistoryDao
    abstract fun tabs(): TabDao
    abstract fun siteRules(): SiteRuleDao
    abstract fun blockLists(): BlockListDao
    abstract fun torrents(): TorrentDao

    /** True when this open found a damaged list and started a new one. The old files stay beside it (E-61). */
    var wasReset = false
        private set

    companion object {
        /** Opens at once, so call it off the main thread. Never deletes: a damaged list is moved aside. */
        fun open(context: Context, name: String = "trawl.db"): TrawlDb {
            val file = context.getDatabasePath(name)
            var reset = file.exists() && !healthy(file)
            if (reset) setAside(file)
            var db = build(context, name)
            try {
                db.openHelper.writableDatabase
            } catch (e: Exception) {
                // Room can still refuse a file SQLite accepted, for example a schema it cannot read.
                runCatching { db.close() }
                setAside(file)
                reset = true
                db = build(context, name)
                db.openHelper.writableDatabase
            }
            db.wasReset = reset
            return db
        }

        private fun build(context: Context, name: String) =
            Room.databaseBuilder(context.applicationContext, TrawlDb::class.java, name)
                .setJournalMode(JournalMode.WRITE_AHEAD_LOGGING)
                .addMigrations(MIGRATION_1_2)
                .build()

        /** Adds the torrent tables. The rows people have are not touched. */
        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS `torrent` (`downloadId` INTEGER NOT NULL, `infoHash` TEXT NOT NULL, `resume` BLOB, `metadata` BLOB, " +
                        "`trackers` TEXT NOT NULL, `sequential` INTEGER NOT NULL, `isPrivate` INTEGER NOT NULL, `seedEnabled` INTEGER, `seedRatio` REAL, " +
                        "`seedMinutes` INTEGER, `seedWifiOnly` INTEGER, `uploaded` INTEGER NOT NULL, `sharing` INTEGER NOT NULL, `sharingSince` INTEGER, " +
                        "`sharedMs` INTEGER NOT NULL, `priorities` TEXT NOT NULL, `fileDone` TEXT NOT NULL, `cells` BLOB, PRIMARY KEY(`downloadId`), " +
                        "FOREIGN KEY(`downloadId`) REFERENCES `download`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
                )
                db.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS `index_torrent_infoHash` ON `torrent` (`infoHash`)")
                db.execSQL("CREATE TABLE IF NOT EXISTS `torrent_session` (`id` INTEGER NOT NULL, `state` BLOB NOT NULL, PRIMARY KEY(`id`))")
            }
        }

        // Room's own corruption handler deletes the file, so look first.
        private fun healthy(file: File) = try {
            // The default error handler deletes a corrupt file, so give it one that does nothing.
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE) { }.use { db ->
                db.rawQuery("PRAGMA quick_check", null).use { it.moveToFirst() && it.getString(0) == "ok" }
            }
        } catch (e: SQLiteException) {
            false
        }

        private fun setAside(file: File) {
            val stamp = System.currentTimeMillis()
            for (suffix in listOf("", "-wal", "-shm", "-journal")) {
                val f = File(file.path + suffix)
                if (f.exists()) f.renameTo(File("${file.path}.reset-$stamp$suffix"))
            }
        }
    }
}
