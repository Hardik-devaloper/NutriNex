package com.gymmane.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Android Keystore-backed AES-256-GCM encrypted storage for NutriScan AI credentials.
 * Stores encrypted ciphertext in `nutriscan_encrypted_auth` SharedPreferences and
 * purges any legacy plaintext entries from `nutriscan_isolated_auth`.
 */
object NutriSecureAuthStore {
    private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
    private const val KEY_ALIAS = "nutriscan_auth_master_key_v1"
    private const val ENCRYPTED_PREFS = "nutriscan_encrypted_auth"
    private const val LEGACY_PREFS = "nutriscan_isolated_auth"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val GCM_IV_LENGTH = 12
    private const val GCM_TAG_BITS = 128

    private fun getOrCreateMasterKey(): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val existing = (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)?.secretKey
        if (existing != null) return existing

        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .build()
        keyGen.init(spec)
        return keyGen.generateKey()
    }

    private fun encrypt(keyName: String, plaintext: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateMasterKey())
        cipher.updateAAD(keyName.toByteArray(Charsets.UTF_8))
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decrypt(keyName: String, encoded: String): String? {
        return try {
            val combined = Base64.decode(encoded, Base64.NO_WRAP)
            if (combined.size <= GCM_IV_LENGTH) return null
            val iv = combined.copyOfRange(0, GCM_IV_LENGTH)
            val ciphertext = combined.copyOfRange(GCM_IV_LENGTH, combined.size)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateMasterKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
            cipher.updateAAD(keyName.toByteArray(Charsets.UTF_8))
            String(cipher.doFinal(ciphertext), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    private fun migrateLegacyIfPresent(context: Context, keyName: String) {
        val legacy = context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE)
        if (!legacy.contains(keyName)) return
        val plain = legacy.getString(keyName, null)
        if (plain != null) {
            write(context, keyName, plain)
        }
        legacy.edit().remove(keyName).apply()
    }

    @Synchronized
    fun read(context: Context, keyName: String): String? {
        migrateLegacyIfPresent(context, keyName)
        val prefs = context.getSharedPreferences(ENCRYPTED_PREFS, Context.MODE_PRIVATE)
        val encoded = prefs.getString(keyName, null) ?: return null
        val decrypted = decrypt(keyName, encoded)
        if (decrypted == null) {
            prefs.edit().remove(keyName).apply()
        }
        return decrypted
    }

    @Synchronized
    fun write(context: Context, keyName: String, value: String?) {
        val prefs = context.getSharedPreferences(ENCRYPTED_PREFS, Context.MODE_PRIVATE)
        val legacy = context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE)
        if (legacy.contains(keyName)) {
            legacy.edit().remove(keyName).apply()
        }
        if (value == null) {
            prefs.edit().remove(keyName).apply()
            return
        }
        val encoded = encrypt(keyName, value)
        prefs.edit().putString(keyName, encoded).apply()
    }

    @Synchronized
    fun delete(context: Context, keyName: String) {
        context.getSharedPreferences(ENCRYPTED_PREFS, Context.MODE_PRIVATE).edit().remove(keyName).apply()
        context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).edit().remove(keyName).apply()
    }

    @Synchronized
    fun clear(context: Context) {
        context.getSharedPreferences(ENCRYPTED_PREFS, Context.MODE_PRIVATE).edit().clear().apply()
        context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).edit().clear().apply()
    }
}
