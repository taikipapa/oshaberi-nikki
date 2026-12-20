package com.daitaina.oshaberinikki

import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.view.WindowManager
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.Executors

class BackupBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val worker = Executors.newSingleThreadExecutor()
    private val resolver = activity.contentResolver
    private var pending: MethodChannel.Result? = null
    private val channel = MethodChannel(messenger, "com.daitaina.oshaberi/backup")
    private val folder = 13741
    private val file = 13742
    private val unlockCode = 13743
    private var challenge: MethodChannel.Result? = null
    private var signal: CancellationSignal? = null
    private var secureAdded = false
    private fun secure(enable: Boolean) {
        val window = activity.window
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        if (enable && window.attributes.flags and flag == 0) {
            window.addFlags(flag)
            secureAdded = true
        } else if (!enable && secureAdded) {
            window.clearFlags(flag)
            secureAdded = false
        }
    }

    private fun finishChallenge(reply: MethodChannel.Result, success: Boolean) {
        if (challenge !== reply) return
        challenge = null
        signal = null
        if (!success || activity.isFinishing || activity.isDestroyed ||
            !activity.getSystemService(KeyguardManager::class.java).isDeviceSecure) {
            reply.success(null)
            return
        }
        run(reply) { requireNotNull(BackupVault.load(activity).password) }
    }

    private fun cancelChallenge() {
        val reply = challenge
        challenge = null
        signal?.cancel()
        signal = null
        reply?.success(null)
    }

    @Suppress("DEPRECATION")
    private fun reveal(reply: MethodChannel.Result) {
        val lock = activity.getSystemService(KeyguardManager::class.java)
        if (challenge != null || !lock.isDeviceSecure) {
            reply.error("lock", "Device authentication unavailable", null)
            return
        }
        challenge = reply
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val cancel = CancellationSignal()
                signal = cancel
                BiometricPrompt.Builder(activity)
                    .setTitle("バックアップのパスワードを表示")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build().authenticate(cancel, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) =
                            finishChallenge(reply, true)
                        override fun onAuthenticationError(code: Int, message: CharSequence) =
                            finishChallenge(reply, false)
                    })
            } else {
                val intent = requireNotNull(lock.createConfirmDeviceCredentialIntent(
                    "本人確認", "バックアップのパスワードを表示します"))
                activity.startActivityForResult(intent, unlockCode)
            }
        } catch (_: Exception) { finishChallenge(reply, false) }
    }

    private var persist = false
    private fun fail(reply: MethodChannel.Result) = reply.error("backup", "Operation unavailable", null)

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method == "reveal") {
                reveal(reply)
            } else if (call.method == "cancelReveal") {
                cancelChallenge()
                reply.success(null)
            } else if (call.method == "secureWindow") {
                secure(call.arguments == true)
                reply.success(null)
            } else if (call.method == "policy" || call.method == "setPassword" || call.method == "setProtection") {
                run(reply) {
                    var vault = BackupVault.load(activity)
                    if (call.method == "setPassword") {
                        val secret = call.arguments as String
                        require(secret.toByteArray().size in 12..1024)
                        vault = BackupVault(true, secret)
                        vault.save(activity)
                    } else if (call.method == "setProtection") {
                        vault = vault.copy(protectedMode = call.arguments as Boolean)
                        vault.save(activity)
                    }
                    vault.status()
                }
            } else if (call.method == "folder" || call.method == "read") {
                if (pending != null) { fail(reply); return@setMethodCallHandler }
                val directory = call.method == "folder"
                persist = directory && call.arguments == true
                val intent = if (directory) Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                } else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                pending = reply
                try { activity.startActivityForResult(intent, if (directory) folder else file) }
                catch (_: Exception) { pending = null; fail(reply) }
            } else run(reply) {
                val bytes = requireNotNull(call.argument<ByteArray>("data"))
                when (call.method) {
                    "seal", "open" -> BackupCipher.transform(bytes, requireNotNull(call.argument<String>("password") ?: BackupVault.load(activity).password),
                        call.method == "seal", android.os.Build.VERSION.SDK_INT < 26)
                    "write" -> write(Uri.parse(requireNotNull(call.argument<String>("folder"))), bytes)
                    else -> throw IllegalArgumentException()
                }
            }
        }
    }

    fun onResult(code: Int, result: Int, data: Intent?): Boolean {
        if (code == unlockCode) {
            challenge?.let { finishChallenge(it, result == Activity.RESULT_OK) }
            return true
        }
        if (code != folder && code != file) return false
        val reply = pending ?: return true
        pending = null
        val uri = data?.data
        if (result != Activity.RESULT_OK || uri == null) { reply.success(null); return true }
        val remember = persist
        run(reply) {
            require(uri.scheme == "content")
            if (code == folder) {
                require(DocumentsContract.isTreeUri(uri))
                if (remember) resolver.takePersistableUriPermission(uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                uri.toString()
            } else read(uri)
        }
        return true
    }

    private fun run(reply: MethodChannel.Result, action: () -> Any) {
        worker.execute {
            try {
                val result = action()
                activity.runOnUiThread { reply.success(result) }
            } catch (_: Exception) { activity.runOnUiThread { fail(reply) } }
        }
    }
    private fun name(uri: Uri): String {
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            require(it.moveToFirst())
            it.getString(0)
        }
        require(name != null && name.endsWith(".oshaberi", true))
        return name
    }
    private fun read(uri: Uri): ByteArray {
        name(uri)
        return requireNotNull(resolver.openInputStream(uri)).use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(count > 0 && out.size() + count <= BackupCipher.limit)
                out.write(buffer, 0, count)
            }
            out.toByteArray()
        }
    }
    private fun write(tree: Uri, bytes: ByteArray): String {
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree) && bytes.size in 53..BackupCipher.limit)
        val vault = BackupVault.load(activity)
        if (vault.protectedMode) {
            require(vault.password != null && bytes.copyOfRange(0, 4).contentEquals(byteArrayOf(79,83,72,78)))
        } else require(bytes[0].toInt() == 123)
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val label = "Oshaberi-${UUID.randomUUID()}.oshaberi"
        val uri = requireNotNull(DocumentsContract.createDocument(resolver, parent, "application/octet-stream", label))
        val actual = name(uri)
        require(actual == label)
        requireNotNull(resolver.openOutputStream(uri, "w")).use { it.write(bytes); it.flush() }
        check(read(uri).contentEquals(bytes))
        return actual
    }
    fun dispose() {
        cancelChallenge()
        secure(false)
        channel.setMethodCallHandler(null)
        pending?.success(null)
        pending = null
        worker.shutdown()
    }
}
