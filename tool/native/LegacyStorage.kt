package com.daitaina.oshaberinikki

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.io.File
import java.security.MessageDigest
import java.util.UUID

/** Copy DB/WAL/SHM to our own scratch before SQLite opens it; source is never
 * opened by SQLite and can never be repaired, checkpointed or deleted here. */
class LegacyStorage(private val context: Context) {
    fun read(): Map<String, String> {
        val snapshots = mutableListOf<Map<String, String>>()
        for ((name, table) in listOf("RKStorage" to "catalystLocalStorage", "AsyncStorage" to "Storage")) {
            val source = context.getDatabasePath(name)
            if (!source.exists()) {
                check(!File(source.path + "-wal").exists() && !File(source.path + "-shm").exists()) { "orphan_database_sidecar" }
                continue
            }
            val files = listOf(source, File(source.path + "-wal"), File(source.path + "-shm"))
            // Android's /data/user/0 and /data/data may be OS aliases.
            // Resolve the parent, while rejecting a redirected DB/sidecar itself.
            val parent = source.parentFile!!.canonicalFile
            check(files.all { !it.exists() || (it.isFile && it.canonicalFile == File(parent, it.name)) }) { "invalid_database_file" }
            val before = files.associate { it.name to fingerprint(it) }
            val scratch = File(context.cacheDir, "oshaberi-legacy-${UUID.randomUUID()}")
            check(scratch.mkdir()) { "scratch_unavailable" }
            try {
                files.filter { it.exists() }.forEach { it.copyTo(File(scratch, it.name), overwrite = false) }
                check(files.associate { it.name to fingerprint(it) } == before) { "legacy_changed" }
                val db = SQLiteDatabase.openDatabase(File(scratch, name).path, null,
                    SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS)
                val values = linkedMapOf<String, String>()
                db.use { database ->
                    database.beginTransactionNonExclusive()
                    try {
                        database.rawQuery("SELECT `key`, `value` FROM `$table`", null).use { cursor ->
                            while (cursor.moveToNext()) {
                                check(!cursor.isNull(0) && !cursor.isNull(1)) { "invalid_legacy_row" }
                                val key = cursor.getString(0)
                                check(!values.containsKey(key)) { "duplicate_legacy_key" }
                                values[key] = cursor.getString(1)
                            }
                        }
                        database.setTransactionSuccessful()
                    } finally { database.endTransaction() }
                }
                check(files.associate { it.name to fingerprint(it) } == before) { "legacy_changed" }
                snapshots.add(values)
            } finally {
                check(scratch.canonicalFile.parentFile == context.cacheDir.canonicalFile) { "scratch_identity" }
                scratch.deleteRecursively()
            }
        }
        if (snapshots.isEmpty()) return emptyMap()
        check(snapshots.all { it == snapshots.first() }) { "conflicting_legacy_stores" }
        return snapshots.first()
    }
    private fun fingerprint(file: File): String? {
        if (!file.exists()) return null
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) { val count = input.read(buffer); if (count < 0) break; digest.update(buffer, 0, count) }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
