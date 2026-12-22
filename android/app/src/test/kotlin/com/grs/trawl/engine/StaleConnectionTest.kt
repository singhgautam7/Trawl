package com.grs.trawl.engine

import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread
import okhttp3.Request
import org.junit.Assert.assertEquals
import org.junit.Test

class StaleConnectionTest {
    /** Simple servers hang up after each answer without saying so, which leaves a dead connection in the pool. */
    @Test fun `a server that hangs up without saying so still answers every request`() {
        ServerSocket(0, 50, InetAddress.getByName("127.0.0.1")).use { server ->
            thread(isDaemon = true) {
                runCatching {
                    while (true) server.accept().use { s ->
                        val lines = s.getInputStream().bufferedReader()
                        while (!lines.readLine().isNullOrEmpty()) Unit
                        s.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".toByteArray())
                    }
                }
            }
            val client = HttpClients(TestSettings()).client()
            repeat(6) {
                val request = Request.Builder().url("http://127.0.0.1:${server.localPort}/$it").build()
                assertEquals("ok", client.newCall(request).execute().use { r -> r.body.string() })
                Thread.sleep(20)
            }
        }
    }
}
