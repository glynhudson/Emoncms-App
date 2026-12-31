package org.emoncms.myapps

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Hardware-backed Android Keystore (AES-256-GCM) credential store shared between
 * the Flutter app (via MethodChannel) and native Android home screen widgets.
 */
object EmoncmsSecureStore {
    private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "org.emoncms.myapps.credentials_aes_v1"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val GCM_IV_LENGTH_BYTES = 12
    private const val GCM_TAG_LENGTH_BITS = 128

    private const val SECURE_PREFS = "emoncms_secure_credentials"
    private const val PAYLOAD_KEY = "encrypted_accounts_v1"

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) {
            return existing
        }
        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE,
        )
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun encrypt(plaintext: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decrypt(encoded: String): String? {
        return try {
            val combined = Base64.decode(encoded, Base64.NO_WRAP)
            if (combined.size <= GCM_IV_LENGTH_BYTES) return null
            val iv = combined.copyOfRange(0, GCM_IV_LENGTH_BYTES)
            val ciphertext = combined.copyOfRange(GCM_IV_LENGTH_BYTES, combined.size)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(
                Cipher.DECRYPT_MODE,
                getOrCreateSecretKey(),
                GCMParameterSpec(GCM_TAG_LENGTH_BITS, iv),
            )
            String(cipher.doFinal(ciphertext), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    sealed class ReadResult {
        data class Success(val credentials: Map<String, Map<String, String>>) : ReadResult()
        data class Failure(val reason: String) : ReadResult()
    }

    @Synchronized
    fun readAllCredentialsResult(context: Context): ReadResult {
        val prefs = context.getSharedPreferences(SECURE_PREFS, Context.MODE_PRIVATE)
        val encoded = prefs.getString(PAYLOAD_KEY, null) ?: return ReadResult.Success(emptyMap())
        if (encoded.isBlank()) return ReadResult.Success(emptyMap())
        val plaintext = decrypt(encoded)
            ?: return ReadResult.Failure("Failed to decrypt stored credentials")
        return try {
            val root = JSONObject(plaintext)
            val result = mutableMapOf<String, Map<String, String>>()
            val keys = root.keys()
            while (keys.hasNext()) {
                val accountId = keys.next()
                val obj = root.optJSONObject(accountId) ?: continue
                val map = mutableMapOf<String, String>()
                val apiKey = obj.optString("apiKey", "").trim()
                val writeApiKey = obj.optString("writeApiKey", "").trim()
                if (apiKey.isNotEmpty()) map["apiKey"] = apiKey
                if (writeApiKey.isNotEmpty()) map["writeApiKey"] = writeApiKey
                if (map.isNotEmpty()) {
                    result[accountId] = map
                }
            }
            ReadResult.Success(result)
        } catch (_: Exception) {
            ReadResult.Failure("Failed to parse stored credentials")
        }
    }

    @Synchronized
    fun readAllCredentials(context: Context): Map<String, Map<String, String>> {
        return when (val res = readAllCredentialsResult(context)) {
            is ReadResult.Success -> res.credentials
            is ReadResult.Failure -> emptyMap()
        }
    }

    @Synchronized
    fun writeAllCredentials(
        context: Context,
        credentials: Map<String, Map<String, String>>,
    ): Boolean {
        return try {
            val root = JSONObject()
            for ((accountId, creds) in credentials) {
                val apiKey = creds["apiKey"]?.trim().orEmpty()
                val writeApiKey = creds["writeApiKey"]?.trim().orEmpty()
                if (apiKey.isEmpty() && writeApiKey.isEmpty()) continue
                val entry = JSONObject().apply {
                    if (apiKey.isNotEmpty()) put("apiKey", apiKey)
                    if (writeApiKey.isNotEmpty()) put("writeApiKey", writeApiKey)
                }
                root.put(accountId, entry)
            }
            val encoded = encrypt(root.toString())
            context.getSharedPreferences(SECURE_PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(PAYLOAD_KEY, encoded)
                .commit()
        } catch (_: Exception) {
            false
        }
    }

    @Synchronized
    fun deleteAccountCredentials(context: Context, accountId: String): Boolean {
        val current = when (val res = readAllCredentialsResult(context)) {
            is ReadResult.Success -> res.credentials.toMutableMap()
            is ReadResult.Failure -> return false
        }
        return if (current.remove(accountId) != null) {
            writeAllCredentials(context, current)
        } else {
            true
        }
    }

    fun getApiKey(context: Context, accountId: String): String? {
        return readAllCredentials(context)[accountId]?.get("apiKey")?.takeIf { it.isNotBlank() }
    }
}
