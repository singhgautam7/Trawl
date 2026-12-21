package com.grs.trawl.engine

import com.grs.trawl.data.HostPolicy
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * Connections per host across all downloads (R-SPLIT-3): a cap of `q.hostLimit` and what was learned from refusals
 * (kept 6 hours), and the `Retry-After` window. A caller that finds the host full waits; nothing is locked while waiting.
 */
class HostGate(private val store: EngineStore, private val settings: Settings, private val clock: () -> Long) {
    internal class Slot {
        val open = MutableStateFlow(0)
        val healthy = AtomicInteger()
        @Volatile var blockedUntil = 0L
        @Volatile var maxParts: Int? = null
        @Volatile var expiresAt = 0L
        @Volatile var loaded = false
    }

    private val slots = ConcurrentHashMap<String, Slot>()
    private fun slot(host: String) = slots.getOrPut(host.lowercase()) { Slot() }

    /** One connection to a host. [release] is safe to call twice. */
    inner class Permit internal constructor(private val s: Slot) {
        private val released = AtomicBoolean()
        private val healthy = AtomicBoolean()

        /** The server answered with a body: this connection counts for what the host allows. */
        fun markHealthy() {
            if (healthy.compareAndSet(false, true)) s.healthy.incrementAndGet()
        }

        fun release() {
            if (!released.compareAndSet(false, true)) return
            if (healthy.get()) s.healthy.decrementAndGet()
            s.open.update { it - 1 }
        }
    }

    private suspend fun load(host: String): Slot {
        val s = slot(host)
        if (!s.loaded) {
            s.loaded = true
            store.hostPolicy(host.lowercase())?.takeIf { it.expiresAt > clock() }?.let {
                s.maxParts = it.maxParts
                s.expiresAt = it.expiresAt
                s.blockedUntil = maxOf(s.blockedUntil, it.blockedUntil ?: 0)
            }
        }
        return s
    }

    /** What the host is known to allow, or null. */
    suspend fun maxParts(host: String): Int? {
        val s = load(host)
        if (s.maxParts != null && s.expiresAt <= clock()) s.maxParts = null
        return s.maxParts
    }

    fun healthy(host: String): Int = slot(host).healthy.get()
    fun open(host: String): Int = slot(host).open.value
    fun cap(host: String): Int = minOf(settings.int("q.hostLimit"), slot(host).maxParts ?: Int.MAX_VALUE).coerceAtLeast(1)

    /** Learns that [host] allows [maxParts] connections. Never raises a limit within its 6 hours. */
    suspend fun learn(host: String, maxParts: Int) {
        val s = load(host)
        val cur = s.maxParts
        if (cur != null && cur <= maxParts) return
        s.maxParts = maxParts
        s.expiresAt = clock() + SIX_HOURS
        store.saveHostPolicy(HostPolicy(host.lowercase(), maxParts, s.blockedUntil.takeIf { it > clock() }, s.expiresAt))
    }

    /** No new connection to [host] before [until], from any download. */
    suspend fun block(host: String, until: Long) {
        val s = load(host)
        if (until > s.blockedUntil) {
            s.blockedUntil = until
            store.saveHostPolicy(HostPolicy(host.lowercase(), s.maxParts, until, maxOf(s.expiresAt, until)))
        }
    }

    /** Waits for the `Retry-After` window and a free place, then takes it. */
    suspend fun acquire(host: String): Permit {
        val s = load(host)
        while (true) {
            val wait = s.blockedUntil - clock()
            if (wait > 0) delay(wait)
            val cap = cap(host)
            val v = s.open.value
            if (v < cap) {
                if (s.open.compareAndSet(v, v + 1)) return Permit(s)
            } else s.open.first { it < cap(host) }
        }
    }

    private companion object {
        const val SIX_HOURS = 6L * 3600_000
    }
}
