package com.grs.trawl.engine

import okhttp3.Authenticator
import okhttp3.ConnectionPool
import okhttp3.Credentials
import okhttp3.Dns
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.dnsoverhttps.DnsOverHttps
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.PasswordAuthentication
import java.net.Proxy
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * The OkHttp clients of the engine (R-SPLIT-4, R-PROBE-6). Parts and probes use HTTP/1.1 only, so every part is a
 * real TCP connection, and their own connection pool. Redirects are never followed by OkHttp; see [Redirects].
 * Settings are read when a client is asked for; a change in a network setting builds a new client.
 */
class HttpClients(private val settings: Settings, private val dns: Dns? = null) {
    private var cached: OkHttpClient? = null
    private var signature = ""

    /** The shared client, or a private one (own pool) that trusts any certificate, for one download only. */
    @Synchronized
    fun client(allowBadCert: Boolean = false): OkHttpClient {
        val sig = with(settings) {
            "${long("net.connectTimeout")}|${long("net.readTimeout")}|${bool("net.proxy.enabled")}|${string("net.proxy.type")}|" +
                "${string("net.proxy.host")}|${long("net.proxy.port")}|${string("net.proxy.user")}|${string("net.proxy.password")}|" +
                "${string("net.dns.mode")}|${string("net.dns.customUrl")}"
        }
        if (cached == null || sig != signature) {
            cached?.connectionPool?.evictAll()
            cached = build()
            signature = sig
        }
        val shared = cached!!
        return if (!allowBadCert) shared else shared.newBuilder()
            .connectionPool(pool())
            .sslSocketFactory(TRUST_ALL.first, TRUST_ALL.second)
            .hostnameVerifier { _, _ -> true }
            .build()
    }

    /** Drops every pooled connection, so no half-open socket survives a change of network (R-NET-1). */
    @Synchronized
    fun evictAll() {
        cached?.connectionPool?.evictAll()
    }

    /** The User-Agent for a request: the download's own, else `net.userAgent`. */
    fun userAgent(own: String?): String = own?.takeIf { it.isNotBlank() } ?: when (settings.string("net.userAgent")) {
        "mobile" -> MOBILE_UA
        "desktop" -> DESKTOP_UA
        "custom" -> settings.string("net.userAgentCustom").ifBlank { DEFAULT_UA }
        else -> DEFAULT_UA
    }

    private fun pool() = ConnectionPool(maxIdleConnections = 16, keepAliveDuration = 5, timeUnit = TimeUnit.MINUTES)

    private fun build(): OkHttpClient {
        val b = OkHttpClient.Builder()
            .protocols(listOf(Protocol.HTTP_1_1))
            .followRedirects(false).followSslRedirects(false)
            .retryOnConnectionFailure(false)
            .connectionPool(pool())
            .connectTimeout(settings.long("net.connectTimeout"), TimeUnit.MILLISECONDS)
            .readTimeout(settings.long("net.readTimeout"), TimeUnit.MILLISECONDS)
            .writeTimeout(settings.long("net.readTimeout"), TimeUnit.MILLISECONDS)
        if (settings.bool("net.proxy.enabled") && settings.string("net.proxy.host").isNotBlank()) {
            val addr = InetSocketAddress.createUnresolved(settings.string("net.proxy.host"), settings.int("net.proxy.port"))
            val user = settings.string("net.proxy.user")
            val pass = settings.string("net.proxy.password")
            if (settings.string("net.proxy.type") == "socks5") {
                b.proxy(Proxy(Proxy.Type.SOCKS, addr))
                if (user.isNotEmpty()) socksCredentials(addr, user, pass)
            } else {
                b.proxy(Proxy(Proxy.Type.HTTP, addr))
                if (user.isNotEmpty()) b.proxyAuthenticator(Authenticator { _, response ->
                    if (response.request.header("Proxy-Authorization") != null) null
                    else response.request.newBuilder().header("Proxy-Authorization", Credentials.basic(user, pass)).build()
                })
            }
        }
        b.dns(dns ?: dnsFromSettings())
        return b.build()
    }

    private fun dnsFromSettings(): Dns = when (settings.string("net.dns.mode")) {
        "cloudflare" -> doh("https://cloudflare-dns.com/dns-query".toHttpUrlOrNull(), "1.1.1.1", "1.0.0.1")
        "google" -> doh("https://dns.google/dns-query".toHttpUrlOrNull(), "8.8.8.8", "8.8.4.4")
        "quad9" -> doh("https://dns.quad9.net/dns-query".toHttpUrlOrNull(), "9.9.9.9", "149.112.112.112")
        "custom" -> doh(settings.string("net.dns.customUrl").toHttpUrlOrNull())
        else -> Dns.SYSTEM
    }

    private fun doh(url: HttpUrl?, vararg bootstrap: String): Dns {
        if (url == null) return Dns.SYSTEM
        val boot = OkHttpClient.Builder().connectTimeout(settings.long("net.connectTimeout"), TimeUnit.MILLISECONDS).build()
        return DnsOverHttps.Builder().client(boot).url(url)
            .apply { if (bootstrap.isNotEmpty()) bootstrapDnsHosts(bootstrap.map { InetAddress.getByName(it) }) }
            .build()
    }

    companion object {
        const val DEFAULT_UA = "Trawl/1.0 (Linux; Android)"
        const val MOBILE_UA = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
        const val DESKTOP_UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        // Only used for a download the person allowed one time (E-23, "Download anyway").
        private val TRUST_ALL: Pair<javax.net.ssl.SSLSocketFactory, X509TrustManager> by lazy {
            val tm = object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            }
            val ctx = SSLContext.getInstance("TLS").apply { init(null, arrayOf<TrustManager>(tm), SecureRandom()) }
            ctx.socketFactory to tm
        }

        // SOCKS5 sign-in goes through the JDK's authenticator, which OkHttp documents for this. It answers only
        // for the proxy address given, so nothing else in the process is affected.
        private fun socksCredentials(proxy: InetSocketAddress, user: String, pass: String) {
            java.net.Authenticator.setDefault(object : java.net.Authenticator() {
                override fun getPasswordAuthentication(): PasswordAuthentication? =
                    if (requestingProtocol?.startsWith("SOCKS") == true && requestingPort == proxy.port)
                        PasswordAuthentication(user, pass.toCharArray()) else null
            })
        }
    }
}
