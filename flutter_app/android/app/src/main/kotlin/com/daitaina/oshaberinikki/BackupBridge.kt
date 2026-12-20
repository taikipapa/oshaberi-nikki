package com.daitaina.oshaberinikki

import android.app.Activity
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
    private var persist = false
    private fun fail(reply: MethodChannel.Result) = reply.error("backup", "Operation unavailable", null)

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method == "folder" || call.method == "read") {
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
                    "seal", "open" -> BackupCipher.transform(bytes, requireNotNull(call.argument<String>("password")),
                        call.method == "seal", android.os.Build.VERSION.SDK_INT < 26)
                    "write" -> write(Uri.parse(requireNotNull(call.argument<String>("folder"))), bytes)
                    else -> throw IllegalArgumentException()
                }
            }
        }
    }

    fun onResult(code: Int, result: Int, data: Intent?): Boolean {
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
        channel.setMethodCallHandler(null)
        pending?.success(null)
        pending = null
        worker.shutdown()
    }
}
