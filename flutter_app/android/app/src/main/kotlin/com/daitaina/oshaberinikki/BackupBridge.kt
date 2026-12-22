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
    private companion object { val publicationLock = Any() }
    private var readSignal: CancellationSignal? = null
    private val readers = Executors.newFixedThreadPool(2)
    private val worker = Executors.newSingleThreadExecutor()
    private val resolver = activity.contentResolver
    private var pending: MethodChannel.Result? = null
    private val channel = MethodChannel(messenger, "com.daitaina.oshaberi/backup")
    private val folder = 13741
    private val file = 13742
    private val unlockCode = 13743
    private var recovery: MethodChannel.Result? = null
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
        val verifying = recovery === reply
        recovery = null
        signal = null
        if (!success || activity.isFinishing || activity.isDestroyed ||
            !activity.getSystemService(KeyguardManager::class.java).isDeviceSecure) {
            reply.success(null)
            return
        }
        if (verifying) reply.success(true) else run(reply) { requireNotNull(BackupVault.load(activity).password) }
    }

    private fun cancelChallenge() {
        val reply = challenge
        challenge = null
        recovery = null
        signal?.cancel()
        signal = null
        reply?.success(null)
    }

    @Suppress("DEPRECATION")
    private fun reveal(reply: MethodChannel.Result, verify: Boolean) {
        val lock = activity.getSystemService(KeyguardManager::class.java)
        if (challenge != null || !lock.isDeviceSecure) {
            reply.error("lock", "Device authentication unavailable", null)
            return
        }
        challenge = reply
        recovery = if (verify) reply else null
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val cancel = CancellationSignal()
                signal = cancel
                BiometricPrompt.Builder(activity)
                    .setTitle(if (verify) "日記を復元" else "バックアップのパスワードを表示")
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
                    "本人確認", if (verify) "日記を復元します" else "バックアップのパスワードを表示します"))
                activity.startActivityForResult(intent, unlockCode)
            }
        } catch (_: Exception) { finishChallenge(reply, false) }
    }

    private var persist = false
    private fun fail(reply: MethodChannel.Result) = reply.error("backup", "Operation unavailable", null)

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method == "reveal" || call.method == "authenticateRecovery") {
                reveal(reply, call.method == "authenticateRecovery")
            } else if (call.method == "cancelRead") {
                val old = readSignal
                readSignal = null
                if (old != null) worker.execute { old.cancel() }
                reply.success(null)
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
                if (call.method == "settle") return@run write(Uri.parse(requireNotNull(call.argument<String>("folder"))),
                    null, requireNotNull(call.argument<String>("request")), requireNotNull(call.argument<Boolean>("committed")))
                val bytes = requireNotNull(call.argument<ByteArray>("data"))
                when (call.method) {
                    "seal", "open" -> BackupCipher.transform(bytes, requireNotNull(call.argument<String>("password") ?: BackupVault.load(activity).password),
                        call.method == "seal", android.os.Build.VERSION.SDK_INT < 26)
                    "write" -> write(Uri.parse(requireNotNull(call.argument<String>("folder"))), bytes, call.argument<String>("request"))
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
        val cancellation = if (code == file) CancellationSignal().also { readSignal = it } else null
        run(reply, code == file) {
            require(uri.scheme == "content")
            if (code == folder) {
                require(DocumentsContract.isTreeUri(uri))
                if (remember) resolver.takePersistableUriPermission(uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                uri.toString()
            } else read(uri, requireNotNull(cancellation))
        }
        return true
    }

    private fun run(reply: MethodChannel.Result, reading: Boolean = false, action: () -> Any) {
        (if (reading) readers else worker).execute {
            try {
                val result = action()
                activity.runOnUiThread { reply.success(result) }
            } catch (e: Exception) {
                val code = when {
                    e is SaveFailure -> e.reason
                    e is SecurityException -> "access"
                    e is UnsupportedOperationException -> "unsupported"
                    generateSequence<Throwable>(e) { it.cause }.take(8).any {
                        it is android.system.ErrnoException && it.errno == android.system.OsConstants.ENOSPC
                    } -> "space"
                    else -> "backup"
                }
                activity.runOnUiThread { reply.error(code, "Operation unavailable", null) }
            }
        }
    }
    private fun name(uri: Uri, cancellation: CancellationSignal): String {
        val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null, cancellation)?.use {
            require(it.moveToFirst())
            it.getString(0)
        }
        require(name != null && name.endsWith(".oshaberi", true))
        return name
    }
    private fun read(uri: Uri, cancellation: CancellationSignal): ByteArray {
        name(uri, cancellation)
        val descriptor = requireNotNull(resolver.openAssetFileDescriptor(uri, "r", cancellation))
        return descriptor.use { asset -> asset.createInputStream().use { input ->
            cancellation.setOnCancelListener { runCatching { input.close() } }
            try {
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(65536)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    require(count > 0 && out.size() + count <= BackupCipher.limit)
                    out.write(buffer, 0, count)
                }
                cancellation.throwIfCanceled()
                out.toByteArray()
            } finally { cancellation.setOnCancelListener(null) }
        } }
    }
    private fun write(tree: Uri, bytes: ByteArray?, request: String?, committed: Boolean = false): String {
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree))
        if (bytes != null) {
            require(bytes.size in 53..BackupCipher.limit)
            val vault = BackupVault.load(activity)
            if (vault.protectedMode) {
                require(vault.password != null && bytes.copyOfRange(0, 4).contentEquals(byteArrayOf(79,83,72,78)))
            } else require(bytes[0].toInt() == 123)
        }
        // A generic SAF provider does not guarantee same-directory rename,
        // exact names or read-after-close. Limit writes to local device storage.
        if (tree.authority != "com.android.externalstorage.documents") throw SaveFailure("unsupported")
        val root = DocumentsContract.getTreeDocumentId(tree)
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, root)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, root)
        val receipt = android.util.AtomicFile(java.io.File(activity.noBackupFilesDir,
            "backup-" + digestOf(root.toByteArray())))
        val store = object : BackupFolder {
            override fun receipt(): SaveIntent? {
                if (!receipt.baseFile.exists() && !java.io.File(receipt.baseFile.path + ".bak").exists()) return null
                val fields = receipt.readFully().decodeToString().split('|')
                require(fields.size in 3..4 && UUID.fromString(fields[0]).toString() == fields[0])
                return SaveIntent(fields[0], fields[1].ifEmpty { null }, fields[2], fields.getOrNull(3)?.ifEmpty { null })
            }
            override fun remember(value: SaveIntent) {
                val stream = receipt.startWrite()
                try {
                    stream.write(listOf(value.token, value.before.orEmpty(), value.after, value.request.orEmpty()).joinToString("|").toByteArray())
                    stream.fd.sync()
                    receipt.finishWrite(stream)
                } catch (e: Exception) { receipt.failWrite(stream); throw e }
                if (receipt() != value) throw SaveFailure("verify")
            }

            private fun find(label: String): Uri? {
                var found: Uri? = null
                val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    OpenableColumns.DISPLAY_NAME, DocumentsContract.Document.COLUMN_FLAGS,
                    DocumentsContract.Document.COLUMN_MIME_TYPE)
                val cursor = resolver.query(children, projection, null, null, null) ?: throw SaveFailure("access")
                cursor.use {
                    if (it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                        it.extras.containsKey(DocumentsContract.EXTRA_ERROR)) throw SaveFailure("unsupported")
                    while (it.moveToNext()) {
                        val display = it.getString(1) ?: throw SaveFailure("unsupported")
                        val normalized = java.text.Normalizer.normalize(display, java.text.Normalizer.Form.NFC)
                        if (!normalized.equals(label, ignoreCase = true)) continue
                        if (found != null || display != label || it.getString(3) == DocumentsContract.Document.MIME_TYPE_DIR)
                            throw SaveFailure("conflict")
                        val required = DocumentsContract.Document.FLAG_SUPPORTS_RENAME or DocumentsContract.Document.FLAG_SUPPORTS_DELETE
                        if (it.getInt(2) and required != required) throw SaveFailure("unsupported")
                        found = DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
                    }
                }
                return found
            }

            override fun hash(name: String): String? {
                val uri = find(name) ?: return null
                val md = java.security.MessageDigest.getInstance("SHA-256")
                requireNotNull(resolver.openInputStream(uri)).use { input ->
                    val buffer = ByteArray(65536)
                    var total = 0
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (count == 0 || total + count > BackupCipher.limit) throw SaveFailure("conflict")
                        total += count
                        md.update(buffer, 0, count)
                    }
                }
                return md.digest().joinToString("") { "%02x".format(it) }
            }

            override fun create(name: String, bytes: ByteArray) {
                val uri = DocumentsContract.createDocument(resolver, parent, "application/octet-stream", name)
                    ?: throw SaveFailure("unsupported")
                try {
                    if (find(name) != uri) throw SaveFailure("unsupported")
                    val descriptor = resolver.openFileDescriptor(uri, "w") ?: throw SaveFailure("access")
                    android.os.ParcelFileDescriptor.AutoCloseOutputStream(descriptor).use {
                        it.write(bytes)
                        it.flush()
                        it.fd.sync()
                    }
                    if (hash(name) != digestOf(bytes)) throw SaveFailure("verify")
                } catch (e: Exception) {
                    // Leave an unverified partial document untouched. A retry uses a new UUID.
                    throw e
                }
            }
            override fun rename(from: String, to: String) {
                val source = find(from) ?: throw SaveFailure("verify")
                if (find(to) != null) throw SaveFailure("conflict")
                val moved = DocumentsContract.renameDocument(resolver, source, to) ?: throw SaveFailure("unsupported")
                if (find(to) != moved) {
                    // Local SAF may append a suffix if a competing writer won.
                    if (find(from) == null) DocumentsContract.renameDocument(resolver, moved, from)
                    throw SaveFailure("conflict")
                }
            }
            override fun remove(name: String) {
                val target = find(name) ?: throw SaveFailure("verify")
                if (!DocumentsContract.deleteDocument(resolver, target)) throw SaveFailure("interrupted")
            }
        }
        return synchronized(publicationLock) {
            val tx = BackupTransaction(store)
            if (bytes == null) {
                tx.settle(requireNotNull(request), committed)
                BackupTransaction.title
            } else tx.save(bytes, request)
        }
    }
    fun dispose() {
        cancelChallenge()
        secure(false)
        channel.setMethodCallHandler(null)
        pending?.success(null)
        pending = null
        readers.shutdownNow()
        worker.shutdown()
    }
}
