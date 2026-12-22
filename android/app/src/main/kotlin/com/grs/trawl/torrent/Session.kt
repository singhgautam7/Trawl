package com.grs.trawl.torrent

import android.net.Uri
import com.grs.trawl.Core
import com.grs.trawl.data.TorrentSessionState
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.AlertListener
import org.libtorrent4j.ErrorCode
import org.libtorrent4j.SessionHandle
import org.libtorrent4j.SessionManager
import org.libtorrent4j.SessionParams
import org.libtorrent4j.SettingsPack
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.alerts.Alert
import org.libtorrent4j.alerts.AlertType
import org.libtorrent4j.alerts.FileErrorAlert
import org.libtorrent4j.alerts.SaveResumeDataAlert
import org.libtorrent4j.alerts.TorrentAlert
import org.libtorrent4j.swig.address
import org.libtorrent4j.swig.error_code
import org.libtorrent4j.swig.ip_filter
import org.libtorrent4j.swig.settings_pack.bool_types
import org.libtorrent4j.swig.settings_pack.enc_level
import org.libtorrent4j.swig.settings_pack.enc_policy
import org.libtorrent4j.swig.settings_pack.int_types
import org.libtorrent4j.swig.settings_pack.string_types

/**
 * The one libtorrent session. It starts with the first torrent anyone holds and stops, with its state saved, when the
 * last one is let go. An owner is "run" (downloading), "share" or "open" (only fetching the file list).
 */
internal class TorrentSession(private val core: Core) {
    private val lock = Mutex()
    @Volatile private var manager: SessionManager? = null
    private val handles = ConcurrentHashMap<String, TorrentHandle>()
    private val owners = HashMap<String, MutableSet<String>>()
    private val saves = ConcurrentHashMap<String, CompletableDeferred<ByteArray?>>()
    /** Error id per torrent, from libtorrent's file errors. */
    val errors = ConcurrentHashMap<String, String>()

    val isRunning get() = manager != null
    val listenPort: Int get() = manager?.swig()?.listen_port() ?: 0

    fun handle(hash: String): TorrentHandle? = handles[hash]?.takeIf { it.isValid }

    suspend fun acquire(hash: String, owner: String, params: () -> AddTorrentParams): TorrentHandle = lock.withLock {
        val session = manager ?: start()
        // A torrent added only to read its file list must not download: add it afresh.
        if (owner != "open" && owners[hash] == setOf("open")) remove(hash)
        val handle = handle(hash) ?: run {
            val failed = error_code()
            val added = SessionHandle(session.swig()).addTorrent(params(), ErrorCode(failed))
            if (failed.value() != 0 || !added.isValid) {
                if (owners.isEmpty()) stop()
                throw IllegalStateException(failed.message())
            }
            handles[hash] = added
            added
        }
        owners.getOrPut(hash) { HashSet() }.add(owner)
        handle
    }

    /** Lets go. A null [owner] lets go for everyone. Files stay. */
    suspend fun release(hash: String, owner: String?) = lock.withLock {
        val held = owners[hash] ?: return@withLock
        if (owner != null) held.remove(owner)
        if (owner == null || held.isEmpty()) {
            remove(hash)
            if (owners.isEmpty()) stop()
        }
    }

    private fun remove(hash: String) {
        val session = manager ?: return
        handles.remove(hash)?.takeIf { it.isValid }?.let { SessionHandle(session.swig()).removeTorrent(it) }
        owners.remove(hash)
        saves.remove(hash)?.complete(null)
    }

    /** libtorrent's resume data, or null when it did not answer. */
    suspend fun resumeData(hash: String): ByteArray? {
        val handle = handle(hash) ?: return null
        val waiting = saves.computeIfAbsent(hash) { CompletableDeferred() }
        handle.saveResumeData(TorrentHandle.SAVE_INFO_DICT.or_(TorrentHandle.FLUSH_DISK_CACHE))
        return withTimeoutOrNull(5_000) { waiting.await() }
    }

    private suspend fun start(): SessionManager {
        val saved = core.db.torrents().session()?.state
        val params = saved?.let { runCatching { SessionParams(it) }.getOrNull() } ?: SessionParams()
        params.setSettings(pack())
        val session = SessionManager(false)
        session.addListener(listener)
        session.start(params)
        filter(session)
        manager = session
        return session
    }

    private suspend fun stop() {
        val session = manager ?: return
        manager = null
        saveState(session)
        session.stop()
        handles.clear()
    }

    /** Keeps the DHT's nodes for next time. */
    suspend fun saveState() {
        lock.withLock { manager?.let { saveState(it) } }
    }

    private suspend fun saveState(session: SessionManager) {
        runCatching { session.saveState() }.getOrNull()?.let { core.db.torrents().putSession(TorrentSessionState(state = it)) }
    }

    /** Settings changed while running. */
    suspend fun apply() = lock.withLock {
        val session = manager ?: return@withLock
        session.applySettings(pack())
        filter(session)
        val max = core.settings.int("tr.maxPerTorrent")
        handles.values.filter { it.isValid }.forEach { it.swig().set_max_connections(max) }
    }

    private fun pack(): SettingsPack {
        val s = core.settings
        val find = s.list("tr.discovery").toSet()
        val port = s.int("tr.port")
        val (policy, level) = when (s.string("tr.encryption")) {
            "require" -> enc_policy.pe_forced to enc_level.pe_rc4
            "off" -> enc_policy.pe_disabled to enc_level.pe_both
            else -> enc_policy.pe_enabled to enc_level.pe_both
        }
        val p = SettingsPack()
        fun set(key: bool_types, on: Boolean) = p.setBoolean(key.swigValue(), on)
        fun set(key: int_types, value: Int) = p.setInteger(key.swigValue(), value)
        set(bool_types.enable_dht, "dht" in find)
        set(bool_types.enable_lsd, "lsd" in find)
        set(bool_types.enable_upnp, "upnp" in find)
        set(bool_types.enable_natpmp, "natpmp" in find)
        set(bool_types.enable_incoming_utp, "utp" in find)
        set(bool_types.enable_outgoing_utp, "utp" in find)
        set(bool_types.announce_to_all_trackers, s.bool("tr.announceAll"))
        set(bool_types.announce_to_all_tiers, s.bool("tr.announceAll"))
        set(bool_types.validate_https_trackers, s.bool("tr.verifyHttps"))
        set(int_types.out_enc_policy, policy.swigValue())
        set(int_types.in_enc_policy, policy.swigValue())
        set(int_types.allowed_enc_level, level.swigValue())
        set(int_types.connections_limit, s.int("tr.maxConnections"))
        set(int_types.upload_rate_limit, s.long("tr.uploadLimit").coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
        // ponytail: torrents and plain downloads each get the whole limit; one shared bucket if that matters.
        set(int_types.download_rate_limit, s.long("dl.speedLimit").coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
        p.setString(string_types.listen_interfaces.swigValue(), "0.0.0.0:$port,[::]:$port")
        return p
    }

    private fun filter(session: SessionManager) {
        val source = core.settings.string("tr.ipFilterFile")
        val rules = ip_filter()
        if (source.isNotEmpty()) runCatching {
            val input = if (source.startsWith("content:")) core.files.openInput(Uri.parse(source)) else File(source.removePrefix("file://")).inputStream()
            input.bufferedReader().useLines { lines ->
                for ((from, to) in lines.mapNotNull(::blockedRange)) {
                    rules.add_rule(address.from_string(from.hostAddress, error_code()), address.from_string(to.hostAddress, error_code()), 1)
                }
            }
        }
        session.swig().set_ip_filter(rules)
    }

    private val listener = object : AlertListener {
        override fun types() = intArrayOf(
            AlertType.SAVE_RESUME_DATA.swig(), AlertType.SAVE_RESUME_DATA_FAILED.swig(), AlertType.FILE_ERROR.swig(),
        )

        override fun alert(alert: Alert<*>) {
            val handle = (alert as? TorrentAlert<*>)?.handle() ?: return
            val hash = handles.entries.firstOrNull { it.value == handle }?.key ?: return
            when (alert) {
                is SaveResumeDataAlert -> saves.remove(hash)?.complete(AddTorrentParams.writeResumeDataBuf(alert.params()))
                is FileErrorAlert -> errors[hash] = if (alert.error().message.contains("space", true)) "E-03" else "E-60"
                else -> saves.remove(hash)?.complete(null)
            }
        }
    }
}
