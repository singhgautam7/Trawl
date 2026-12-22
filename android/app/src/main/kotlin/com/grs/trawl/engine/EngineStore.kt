package com.grs.trawl.engine

import com.grs.trawl.data.Download
import com.grs.trawl.data.HostPolicy
import com.grs.trawl.data.Part

/** A saved sign-in with the password already decrypted. */
class StoredCredential(val username: String, val password: String)

/**
 * Everything the engine needs from persistence, and nothing more. Room implements it later; tests use a map.
 * The engine keeps its own copy of the rows while it runs and writes every change through here, so each method
 * is one short transaction. None of them is called while the engine holds a lock.
 */
interface EngineStore {
    suspend fun loadAll(): List<Download>

    /**
     * Name reservation, atomic: in one transaction read the lower-case final names of the active rows in
     * [folderUri], call [reserve] with them, insert the row it returns and give back that row with its new id.
     */
    suspend fun insert(folderUri: String, reserve: (taken: Set<String>) -> Download): Download

    /** Same transaction for a row that exists: [reserve] gets the names of the other active rows in its folder. Null when the row is gone. */
    suspend fun rename(id: Long, reserve: (taken: Set<String>, current: Download) -> Download): Download?

    suspend fun update(d: Download)
    suspend fun delete(id: Long)

    suspend fun parts(id: Long): List<Part>

    /** One transaction: the row and the part table replacing the old one. This is step 3 of a checkpoint. */
    suspend fun checkpoint(d: Download, parts: List<Part>)

    suspend fun headers(id: Long): List<Pair<String, String>>
    suspend fun saveHeaders(id: Long, headers: List<Pair<String, String>>)

    /** (host, `name=value; name2=value2`). */
    suspend fun cookies(id: Long): List<Pair<String, String>>
    suspend fun saveCookies(id: Long, cookies: List<Pair<String, String>>)

    /** The sign-in saved for this download, else the one saved for [host]. */
    suspend fun credential(id: Long, host: String): StoredCredential?
    /** Saves for the download, and for the host as well when [forHost]. */
    suspend fun saveCredential(id: Long, host: String, username: String, password: String, forHost: Boolean)

    suspend fun hostPolicy(host: String): HostPolicy?
    suspend fun saveHostPolicy(policy: HostPolicy)

    /** Adds to the (day, host, kind) row, creating it when missing. */
    suspend fun addStat(day: Int, host: String, kind: String, bytes: Long, files: Int, failed: Int, activeMs: Long)

    /** A line for the diagnostics log, which is kept only while `pv.diagLog` is on. */
    suspend fun log(downloadId: Long, at: Long, kind: String, text: String) {}
}
