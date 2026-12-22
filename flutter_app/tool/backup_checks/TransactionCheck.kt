package com.daitaina.oshaberinikki

private class Tree : BackupFolder {
    val files = mutableMapOf<String, ByteArray>()
    var journal: SaveIntent? = null
    var fail = ""
    var crash = ""
    private fun event(point: String) {
        if (point == crash) throw InterruptedError()
        if (point == fail) {
            fail = ""
            throw SaveFailure(point)
        }
    }
    override fun receipt() = journal
    override fun remember(value: SaveIntent) { event("receipt"); journal = value }
    override fun hash(name: String): String? {
        event("access")
        if (name == BackupTransaction.title && journal?.let { files.containsKey(it.previous) } == true &&
            files.containsKey(name)) event("readback")
        return files[name]?.let { digestOf(it) }
    }
    override fun create(name: String, bytes: ByteArray) {
        event("space")
        check(name !in files)
        files[name] = bytes.copyOf()
        event("staged")
    }
    override fun rename(from: String, to: String) {
        event("rename")
        check(to !in files)
        files[to] = checkNotNull(files.remove(from))
        event(if (to == BackupTransaction.title) "published" else "moved")
    }
    override fun remove(name: String) { event("remove"); checkNotNull(files.remove(name)) }
}
private class InterruptedError : Error()

fun main() {
    val title = BackupTransaction.title
    val old = ByteArray(71) { 1 }
    val next = ByteArray(153) { 2 }
    val legacy = "Oshaberi-52e63f0a-4653-4482-a852-e90064938f8e.oshaberi"
    for (point in listOf("receipt", "space", "access", "staged", "rename", "moved", "published", "readback", "remove")) {
        val tree = Tree()
        tree.files[legacy] = old
        val tx = BackupTransaction(tree)
        check(tx.save(old) == title)
        tree.fail = point
        check(runCatching { tx.save(next) }.isFailure)
        check(tree.files[title]!!.contentEquals(old))
        check(tree.files.size == 2)
        check(tree.files[legacy] === old)
        repeat(3) { check(tx.save(next) == title) }
        check(tree.files.size == 2 && tree.files[title]!!.contentEquals(next))
        println("rollback and retry: $point")
    }
    for (point in listOf("staged", "moved", "published", "remove")) {
        val tree = Tree()
        BackupTransaction(tree).save(old)
        tree.crash = point
        check(runCatching { BackupTransaction(tree).save(next) }.exceptionOrNull() is InterruptedError)
        check(tree.files.values.any { it.contentEquals(old) })
        tree.crash = ""
        BackupTransaction(tree).save(next)
        check(tree.files.size == 1 && tree.files[title]!!.contentEquals(next))
        println("restart: $point")
    }
    for (point in listOf("staged","moved","published","partial","committed","late","first")) {
        val disk=Tree()
        val initial=BackupTransaction(disk)
        if (point!="first") initial.save(old)
        disk.crash=point
        runCatching { initial.save(next,"test") }
        disk.crash=""
        val plan=checkNotNull(disk.journal)
        if(point=="partial") {
            disk.files[title]=checkNotNull(disk.files.remove(plan.previous))
            disk.files[plan.stage]=next.copyOf(7)
        }
        val restart=BackupTransaction(disk)
        repeat(2) { restart.settle("test",point=="committed") }
        if(point=="first") check(title !in disk.files)
        else check(disk.files[title]!!.contentEquals(if(point=="committed") next else old))
        restart.save(next,"retry")
        restart.settle("retry",true)
        check(disk.files[title]!!.contentEquals(next))
        if(point=="partial") check(disk.files[plan.stage]!!.size==7)
        println("journal restart and retry: $point")
    }
    val tree = Tree()
    tree.files[title] = old
    check(runCatching { BackupTransaction(tree).save(next) }.isFailure)
    check(tree.files[title] === old)
    tree.files.clear()
    BackupTransaction(tree).save(next)
    tree.files[title] = old
    check(runCatching { BackupTransaction(tree).save(next) }.isFailure)
    check(tree.files[title] === old)
    println("foreign file and external edit preserved")
}
