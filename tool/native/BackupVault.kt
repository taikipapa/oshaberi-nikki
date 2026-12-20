package com.daitaina.oshaberinikki

import android.content.Context
import org.json.JSONObject

// Stored as one authenticated record in noBackupFilesDir, under a dedicated
// installation-scoped Android Keystore alias separate from subscriptions.
data class BackupVault(val protectedMode: Boolean = true, val password: String? = null) {
    override fun toString() = "BackupVault(redacted)"
    fun status() = mapOf("protected" to protectedMode, "saved" to (password != null))
    fun save(context: Context) {
        val json = JSONObject().put("protected", protectedMode).put("password", password)
        AccessHistory.backup(context, json.toString())
        check(load(context) == this)
    }

    companion object {
        fun load(context: Context): BackupVault {
            val raw = AccessHistory.backup(context, null) ?: return BackupVault()
            val json = JSONObject(raw)
            return BackupVault(json.get("protected") as Boolean,
                if (json.has("password")) json.getString("password") else null)
        }
    }
}
