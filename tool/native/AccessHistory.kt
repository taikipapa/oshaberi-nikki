package com.daitaina.oshaberinikki

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Authenticated, non-exportable installation key. Neither diary data nor
// backups contain this record. Keep all operations on the activity's reader.
object AccessHistory {
    private const val alias = "oshaberi.access.v1"
    private fun key(alias: String, create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        check(create)
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return generator.generateKey()
    }

    fun access(context: Context, read: Boolean, value: String?): String? =
        record(context, alias, "access-v1", read, value)

    fun backup(context: Context, value: String?): String? =
        record(context, "oshaberi.backup.v1", "backup-vault-v1", value == null, value)

    @Synchronized
    private fun record(context: Context, alias: String, name: String, read: Boolean, value: String?): String? {
        val file = AtomicFile(File(context.noBackupFilesDir, name))
        if (!read && value == null) { file.delete(); return null }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (read) {
            val data = try { file.readFully() } catch (_: java.io.FileNotFoundException) { return null }
            require(data.size in 29..8192)
            cipher.init(Cipher.DECRYPT_MODE, key(alias, false), GCMParameterSpec(128, data, 0, 12))
            return String(cipher.doFinal(data, 12, data.size - 12), Charsets.UTF_8)
        }
        cipher.init(Cipher.ENCRYPT_MODE, key(alias, true))
        require(cipher.iv.size == 12)
        val data = cipher.iv + cipher.doFinal(requireNotNull(value).toByteArray())
        val out = file.startWrite()
        try {
            out.write(data)
            file.finishWrite(out)
        } catch (e: Exception) {
            file.failWrite(out)
            throw e
        }
        check(file.readFully().contentEquals(data))
        return null
    }
}
