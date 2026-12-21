package com.grs.trawl.data

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** AES-GCM with a key that never leaves the Android Keystore. Output is `iv || ciphertext`. */
class Vault(private val key: () -> SecretKey = { keystoreKey() }) {
    fun seal(text: String): ByteArray {
        val c = Cipher.getInstance(ALGO).apply { init(Cipher.ENCRYPT_MODE, key()) }
        return c.iv + c.doFinal(text.toByteArray())
    }

    fun open(blob: ByteArray): String {
        val c = Cipher.getInstance(ALGO).apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, blob, 0, IV)) }
        return String(c.doFinal(blob, IV, blob.size - IV))
    }

    private companion object {
        const val ALGO = "AES/GCM/NoPadding"
        const val IV = 12
        const val ALIAS = "trawl.vault"

        fun keystoreKey(): SecretKey {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(
                    KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .setKeySize(256).build(),
                )
            }.generateKey()
        }
    }
}
