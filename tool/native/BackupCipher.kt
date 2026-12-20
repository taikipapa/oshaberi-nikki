package com.daitaina.oshaberinikki

import java.security.SecureRandom
import org.bouncycastle.crypto.digests.SHA256Digest
import org.bouncycastle.crypto.generators.PKCS5S2ParametersGenerator
import org.bouncycastle.crypto.params.KeyParameter
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

object BackupCipher {
    const val limit = 32 * 1024 * 1024
    private val prefix = byteArrayOf(79, 83, 72, 78, 1)
    fun transform(input: ByteArray, password: String, seal: Boolean, legacy: Boolean): ByteArray {
        require(password.toByteArray().size in 12..1024)
        require(if (seal) input.size in 1..(limit - 52) else input.size in 53..limit)
        val header = if (seal) {
            prefix + byteArrayOf(1, 0, 0) + ByteArray(28).also { SecureRandom().nextBytes(it) }
        } else input.copyOfRange(0, 36)
        require(header.copyOfRange(0, 5).contentEquals(prefix) && header[5].toInt() == 1 &&
            header[6].toInt() == 0 && header[7].toInt() == 0)
        val salt = header.copyOfRange(8, 24)
        // JCA exposes this factory on API 26+. The interoperable lightweight
        // implementation on 24–25 uses the same KDF, without a provider install.
        val raw = if (legacy) {
            val utf8 = password.toByteArray()
            try {
                val generator = PKCS5S2ParametersGenerator(SHA256Digest())
                generator.init(utf8, salt, 600000)
                (generator.generateDerivedParameters(256) as KeyParameter).key
            } finally { utf8.fill(0) }
        } else {
            val chars = password.toCharArray()
            val spec = PBEKeySpec(chars, salt, 600000, 256)
            chars.fill(0.toChar())
            try {
                SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
            } finally { spec.clearPassword() }
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        try {
            cipher.init(if (seal) Cipher.ENCRYPT_MODE else Cipher.DECRYPT_MODE,
                SecretKeySpec(raw, "AES"), GCMParameterSpec(128, header, 24, 12))
        } finally { raw.fill(0) }
        cipher.updateAAD(header)
        return if (seal) header + cipher.doFinal(input) else cipher.doFinal(input, 36, input.size - 36)
    }
}
