package com.grs.trawl.engine

import kotlinx.coroutines.delay

/**
 * R-FILE-7: a token bucket holding one second of the limit. [rate] is read on every call, so a new limit applies
 * at once; 0 or less means no limit. A caller that asks for more than the bucket holds goes into debt and waits it off,
 * so a 128 KiB read can't starve a 10 KB/s limit. Nothing here blocks: callers delay outside the lock.
 */
class TokenBucket(private val rate: () -> Long, private val clock: () -> Long) {
    private var tokens = Double.NaN
    private var last = 0L

    /** Takes [n] bytes and returns how long to wait before using them, in ms. */
    fun reserve(n: Int): Long = synchronized(this) {
        val r = rate()
        if (r <= 0) {
            tokens = Double.NaN
            return 0
        }
        val now = clock()
        tokens = if (tokens.isNaN()) r.toDouble() else minOf(r.toDouble(), tokens + (now - last) * r / 1000.0)
        last = now
        tokens -= n
        if (tokens < 0) (-tokens * 1000 / r).toLong() + 1 else 0
    }

    suspend fun acquire(n: Int) {
        val w = reserve(n)
        if (w > 0) delay(w)
    }
}
