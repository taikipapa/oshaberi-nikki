package com.daitaina.oshaberinikki

import java.security.MessageDigest
import java.util.UUID

internal class SaveFailure(val reason: String) : Exception(reason)

internal fun digestOf(bytes: ByteArray) =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

// Persist the intent before touching the tree. Never infer ownership from a
// filename, header, extension or a provider's successful return alone.
internal data class SaveIntent(val token: String, val before: String?, val after: String, val request: String? = null) {
    val stage get() = "Oshaberi-${token}.pending"
    val previous get() = "Oshaberi-${token}.previous.oshaberi"
}

internal interface BackupFolder {
    fun receipt(): SaveIntent?
    fun remember(value: SaveIntent)
    fun hash(name: String): String?
    fun create(name: String, bytes: ByteArray)
    fun rename(from: String, to: String)
    fun remove(name: String)
}

internal class BackupTransaction(private val folder: BackupFolder) {
    companion object { const val title = "おしゃべり日記.oshaberi" }

    private fun verify(name: String, expected: String?) {
        if (folder.hash(name) != expected) throw SaveFailure("verify")
    }

    private fun move(from: String, to: String, hash: String) {
        verify(from, hash)
        verify(to, null)
        folder.rename(from, to)
        verify(to, hash)
        verify(from, null)
    }

    private fun discard(name: String, hash: String) {
        verify(name, hash)
        folder.remove(name)
        verify(name, null)
    }

    private fun recover(intent: SaveIntent) {
        val previous = folder.hash(intent.previous)
        val current = folder.hash(title)
        if (previous != null) {
            if (previous != intent.before) throw SaveFailure("conflict")
            when (current) {
                null -> move(intent.previous, title, previous)
                intent.after -> discard(intent.previous, previous)
                else -> throw SaveFailure("conflict")
            }
        }
        val stage = folder.hash(intent.stage)
        if (stage != null) {
            // A partial or externally replaced stage is never safe to delete.
            if (stage == intent.after) discard(intent.stage, stage)
        }
    }

    fun settle(request: String, committed: Boolean) {
        val plan = folder.receipt()
        if (committed && plan != null && plan.request == "+" + request) {
            verify(title, plan.after)
            return
        }
        if (plan?.request != request) {
            if (committed) throw SaveFailure("verify")
            return
        }
        val current = folder.hash(title)
        val previous = folder.hash(plan.previous)
        if (committed) {
            verify(title, plan.after)
            if (previous != null) {
                if (previous != plan.before) throw SaveFailure("conflict")
                discard(plan.previous, previous)
            }
        } else {
            if (previous != null && previous != plan.before) throw SaveFailure("conflict")
            if (current == plan.after && (previous != null || plan.before == null)) {
                move(title, plan.stage, plan.after)
            }
            if (previous != null) move(plan.previous, title, previous)
            verify(title, plan.before)
        }
        if (folder.hash(plan.stage) == plan.after) discard(plan.stage, plan.after)
        // Narrow ownership to the one verified fixed file.
        val kept = if (committed) plan.after else plan.before
        folder.remember(SaveIntent(UUID.randomUUID().toString(), null, kept.orEmpty(), if (committed) "+" + request else null))
    }

    fun save(bytes: ByteArray, request: String? = null): String {
        val last = folder.receipt()
        if (last?.request != null && !last.request.startsWith("+")) throw SaveFailure("interrupted")
        if (last != null) recover(last)
        val old = folder.hash(title)
        if (old != null && (last == null || (old != last.after && old != last.before))) {
            throw SaveFailure("conflict")
        }
        val plan = SaveIntent(UUID.randomUUID().toString(), old, digestOf(bytes), request)
        verify(plan.stage, null)
        verify(plan.previous, null)
        folder.remember(plan)
        try {
            folder.create(plan.stage, bytes)
            verify(plan.stage, plan.after)
            if (old != null) move(title, plan.previous, old)
            move(plan.stage, title, plan.after)
            if (old != null && request == null) discard(plan.previous, old)
        } catch (failure: Exception) {
            // If the provider lost access, keep the old, restorable sibling
            // and the durable intent. Retry recovery before the next write.
            try {
                if (old != null && folder.hash(plan.previous) == old) {
                    if (folder.hash(title) == plan.after) move(title, plan.stage, plan.after)
                    if (folder.hash(title) == null) move(plan.previous, title, old)
                }
                if (folder.hash(plan.stage) == plan.after) discard(plan.stage, plan.after)
            } catch (_: Exception) { throw SaveFailure("interrupted") }
            throw failure
        }
        return title
    }
}
