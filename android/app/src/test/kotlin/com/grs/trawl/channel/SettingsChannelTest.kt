package com.grs.trawl.channel

import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import com.grs.trawl.data.SettingsStore
import com.grs.trawl.data.Vault
import java.io.File
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SettingsChannelTest {
    @get:Rule val tmp = TemporaryFolder()
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    private val store by lazy {
        SettingsStore(
            PreferenceDataStoreFactory.create(scope = scope, produceFile = { File(tmp.root, "s.preferences_pb") }),
            { File("../../assets/settings.json").readText() },
            Vault { SecretKeySpec(ByteArray(32) { it.toByte() }, "AES") },
        )
    }
    private val api = SettingsChannel { store }

    @After fun tearDown() = scope.cancel()

    @Test fun refusalsAreFalseNotExceptionsAndSecretsStayIn() = runBlocking {
        assertTrue(api.set("dl.maxConcurrent", 5L))
        assertFalse(api.set("dl.maxConcurrent", 500L))
        assertFalse(api.set("dl.maxConcurrent", "many"))
        assertFalse(api.set("no.such.key", true))
        assertTrue(api.set("net.proxy.password", "pw"))
        val all = api.getAll()
        assertEquals(5L, all["dl.maxConcurrent"])
        assertEquals(true, all["net.proxy.password"])
        api.resetAll()
        assertEquals(3L, api.getAll()["dl.maxConcurrent"])
    }
}
