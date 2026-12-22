package com.grs.trawl.data

import androidx.room.ColumnInfo
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.PrimaryKey

// Names and meanings follow study 04 §13. Times are epoch ms, sizes are bytes, -1 is unknown.

enum class DownloadType { HTTP, HLS, DASH, TORRENT }

enum class State {
    QUEUED, SCHEDULED, WAITING_NETWORK, WAITING_SLOT, PROBING, DOWNLOADING, PAUSED, RETRYING,
    NEEDS_ACTION, VERIFYING, MERGING, COMPLETED, FAILED, REMOVED;

    val holdsSlot get() = this == PROBING || this == DOWNLOADING || this == VERIFYING || this == MERGING
    val isActive get() = this != COMPLETED && this != FAILED && this != REMOVED
}

@Entity(
    tableName = "download",
    indices = [Index("state"), Index("activeName", unique = true), Index("priority", "queuedAt"), Index("addedAt")],
)
data class Download(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val type: DownloadType = DownloadType.HTTP,
    val url: String,
    val finalUrl: String? = null,
    val pageUrl: String? = null,
    val state: State = State.QUEUED,
    /** Wait reason, needs-action reason or error id, depending on [state]. */
    val subState: String? = null,
    /** JSON object with the values an error message shows. */
    val errorArgs: String? = null,
    /** "media:<relative path>" for MediaStore, or a SAF tree URI. */
    val folderUri: String,
    val finalName: String,
    val tempName: String,
    /** `folderUri/finalName` in lower case while the row is active, else null. Makes a name reservation unique. */
    val activeName: String? = null,
    /** Content URI of the work file, then of the finished file. */
    val fileUri: String? = null,
    val mimeType: String? = null,
    /** FileKind name, chosen from the extension map or by the person. */
    val kind: String = "other",
    val totalSize: Long = -1,
    val downloadedBytes: Long = 0,
    val resumable: Boolean? = null,
    val etag: String? = null,
    val lastModified: String? = null,
    val expectedHashType: String? = null,
    val expectedHash: String? = null,
    val actualHash: String? = null,
    val priority: Int = 0,
    val sortIndex: Long = 0,
    val queuedAt: Long,
    val addedAt: Long,
    val startedAt: Long? = null,
    val completedAt: Long? = null,
    val retryCount: Int = 0,
    val retryAt: Long? = null,
    val lastProgressAt: Long = 0,
    val activeMs: Long = 0,
    val avgSpeed: Long = 0,
    val httpCode: Int? = null,
    val userAgent: String? = null,
    val maxParts: Int? = null,
    val speedLimit: Long? = null,
    val maxAttempts: Int? = null,
    /** Null follows `net.wifiOnly`. */
    val wifiOnly: Boolean? = null,
    val scheduled: Boolean = false,
    val startAt: Long? = null,
    val recovered: Boolean = false,
    val allowHtml: Boolean = false,
    val allowBadCert: Boolean = false,
    /** One-time permissions from a Fix button: mobileData, battery, space. Comma separated. */
    val overrides: String? = null,
    /** gaps, tsFallback, checksumIgnored. Comma separated. */
    val warnings: String? = null,
    val batchId: Long? = null,
    /** Set while undo is possible. The row is hidden; the delete runs after this time. */
    val removeAt: Long? = null,
    val removeFile: Boolean = false,
)

@Entity(
    tableName = "part",
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("downloadId", "idx", unique = true)],
)
data class Part(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val downloadId: Long,
    val idx: Int,
    val start: Long,
    /** Inclusive. -1 when the size is unknown. */
    val end: Long,
    /** Next byte to write. Never ahead of what is safely on disk. */
    @ColumnInfo(name = "pos") val offset: Long,
    val done: Boolean = false,
    val retryCount: Int = 0,
)

@Entity(
    tableName = "segment",
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("downloadId", "trackId", "seq", unique = true)],
)
data class Segment(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val downloadId: Long,
    /** video, audio, or sub:<language>. */
    val trackId: String,
    /** Init segments are negative: -1 for the first, -2 for the next one after a discontinuity. */
    val seq: Int,
    val url: String,
    val byteOffset: Long? = null,
    val byteLength: Long? = null,
    val durationMs: Long = 0,
    /** Id of the init segment (a negative [seq]) this one needs, or null. */
    val initSeq: Int? = null,
    val keyUri: String? = null,
    @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val iv: ByteArray? = null,
    /** PENDING, DONE, MISSING. */
    val status: String = "PENDING",
    val size: Long = -1,
    val receivedBytes: Long = 0,
    val retryCount: Int = 0,
) {
    override fun equals(other: Any?) = other is Segment && other.id == id && other.status == status &&
        other.receivedBytes == receivedBytes && other.downloadId == downloadId && other.trackId == trackId && other.seq == seq
    override fun hashCode() = 31 * id.hashCode() + seq
}

@Entity(tableName = "stream_key", primaryKeys = ["downloadId", "uri"],
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)])
class StreamKey(val downloadId: Long, val uri: String, @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val bytes: ByteArray)

@Entity(tableName = "stream_plan",
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)])
data class StreamPlan(
    @PrimaryKey val downloadId: Long,
    val videoId: String?,
    val audioId: String?,
    /** Comma separated option ids. */
    val subtitleIds: String,
    val qualityLabel: String?,
    val audioLabel: String?,
    val subtitleLabels: String?,
    val container: String,
    val durationMs: Long,
)

/** What a host allows, learned from refusals. Expires after 6 hours. */
@Entity(tableName = "host_policy")
data class HostPolicy(@PrimaryKey val host: String, val maxParts: Int?, val blockedUntil: Long?, val expiresAt: Long)

@Entity(tableName = "download_header",
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)], indices = [Index("downloadId")])
data class DownloadHeader(@PrimaryKey(autoGenerate = true) val id: Long = 0, val downloadId: Long, val name: String, val value: String)

@Entity(tableName = "download_cookie",
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)], indices = [Index("downloadId")])
data class DownloadCookie(@PrimaryKey(autoGenerate = true) val id: Long = 0, val downloadId: Long, val host: String, val value: String)

/** [secret] is encrypted with an Android Keystore key. Exactly one of the two owners is set. */
@Entity(tableName = "credential", indices = [Index("downloadId", unique = true), Index("host", unique = true)])
class Credential(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val downloadId: Long?,
    val host: String?,
    val username: String,
    @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val secret: ByteArray,
)

/** Only written while `pv.diagLog` is on. At most 5,000 rows. */
@Entity(tableName = "event_log", indices = [Index("at")])
data class EventLog(@PrimaryKey(autoGenerate = true) val id: Long = 0, val downloadId: Long?, val at: Long, val kind: String, val text: String)

@Entity(tableName = "daily_stat", primaryKeys = ["day", "host", "kind"])
data class DailyStat(
    /** Days since 1970 in local time. */
    val day: Int, val host: String, val kind: String,
    val bytes: Long = 0, val files: Int = 0, val failed: Int = 0, val activeMs: Long = 0,
)

// ── Torrents ─────────────────────────────────────────────────────────────

@Entity(
    tableName = "torrent",
    foreignKeys = [ForeignKey(Download::class, ["id"], ["downloadId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("infoHash", unique = true)],
)
data class Torrent(
    @PrimaryKey val downloadId: Long,
    /** v1 info hash in lower case hex. */
    val infoHash: String,
    /** libtorrent's bencoded resume data. */
    @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val resume: ByteArray? = null,
    /** The torrent file, once known. */
    @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val metadata: ByteArray? = null,
    /** One per line. */
    val trackers: String = "",
    val sequential: Boolean = false,
    val isPrivate: Boolean = false,
    /** Null means follow the `tr.seed*` settings. */
    val seedEnabled: Boolean? = null,
    val seedRatio: Double? = null,
    val seedMinutes: Long? = null,
    val seedWifiOnly: Boolean? = null,
    val uploaded: Long = 0,
    val sharing: Boolean = false,
    val sharingSince: Long? = null,
    /** Time spent sharing, which the minutes limit counts. */
    val sharedMs: Long = 0,
    /** Per file 0, 1 or 2, parted by commas. Empty means all 1. */
    val priorities: String = "",
    /** Bytes done per file, as last seen. */
    val fileDone: String = "",
    @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val cells: ByteArray? = null,
)

/** libtorrent's session state (DHT), one row. */
@Entity(tableName = "torrent_session")
class TorrentSessionState(@PrimaryKey val id: Int = 1, @ColumnInfo(typeAffinity = ColumnInfo.BLOB) val state: ByteArray)

// ── Browser ──────────────────────────────────────────────────────────────

@Entity(tableName = "bookmark", indices = [Index("parentId")])
data class BookmarkEntity(@PrimaryKey(autoGenerate = true) val id: Long = 0, val title: String, val url: String?, val parentId: Long?, val isFolder: Boolean, val sortIndex: Long = 0)

@Entity(tableName = "history", indices = [Index("visitedAt"), Index("url")])
data class HistoryEntry(@PrimaryKey(autoGenerate = true) val id: Long = 0, val title: String, val url: String, val visitedAt: Long)

/** Incognito tabs are never written here. */
@Entity(tableName = "tab")
data class TabEntity(@PrimaryKey val id: Long, val title: String, val url: String, val position: Int, val active: Boolean, val thumbPath: String? = null)

/** Null means "use the setting". */
@Entity(tableName = "site_rule")
data class SiteRuleEntity(
    @PrimaryKey val host: String, val desktop: Boolean? = null, val blocking: Boolean? = null,
    val permissions: String? = null, val popups: String? = null, val parts: Int? = null, val maxDownloads: Int? = null,
)

@Entity(tableName = "block_list")
data class BlockListEntity(
    @PrimaryKey val id: String, val name: String, val url: String, val licence: String,
    val enabled: Boolean = false, val rules: Int = 0, val updatedAt: Long? = null, val etag: String? = null,
)

@Entity(tableName = "blocked_day")
data class BlockedDay(@PrimaryKey val day: Int, val count: Long)

@Entity(tableName = "speed_result")
data class SpeedResultEntity(@PrimaryKey val at: Long, val downBps: Long, val upBps: Long, val pingMs: Int, val network: String)
