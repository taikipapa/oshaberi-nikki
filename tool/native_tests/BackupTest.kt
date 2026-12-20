import com.daitaina.oshaberinikki.BackupCipher
import java.io.File

fun main(args: Array<String>) {
    val password = requireNotNull(readLine())
    val original = "おしゃべり日記 0点 📝".toByteArray()
    val swift = File(args[0], "swift.oshaberi").readBytes()
    for (legacy in listOf(false, true)) {
        check(BackupCipher.transform(swift, password, false, legacy).contentEquals(original))
        val sealed = BackupCipher.transform(original, password, true, legacy)
        check(!swift.contentEquals(sealed))
        File(args[0], "android-$legacy.oshaberi").writeBytes(sealed)
        sealed[36] = (sealed[36].toInt() xor 1).toByte()
        check(runCatching { BackupCipher.transform(sealed, password, false, legacy) }.isFailure)
    }
    check(runCatching { BackupCipher.transform(swift, password + "x", false, false) }.isFailure)
    println("JCA and API 24–25 fallback: Swift import, ciphertext modification and incorrect password passed")
}
