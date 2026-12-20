package com.daitaina.oshaberinikki

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.system.Os
import android.system.OsConstants
import java.io.DataInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.UUID

/** Never open the original with SQLite, even for recovery. */
class LegacyStorage(private val context: Context) {
    var stage = "A10"
        private set

    private data class Stamp(val inode: Long, val size: Long, val digest: String)

    private fun snapshot(source: File): Map<String, Stamp> {
        val dir = source.parentFile!!
        val parents = dir.parentFile!!.list() ?: error("legacy_parent_unreadable")
        if (dir.name !in parents) return emptyMap()
        check(OsConstants.S_ISDIR(Os.lstat(dir.path).st_mode))
        val names = dir.list()?.toSet() ?: error("legacy_directory_unreadable")
        val result = linkedMapOf<String, Stamp>()
        for (suffix in listOf("", "-journal", "-wal", "-shm")) {
            val file = File(dir, source.name + suffix)
            if (file.name !in names) continue
            val stat = Os.lstat(file.path)
            check(OsConstants.S_ISREG(stat.st_mode) && stat.st_nlink == 1L)
            result[suffix] = Stamp(stat.st_ino, stat.st_size, fingerprint(file))
        }
        return result
    }

    fun read(): Map<String, String> {
        val snapshots = mutableListOf<Map<String, String>>()
        val originals = linkedMapOf<File, Map<String, Stamp>>()
        for ((name, table) in listOf("RKStorage" to "catalystLocalStorage", "AsyncStorage" to "Storage")) {
            stage = "A10"
            val source = context.getDatabasePath(name)
            val before = snapshot(source)
            originals[source] = before
            if (before.isEmpty()) continue
            stage = "A11"
            check((before[""]?.size ?: 0) > 0)
            check("-shm" !in before || "-wal" in before)
            // SQLite TRUNCATE leaves an ordinary empty file after commit.
            // An orphan or any nonempty journal must never be discarded.
            stage = "A12"
            before["-journal"]?.let { check(name == "RKStorage" && it.size == 0L) }
            stage = "A13"
            val scratch = File(context.cacheDir, "oshaberi-legacy-${UUID.randomUUID()}")
            check(scratch.mkdir())
            try {
                for ((suffix, stamp) in before) {
                    val file = File(source.path + suffix)
                    val copy = file.copyTo(File(scratch, file.name), overwrite = false)
                    check(copy.length() == stamp.size && fingerprint(copy) == stamp.digest)
                }
                stage = "A14"
                check(snapshot(source) == before)
                stage = "A15"
                val copy = File(scratch, name)
                val wal = File(copy.path + "-wal")
                if (wal.length() > 0) {
                    // SQLite may silently discard a truncated or foreign WAL.
                    val header = ByteArray(32)
                    copy.inputStream().use { check(it.read(header) == 32) }
                    check(header[18].toInt() == 2 && header[19].toInt() == 2)
                    val page = java.nio.ByteBuffer.wrap(header).getShort(16).toInt() and 65535
                    val size = if (page == 1) 65536 else page
                    verifyWal(wal, size)
                }
                // SHM is a disposable index. Rebuild it from the copied WAL.
                if ("-shm" in before) check(File(copy.path + "-shm").delete())
                val values = linkedMapOf<String, String>()
                SQLiteDatabase.openDatabase(copy.path, null,
                    SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
                    { error("legacy_copy_corrupt") }).use { db ->
                    db.beginTransactionNonExclusive()
                    try {
                        db.rawQuery("PRAGMA integrity_check", null).use {
                            check(it.moveToFirst() && it.getString(0) == "ok" && !it.moveToNext())
                        }
                        stage = "A16"
                        val count = android.database.DatabaseUtils.longForQuery(db, "SELECT count(*) FROM `$table`", null)
                        db.rawQuery("SELECT `key`, `value` FROM `$table`", null).use { cursor ->
                            while (cursor.moveToNext()) {
                                check(!cursor.isNull(0) && !cursor.isNull(1))
                                val key = cursor.getString(0)
                                check(!values.containsKey(key))
                                values[key] = cursor.getString(1)
                            }
                        }
                        check(values.size.toLong() == count)
                        db.setTransactionSuccessful()
                    } finally {
                        db.endTransaction()
                    }
                }
                snapshots.add(values)
            } finally {
                check(scratch.canonicalFile.parentFile == context.cacheDir.canonicalFile)
                scratch.deleteRecursively()
            }
        }
        stage = "A14"
        check(originals.all { (source, stamp) -> snapshot(source) == stamp })
        if (snapshots.isEmpty()) return emptyMap()
        stage = "A17"
        check(snapshots.all { it == snapshots.first() })
        return snapshots.first()
    }

    // Verify SQLite WAL checksums before opening the disposable copy. SQLite
    // itself can otherwise ignore damaged frames and return an older snapshot.
    private fun verifyWal(wal: File, size: Int) {
        check(size in 512..65536 && (size and (size - 1)) == 0)
        check((wal.length() - 32) % (size + 24) == 0L)
        DataInputStream(wal.inputStream().buffered()).use { input ->
            val header = ByteBuffer.allocate(32)
            input.readFully(header.array())
            val magic = header.getInt(0)
            check(magic in 0x377f0682..0x377f0683)
            check(header.getInt(4) == 3007000 && header.getInt(8) == size)
            val order = if (magic == 0x377f0682) ByteOrder.LITTLE_ENDIAN else ByteOrder.BIG_ENDIAN
            var a = 0
            var b = 0
            fun update(bytes: ByteArray, length: Int) {
                val words = ByteBuffer.wrap(bytes, 0, length).order(order)
                while (words.hasRemaining()) {
                    a += words.int + b
                    b += words.int + a
                }
            }
            update(header.array(), 24)
            check(a == header.getInt(24) && b == header.getInt(28))
            val frame = ByteBuffer.allocate(24)
            val page = ByteArray(size)
            var committed = false
            var left = wal.length() - 32
            while (left > 0) {
                input.readFully(frame.array())
                if (frame.getLong(8) != header.getLong(16)) {
                    // A WAL reset can retain older, recycled frames at its end.
                    check(committed && frame.getInt(8) == header.getInt(16) - 1)
                    break
                }
                check(frame.getInt(0) > 0)
                input.readFully(page)
                update(frame.array(), 8)
                update(page, size)
                check(a == frame.getInt(16) && b == frame.getInt(20))
                committed = frame.getInt(4) != 0
                left -= size + 24
            }
            check(committed || wal.length() == 32L)
        }
    }

    private fun fingerprint(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
