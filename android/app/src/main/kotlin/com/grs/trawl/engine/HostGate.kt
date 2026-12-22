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
    /** [firsts] are downloads waiting for their first connection. They go before extra parts of others. */
    internal data class Load(val open: Int, val firsts: Int)

    internal class Slot {
        val load = MutableStateFlow(Load(0, 0))
        /** Places a waiting first connection still asks for. See [HostGate.giveWay]. */
        val asked = AtomicInteger()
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
            s.load.update { it.copy(open = it.open - 1) }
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
    fun open(host: String): Int = slot(host).load.value.open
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

    /** Waits for the `Retry-After` window and a free place, then takes it. [first] is a download's first connection. */
    suspend fun acquire(host: String, first: Boolean = false): Permit {
        val s = load(host)
        if (!first) return take(host, s) { it.firsts == 0 }
        s.load.update { it.copy(firsts = it.firsts + 1) }
        s.asked.incrementAndGet()
        try {
            return take(host, s) { true }
        } finally {
            s.asked.getAndUpdate { (it - 1).coerceAtLeast(0) }
            s.load.update { it.copy(firsts = it.firsts - 1) }
        }
    }

    private suspend fun take(host: String, s: Slot, may: (Load) -> Boolean): Permit {
        while (true) {
            val wait = s.blockedUntil - clock()
            if (wait > 0) delay(wait)
            val v = s.load.value
            if (v.open < cap(host) && may(v)) {
                if (s.load.compareAndSet(v, v.copy(open = v.open + 1))) return Permit(s)
            } else s.load.first { it.open < cap(host) && may(it) }
        }
    }

    /**
     * True when a download is waiting for its first connection to a full [host], and the caller, which has others,
     * must let go of one. Answers true once for each place asked for.
     */
    fun giveWay(host: String): Boolean {
        val s = slot(host)
        while (true) {
            val n = s.asked.get()
            if (n <= 0 || s.load.value.open < cap(host)) return false
            if (s.asked.compareAndSet(n, n - 1)) return true
        }
    }

    private companion object {
        const val SIX_HOURS = 6L * 3600_000
    }
}
