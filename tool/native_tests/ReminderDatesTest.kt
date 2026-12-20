// Run alongside the production ReminderDates object, without an Android device.
fun main() {
    val now = Calendar.getInstance(java.util.TimeZone.getTimeZone("Asia/Tokyo"))
    now.set(2026, 11, 31, 18, 20, 42)
    val first = ReminderDates.next(now, 1260, false)
    check(first.get(Calendar.HOUR_OF_DAY) == 21 && first.get(Calendar.DAY_OF_MONTH) == 31)
    val skipped = ReminderDates.next(now, 1260, true)
    check(skipped.get(Calendar.YEAR) == 2027 && skipped.get(Calendar.DAY_OF_MONTH) == 1)
    check(ReminderDates.next(first, 1260, false).timeInMillis == skipped.timeInMillis)
    val dst = Calendar.getInstance(java.util.TimeZone.getTimeZone("America/New_York"))
    dst.set(2026, 2, 7, 21, 0, 0)
    dst.set(Calendar.MILLISECOND, 0)
    val next = ReminderDates.next(dst, 1260, false)
    check(next.get(Calendar.HOUR_OF_DAY) == 21 && next.timeInMillis - dst.timeInMillis == 23L*3600000)
    println("Kotlin: local time, skip, already due, year rollover and 23-hour DST day passed")
}
