package com.grs.trawl.engine

import androidx.room.withTransaction
import com.grs.trawl.data.Credential
import com.grs.trawl.data.Download
import com.grs.trawl.data.DownloadCookie
import com.grs.trawl.data.DownloadHeader
import com.grs.trawl.data.EventLog
import com.grs.trawl.data.HostPolicy
import com.grs.trawl.data.Part
import com.grs.trawl.data.TrawlDb
import com.grs.trawl.data.Vault
import com.grs.trawl.data.activeNameKey

/** [EngineStore] over the Room DAOs. Each method that writes more than one row is one transaction. */
class RoomEngineStore(
    private val db: TrawlDb,
    private val vault: Vault = Vault(),
    private val clock: () -> Long = System::currentTimeMillis,
) : EngineStore {
    private val dao get() = db.downloads()

    override suspend fun loadAll() = dao.all()

    override suspend fun insert(folderUri: String, reserve: (taken: Set<String>) -> Download): Download = db.withTransaction {
        val row = reserve(taken(folderUri, 0))
        row.copy(id = dao.insert(row))
    }

    override suspend fun rename(id: Long, reserve: (taken: Set<String>, current: Download) -> Download): Download? = db.withTransaction {
        val current = dao.get(id) ?: return@withTransaction null
        reserve(taken(current.folderUri, id), current).copy(id = id).also { dao.update(it) }
    }

    // The interface promises names, the engine also looks up `folder/name` keys (as its test store gives).
    // Both are in the set, so either check works.
    private suspend fun taken(folderUri: String, except: Long): Set<String> =
        dao.activeNames(folderUri, except).flatMapTo(HashSet()) { listOf(it.lowercase(), activeNameKey(folderUri, it)) }

    override suspend fun update(d: Download) = dao.update(d)

    override suspend fun delete(id: Long) = db.withTransaction {
        dao.deleteCredential(id)
        dao.delete(listOf(id))
    }

    override suspend fun parts(id: Long) = dao.parts(id)

    override suspend fun checkpoint(d: Download, parts: List<Part>) = db.withTransaction {
        if (dao.get(d.id) == null) return@withTransaction
        dao.update(d)
        dao.deleteParts(d.id)
        dao.insertParts(parts.map { it.copy(id = 0, downloadId = d.id) })
    }

    override suspend fun headers(id: Long) = dao.headers(id).map { it.name to it.value }

    override suspend fun saveHeaders(id: Long, headers: List<Pair<String, String>>) = db.withTransaction {
        dao.deleteHeaders(id)
        dao.addHeaders(headers.map { DownloadHeader(downloadId = id, name = it.first, value = it.second) })
    }

    override suspend fun cookies(id: Long) = dao.cookies(id).map { it.host to it.value }

    override suspend fun saveCookies(id: Long, cookies: List<Pair<String, String>>) = db.withTransaction {
        dao.deleteCookies(id)
        dao.addCookies(cookies.map { DownloadCookie(downloadId = id, host = it.first, value = it.second) })
    }

    /** A password that no longer opens (restored phone, new key) counts as none, so the person is asked again. */
    override suspend fun credential(id: Long, host: String): StoredCredential? {
        val c = dao.credentialFor(id) ?: dao.credentialForHost(host) ?: return null
        return runCatching { StoredCredential(c.username, vault.open(c.secret)) }.getOrNull()
    }

    override suspend fun saveCredential(id: Long, host: String, username: String, password: String, forHost: Boolean) {
        val secret = vault.seal(password)
        db.withTransaction {
            dao.putCredential(Credential(downloadId = id, host = null, username = username, secret = secret))
            if (forHost) dao.putCredential(Credential(downloadId = null, host = host, username = username, secret = secret))
        }
    }

    override suspend fun hostPolicy(host: String) = db.hostPolicies().get(host, clock())
    override suspend fun saveHostPolicy(policy: HostPolicy) = db.hostPolicies().put(policy)

    override suspend fun addStat(day: Int, host: String, kind: String, bytes: Long, files: Int, failed: Int, activeMs: Long) =
        db.stats().add(day, host, kind, bytes, files, failed, activeMs)

    override suspend fun log(downloadId: Long, at: Long, kind: String, text: String) =
        db.events().add(EventLog(downloadId = downloadId, at = at, kind = kind, text = text))
}
