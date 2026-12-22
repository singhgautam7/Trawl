package com.grs.trawl.system.backup

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.security.SecureRandom
import java.util.Base64
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** [id] is from the error table. */
class BackupError(val id: String) : Exception(id)

const val E_NEWER = "E-62"
const val E_PASSWORD = "E-63"
const val E_NOT_BACKUP = "E-64"
const val E_NO_LINKS = "E-65"

const val SCHEMA = 1

@Serializable
class Kdf(val salt: String, val iv: String, val rounds: Int)

/** Readable without a password, so it holds counts only. */
@Serializable
class Manifest(
    val schema: Int = SCHEMA,
    val appVersion: String = "",
    val createdAt: Long = 0,
    val counts: Map<String, Int> = emptyMap(),
    /** Set when the data is sealed with a password. */
    val kdf: Kdf? = null,
)

/**
 * The zip: `manifest.json` and `data.json`, or `data.bin` when there is a password (PBKDF2, then AES-GCM with
 * the manifest as associated data, so neither can be changed). A file is never trusted: sizes and the number of
 * entries are capped, only those names are read and no path is made from a name.
 */
object BackupFile {
    // Reading takes about five times this in memory, which a small phone must still have.
    const val MAX_FILE = 16 shl 20
    private const val MAX_DATA = 16 shl 20
    private const val MAX_MANIFEST = 64 shl 10
    private const val MAX_ENTRIES = 16
    const val ROUNDS = 210_000
    private const val MIN_ROUNDS = 200_000
    private const val MAX_ROUNDS = 2_000_000

    private const val MANIFEST = "manifest.json"
    private const val PLAIN = "data.json"
    private const val SEALED = "data.bin"

    val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; explicitNulls = false }

    /** The zip, and the manifest as written into it. */
    fun write(manifest: Manifest, data: ByteArray, password: String?): Pair<ByteArray, Manifest> {
        if (data.size > MAX_DATA) throw BackupError("E-60")
        var head = manifest
        var key: SecretKeySpec? = null
        var iv = ByteArray(0)
        if (!password.isNullOrEmpty()) {
            val salt = random(16)
            iv = random(12)
            key = derive(password, salt, ROUNDS)
            head = Manifest(manifest.schema, manifest.appVersion, manifest.createdAt, manifest.counts, Kdf(b64(salt), b64(iv), ROUNDS))
        }
        val headBytes = json.encodeToString(Manifest.serializer(), head).toByteArray()
        val body = if (key == null) data else cipher(Cipher.ENCRYPT_MODE, key, iv, headBytes).doFinal(data)
        return ByteArrayOutputStream().also { out ->
            ZipOutputStream(out).use { zip ->
                for ((name, bytes) in listOf(MANIFEST to headBytes, (if (key == null) PLAIN else SEALED) to body)) {
                    zip.putNextEntry(ZipEntry(name))
                    zip.write(bytes)
                    zip.closeEntry()
                }
            }
        }.toByteArray() to head
    }

    fun manifest(file: File): Manifest = open(file) { manifestOf(it).first }

    /** The data as JSON text. A sealed file needs [password]. */
    fun data(file: File, password: String?): Pair<Manifest, String> = open(file) { zip ->
        val (manifest, headBytes) = manifestOf(zip)
        val kdf = manifest.kdf ?: return@open manifest to String(entry(zip, PLAIN, MAX_DATA))
        if (password.isNullOrEmpty()) throw BackupError(E_PASSWORD)
        if (kdf.rounds !in MIN_ROUNDS..MAX_ROUNDS) throw BackupError(E_NOT_BACKUP)
        val sealed = entry(zip, SEALED, MAX_DATA + 16)
        val salt = unb64(kdf.salt)
        val iv = unb64(kdf.iv)
        if (salt.isEmpty() || iv.size != 12) throw BackupError(E_NOT_BACKUP)
        val c = cipher(Cipher.DECRYPT_MODE, derive(password, salt, kdf.rounds), iv, headBytes)
        // A damaged file and a wrong password look the same to GCM.
        val plain = runCatching { c.doFinal(sealed) }.getOrElse { throw BackupError(E_PASSWORD) }
        manifest to String(plain)
    }

    private fun <T> open(file: File, block: (ZipFile) -> T): T = try {
        if (file.length() > MAX_FILE) throw BackupError(E_NOT_BACKUP)
        ZipFile(file).use { if (it.size() > MAX_ENTRIES) throw BackupError(E_NOT_BACKUP) else block(it) }
    } catch (e: BackupError) {
        throw e
    } catch (e: Exception) {
        throw BackupError(E_NOT_BACKUP)
    }

    private fun manifestOf(zip: ZipFile): Pair<Manifest, ByteArray> {
        val bytes = entry(zip, MANIFEST, MAX_MANIFEST)
        val tree = try {
            json.parseToJsonElement(String(bytes)).jsonObject
        } catch (e: StackOverflowError) {
            throw BackupError(E_NOT_BACKUP)
        }
        val schema = tree["schema"]?.jsonPrimitive?.int ?: throw BackupError(E_NOT_BACKUP)
        // Looked at first: a newer file may not have today's shape.
        if (schema > SCHEMA) throw BackupError(E_NEWER)
        return json.decodeFromString(Manifest.serializer(), String(bytes)) to bytes
    }

    private fun entry(zip: ZipFile, name: String, max: Int): ByteArray {
        val e = zip.getEntry(name) ?: throw BackupError(E_NOT_BACKUP)
        return zip.getInputStream(e).use { capped(it, max) }
    }

    /** All of [input], or [E_NOT_BACKUP] when there is more than [max]. The sizes a zip declares are not believed. */
    fun capped(input: InputStream, max: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(64 shl 10)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) return out.toByteArray()
            if (out.size() + n > max) throw BackupError(E_NOT_BACKUP)
            out.write(buffer, 0, n)
        }
    }

    private fun derive(password: String, salt: ByteArray, rounds: Int) = SecretKeySpec(
        SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(PBEKeySpec(password.toCharArray(), salt, rounds, 256)).encoded,
        "AES",
    )

    private fun cipher(mode: Int, key: SecretKeySpec, iv: ByteArray, aad: ByteArray) =
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(mode, key, GCMParameterSpec(128, iv))
            updateAAD(aad)
        }

    private fun random(n: Int) = ByteArray(n).also(SecureRandom()::nextBytes)
    private fun b64(b: ByteArray) = Base64.getEncoder().encodeToString(b)
    private fun unb64(s: String) = runCatching { Base64.getDecoder().decode(s) }.getOrElse { throw SerializationException("base64") }
}
