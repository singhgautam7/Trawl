package com.grs.trawl.data

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Transaction
import androidx.room.Update
import androidx.room.Upsert
import com.grs.trawl.files.Names
import kotlinx.coroutines.flow.Flow

/** `folder/name` in lower case: what [Download.activeName] holds. */
fun activeNameKey(folderUri: String, name: String) = "$folderUri/$name".lowercase()

enum class Sort { NEWEST, OLDEST, NAME, SIZE, QUEUE }

class StateCount(val state: State, val n: Int)
class KindCount(val kind: String, val n: Int)
class StatusCount(val status: String, val n: Int)

@Dao
abstract class DownloadDao {
    @Insert abstract suspend fun insert(d: Download): Long
    @Update abstract suspend fun update(d: Download)

    @Query("SELECT * FROM download WHERE id = :id") abstract suspend fun get(id: Long): Download?
    @Query("SELECT * FROM download WHERE id = :id") abstract fun observe(id: Long): Flow<Download?>
    @Query("SELECT * FROM download WHERE state IN (:states) ORDER BY priority DESC, sortIndex, queuedAt, id")
    abstract suspend fun byStates(states: List<State>): List<Download>
    @Query("DELETE FROM download WHERE id IN (:ids)") abstract suspend fun delete(ids: List<Long>)
    @Query("UPDATE download SET state = :state, subState = :subState WHERE id = :id")
    abstract suspend fun setState(id: Long, state: State, subState: String?)

    /** Rows hidden by undo are left out. Empty [states] or [kinds] means all. */
    fun list(
        states: Set<State> = emptySet(), kinds: Set<String> = emptySet(), text: String = "",
        onlyErrors: Boolean = false, sort: Sort = Sort.NEWEST,
    ): Flow<List<Download>> = rows(
        states.isEmpty(), states.toList(), kinds.isEmpty(), kinds.toList(),
        text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_"), onlyErrors, sort.ordinal,
    )

    @Query(
        """SELECT * FROM download WHERE removeAt IS NULL AND state != 'REMOVED'
        AND (:anyState = 1 OR state IN (:states)) AND (:anyKind = 1 OR kind IN (:kinds))
        AND (:text = '' OR finalName LIKE '%' || :text || '%' ESCAPE '\' OR url LIKE '%' || :text || '%' ESCAPE '\')
        AND (:onlyErrors = 0 OR state IN ('FAILED', 'NEEDS_ACTION'))
        ORDER BY
          CASE WHEN :sort = 0 THEN addedAt END DESC, CASE WHEN :sort = 1 THEN addedAt END ASC,
          CASE WHEN :sort = 2 THEN finalName COLLATE NOCASE END ASC, CASE WHEN :sort = 3 THEN totalSize END DESC,
          CASE WHEN :sort = 4 THEN sortIndex END ASC, id DESC""",
    )
    protected abstract fun rows(
        anyState: Boolean, states: List<State>, anyKind: Boolean, kinds: List<String>,
        text: String, onlyErrors: Boolean, sort: Int,
    ): Flow<List<Download>>

    @Query("SELECT state, COUNT(*) AS n FROM download WHERE removeAt IS NULL GROUP BY state")
    abstract fun stateCounts(): Flow<List<StateCount>>
    @Query("SELECT kind, COUNT(*) AS n FROM download WHERE removeAt IS NULL AND state != 'REMOVED' GROUP BY kind")
    abstract fun kindCounts(): Flow<List<KindCount>>

    @Query("SELECT * FROM download ORDER BY id") abstract suspend fun all(): List<Download>
    /** Names of the other rows holding a name in [folderUri]. [except] 0 leaves none out. */
    @Query("SELECT finalName FROM download WHERE folderUri = :folderUri AND activeName IS NOT NULL AND id != :except")
    abstract suspend fun activeNames(folderUri: String, except: Long): List<String>

    // Names. activeName is unique, so two racing inserts can never share a name.
    @Query("SELECT COUNT(*) FROM download WHERE activeName = :key") abstract suspend fun nameTaken(key: String): Int
    @Query("UPDATE download SET activeName = NULL WHERE id = :id") abstract suspend fun releaseName(id: Long)

    /**
     * Inserts [d] under a free name in its folder: `name`, else `name (1)` and so on. Free means no active row
     * has it and [onDisk] says no file has it. Returns the saved row, with its final id and name.
     */
    @Transaction
    open suspend fun reserve(d: Download, onDisk: (String) -> Boolean): Download {
        var n = 0
        var name = d.finalName
        while (nameTaken(activeNameKey(d.folderUri, name)) > 0 || onDisk(name)) name = Names.numbered(d.finalName, ++n)
        val temp = if (d.tempName.startsWith(d.finalName)) name + d.tempName.removePrefix(d.finalName) else d.tempName
        val row = d.copy(finalName = name, tempName = temp, activeName = activeNameKey(d.folderUri, name))
        return row.copy(id = insert(row))
    }

    /** False when another active row already holds [name] in the folder. */
    @Transaction
    open suspend fun rename(id: Long, name: String): Boolean {
        val d = get(id) ?: return false
        val key = activeNameKey(d.folderUri, name)
        if (d.activeName != key && nameTaken(key) > 0) return false
        val temp = if (d.tempName.startsWith(d.finalName)) name + d.tempName.removePrefix(d.finalName) else d.tempName
        update(d.copy(finalName = name, tempName = temp, activeName = if (d.activeName == null) null else key))
        return true
    }

    // Parts.
    @Query("SELECT * FROM part WHERE downloadId = :id ORDER BY start") abstract suspend fun parts(id: Long): List<Part>
    @Insert abstract suspend fun insertParts(parts: List<Part>)
    @Query("DELETE FROM part WHERE downloadId = :id") abstract suspend fun deleteParts(id: Long)
    @Upsert protected abstract suspend fun upsertParts(parts: List<Part>)
    @Query("UPDATE download SET downloadedBytes = :bytes, lastProgressAt = :now, activeMs = :activeMs WHERE id = :id")
    protected abstract suspend fun progress(id: Long, bytes: Long, now: Long, activeMs: Long)

    /** Part offsets (and splits) and the download's totals in one transaction: all or nothing. */
    @Transaction
    open suspend fun checkpoint(id: Long, parts: List<Part>, bytes: Long, now: Long, activeMs: Long) {
        upsertParts(parts)
        progress(id, bytes, now, activeMs)
    }

    // Request extras.
    @Insert abstract suspend fun addHeaders(h: List<DownloadHeader>)
    @Query("SELECT * FROM download_header WHERE downloadId = :id") abstract suspend fun headers(id: Long): List<DownloadHeader>
    @Insert abstract suspend fun addCookies(c: List<DownloadCookie>)
    @Query("SELECT * FROM download_cookie WHERE downloadId = :id") abstract suspend fun cookies(id: Long): List<DownloadCookie>
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun putCredential(c: Credential)
    @Query("SELECT * FROM credential WHERE downloadId = :id") abstract suspend fun credentialFor(id: Long): Credential?
    @Query("DELETE FROM download_header WHERE downloadId = :id") abstract suspend fun deleteHeaders(id: Long)
    @Query("DELETE FROM download_cookie WHERE downloadId = :id") abstract suspend fun deleteCookies(id: Long)
    /** Credentials have no foreign key, so they are removed with their download by hand. */
    @Query("DELETE FROM credential WHERE downloadId = :id") abstract suspend fun deleteCredential(id: Long)
    @Query("SELECT * FROM credential WHERE host = :host") abstract suspend fun credentialForHost(host: String): Credential?
    @Query("SELECT * FROM credential WHERE host IS NOT NULL ORDER BY host") abstract suspend fun hostCredentials(): List<Credential>
    @Query("DELETE FROM credential WHERE host IS NOT NULL") abstract suspend fun deleteHostCredentials()
}

@Dao
abstract class SegmentDao {
    @Insert abstract suspend fun insertAll(s: List<Segment>)
    @Query("SELECT * FROM segment WHERE downloadId = :id ORDER BY trackId, seq") abstract suspend fun all(id: Long): List<Segment>
    @Query("SELECT * FROM segment WHERE downloadId = :id AND status = 'PENDING' ORDER BY trackId, seq")
    abstract suspend fun pending(id: Long): List<Segment>
    @Query("UPDATE segment SET status = :status, size = :size, receivedBytes = :received WHERE id = :id")
    abstract suspend fun mark(id: Long, status: String, size: Long, received: Long)
    @Query("UPDATE segment SET receivedBytes = :bytes WHERE id = :id") abstract suspend fun setReceived(id: Long, bytes: Long)
    @Query("UPDATE segment SET retryCount = retryCount + 1 WHERE id = :id") abstract suspend fun bumpRetry(id: Long)
    @Query("SELECT status, COUNT(*) AS n FROM segment WHERE downloadId = :id GROUP BY status")
    abstract fun statusCounts(id: Long): Flow<List<StatusCount>>
    @Query("DELETE FROM segment WHERE downloadId = :id") abstract suspend fun deleteFor(id: Long)
    /** A new address after the playlist was read again. Leaves what has been fetched alone. */
    @Query("UPDATE segment SET url = :url, byteOffset = :byteOffset, keyUri = :keyUri, iv = :iv WHERE id = :id")
    abstract suspend fun readdress(id: Long, url: String, byteOffset: Long?, keyUri: String?, iv: ByteArray?)
    @Query("DELETE FROM stream_key WHERE downloadId = :id") abstract suspend fun deleteKeys(id: Long)

    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun putKey(k: StreamKey)
    @Query("SELECT * FROM stream_key WHERE downloadId = :id") abstract suspend fun keys(id: Long): List<StreamKey>
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun putPlan(p: StreamPlan)
    @Query("SELECT * FROM stream_plan WHERE downloadId = :id") abstract suspend fun plan(id: Long): StreamPlan?
}

@Dao
abstract class HostPolicyDao {
    @Query("SELECT * FROM host_policy WHERE host = :host AND expiresAt > :now") abstract suspend fun get(host: String, now: Long): HostPolicy?
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun put(p: HostPolicy)
    @Query("DELETE FROM host_policy WHERE expiresAt <= :now") abstract suspend fun purge(now: Long)
}

@Dao
abstract class EventLogDao {
    @Insert protected abstract suspend fun insert(e: EventLog)
    @Query("DELETE FROM event_log WHERE id <= (SELECT MAX(id) FROM event_log) - $LOG_LIMIT")
    protected abstract suspend fun trim()

    @Transaction
    open suspend fun add(e: EventLog) {
        insert(e)
        trim()
    }

    @Query("SELECT * FROM event_log ORDER BY id DESC LIMIT :limit") abstract suspend fun latest(limit: Int): List<EventLog>
    @Query("SELECT COUNT(*) FROM event_log") abstract suspend fun count(): Int
    @Query("DELETE FROM event_log") abstract suspend fun clear()

    companion object { const val LOG_LIMIT = 5000 }
}

@Dao
abstract class StatDao {
    @Query(
        """INSERT INTO daily_stat (day, host, kind, bytes, files, failed, activeMs) VALUES (:day, :host, :kind, :bytes, :files, :failed, :activeMs)
        ON CONFLICT(day, host, kind) DO UPDATE SET bytes = bytes + :bytes, files = files + :files, failed = failed + :failed, activeMs = activeMs + :activeMs""",
    )
    abstract suspend fun add(day: Int, host: String, kind: String, bytes: Long, files: Int = 0, failed: Int = 0, activeMs: Long = 0)
    @Query("SELECT * FROM daily_stat WHERE day >= :from ORDER BY day") abstract fun since(from: Int): Flow<List<DailyStat>>
    @Query("DELETE FROM daily_stat") abstract suspend fun clear()

    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun addSpeed(r: SpeedResultEntity)
    @Query("SELECT * FROM speed_result ORDER BY at DESC LIMIT :limit") abstract fun speeds(limit: Int): Flow<List<SpeedResultEntity>>
}

@Dao
abstract class BookmarkDao {
    @Insert abstract suspend fun insert(b: BookmarkEntity): Long
    @Update abstract suspend fun update(b: BookmarkEntity)
    @Query("DELETE FROM bookmark WHERE id = :id") abstract suspend fun delete(id: Long)
    @Query("SELECT * FROM bookmark WHERE parentId IS :parentId ORDER BY isFolder DESC, sortIndex, id")
    abstract fun children(parentId: Long?): Flow<List<BookmarkEntity>>
    @Query("SELECT * FROM bookmark WHERE isFolder = 0 AND url = :url LIMIT 1") abstract suspend fun byUrl(url: String): BookmarkEntity?
    @Query("DELETE FROM bookmark") abstract suspend fun clear()

    @Query("SELECT * FROM bookmark ORDER BY sortIndex, id") abstract suspend fun everything(): List<BookmarkEntity>
    @Query("DELETE FROM bookmark WHERE id IN (:ids)") abstract suspend fun deleteAll(ids: List<Long>)
}

@Dao
abstract class HistoryDao {
    @Insert abstract suspend fun add(h: HistoryEntry)
    @Query("SELECT * FROM history ORDER BY visitedAt DESC LIMIT :limit") abstract fun recent(limit: Int): Flow<List<HistoryEntry>>
    @Query("SELECT * FROM history WHERE title LIKE '%' || :q || '%' OR url LIKE '%' || :q || '%' ORDER BY visitedAt DESC LIMIT :limit")
    abstract suspend fun search(q: String, limit: Int): List<HistoryEntry>
    @Query("DELETE FROM history WHERE visitedAt < :before") abstract suspend fun clearBefore(before: Long)
    @Query("DELETE FROM history") abstract suspend fun clear()

    @Update abstract suspend fun update(h: HistoryEntry)
    @Query("SELECT * FROM history ORDER BY visitedAt DESC, id DESC LIMIT 1") abstract suspend fun latest(): HistoryEntry?
    /** [q] has `\\`, `%` and `_` escaped with a backslash. */
    @Query("SELECT * FROM history WHERE title LIKE '%' || :q || '%' ESCAPE '\\' OR url LIKE '%' || :q || '%' ESCAPE '\\' ORDER BY visitedAt DESC, id DESC LIMIT :limit OFFSET :offset")
    abstract suspend fun page(q: String, limit: Int, offset: Int): List<HistoryEntry>
    @Query("DELETE FROM history WHERE id IN (:ids)") abstract suspend fun delete(ids: List<Long>)
}

@Dao
abstract class TabDao {
    @Query("SELECT * FROM tab ORDER BY position") abstract suspend fun all(): List<TabEntity>
    @Query("DELETE FROM tab") protected abstract suspend fun clear()
    @Insert protected abstract suspend fun insertAll(t: List<TabEntity>)

    @Transaction
    open suspend fun replaceAll(t: List<TabEntity>) {
        clear()
        insertAll(t)
    }
}

@Dao
abstract class SiteRuleDao {
    @Query("SELECT * FROM site_rule WHERE host = :host") abstract suspend fun get(host: String): SiteRuleEntity?
    @Query("SELECT * FROM site_rule ORDER BY host") abstract fun all(): Flow<List<SiteRuleEntity>>
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun put(r: SiteRuleEntity)
    @Query("DELETE FROM site_rule WHERE host = :host") abstract suspend fun delete(host: String)
    @Query("SELECT * FROM site_rule") abstract suspend fun everything(): List<SiteRuleEntity>
    @Query("DELETE FROM site_rule") abstract suspend fun clear()
}

@Dao
abstract class BlockListDao {
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract suspend fun put(l: BlockListEntity)
    @Query("SELECT * FROM block_list ORDER BY name") abstract fun all(): Flow<List<BlockListEntity>>
    @Query("SELECT * FROM block_list WHERE enabled = 1") abstract suspend fun enabled(): List<BlockListEntity>
    @Query("UPDATE block_list SET enabled = :on WHERE id = :id") abstract suspend fun setEnabled(id: String, on: Boolean)
    @Query("INSERT INTO blocked_day (day, count) VALUES (:day, :n) ON CONFLICT(day) DO UPDATE SET count = count + :n")
    abstract suspend fun addBlocked(day: Int, n: Long)
    @Query("SELECT * FROM blocked_day WHERE day >= :from ORDER BY day") abstract fun blocked(from: Int): Flow<List<BlockedDay>>
    @Query("SELECT COALESCE(SUM(count), 0) FROM blocked_day WHERE day >= :from") abstract suspend fun blockedSince(from: Int): Long
    @Query("DELETE FROM block_list WHERE id = :id") abstract suspend fun delete(id: String)
}

@Dao
interface TorrentDao {
    @Insert suspend fun insert(t: Torrent)
    @Update suspend fun update(t: Torrent)
    @Query("SELECT * FROM torrent WHERE downloadId = :id") suspend fun get(id: Long): Torrent?
    @Query("SELECT * FROM torrent WHERE infoHash = :hash") suspend fun byHash(hash: String): Torrent?
    @Query("SELECT * FROM torrent") suspend fun all(): List<Torrent>
    @Query("SELECT * FROM torrent WHERE sharing = 1") suspend fun sharing(): List<Torrent>
    @Query("DELETE FROM torrent WHERE downloadId = :id") suspend fun delete(id: Long)
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun putSession(s: TorrentSessionState)
    @Query("SELECT * FROM torrent_session WHERE id = 1") suspend fun session(): TorrentSessionState?
}
