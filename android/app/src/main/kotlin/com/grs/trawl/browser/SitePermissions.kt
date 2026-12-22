package com.grs.trawl.browser

/** `SiteRule.permissions`: `camera=allow,microphone=block,location=allow`. */
object SitePermissions {
    fun get(saved: String?, kind: String): Boolean? =
        parse(saved)[kind]?.let { it == "allow" }

    fun set(saved: String?, kind: String, allow: Boolean): String =
        (parse(saved) + (kind to if (allow) "allow" else "block")).entries.joinToString(",") { "${it.key}=${it.value}" }

    private fun parse(saved: String?) =
        saved.orEmpty().split(',').filter { '=' in it }.associate { it.substringBefore('=') to it.substringAfter('=') }
}
