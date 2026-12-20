package com.daitaina.oshaberinikki

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.os.Build
import com.google.android.play.core.review.ReviewManagerFactory
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

class DiaryPrompts(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.daitaina.oshaberi/prompts")
    private var permission: MethodChannel.Result? = null
    private var ready = false
    private var pending = false
    private var disposed = false
    private fun active() = !disposed && !activity.isFinishing && !activity.isDestroyed &&
        activity.hasWindowFocus() && !activity.isChangingConfigurations

    @Suppress("DEPRECATION")
    private fun available(): Boolean = try {
        active() && activity.packageManager.getApplicationInfo("com.android.vending", 0).enabled
    } catch (_: Exception) { false }

    init {
        receive(activity.intent)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "ready" -> { ready = true; result.success(pending); pending = false }
                    "authorized" -> result.success(DailyReminder.allowed(activity))
                    "authorize" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (permission != null) { result.success(false); return@setMethodCallHandler }
                            permission = result
                            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7431)
                        } else result.success(DailyReminder.allowed(activity))
                    }
                    "schedule" -> result.success(DailyReminder.update(activity, call.arguments as Map<*, *>))
                    "reviewAvailable" -> result.success(available())
                    "review" -> {
                        if (!available()) { result.success(false); return@setMethodCallHandler }
                        val manager = ReviewManagerFactory.create(activity)
                        manager.requestReviewFlow().addOnCompleteListener { task ->
                            if (!task.isSuccessful || !active()) { result.success(false); return@addOnCompleteListener }
                            channel.invokeMethod("canReview", null, object : MethodChannel.Result {
                                override fun success(value: Any?) {
                                    if (value != true || !active()) { result.success(false); return }
                                    try {
                                        manager.launchReviewFlow(activity, task.result)
                                        result.success(true)
                                    } catch (_: Exception) { result.success(false) }
                                }
                                override fun error(code: String, message: String?, details: Any?) = result.success(false)
                                override fun notImplemented() = result.success(false)
                            })
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                if (permission === result) permission = null
                result.success(false)
            }
        }
    }
    fun receive(intent: Intent?) {
        if (intent?.action != DailyReminder.OPEN) return
        intent.action = Intent.ACTION_MAIN
        if (ready) channel.invokeMethod("home", null) else pending = true
    }
    fun permissions(code: Int) {
        if (code != 7431) return
        permission?.success(DailyReminder.allowed(activity))
        permission = null
    }
    fun dispose() {
        disposed = true
        permission?.success(false)
        permission = null
        channel.setMethodCallHandler(null)
    }
}

class DailyReminder : BroadcastReceiver() {
    companion object {
        const val OPEN = "com.daitaina.oshaberinikki.DAILY_HOME"
        private const val FIRE = "com.daitaina.oshaberinikki.DAILY_FIRE"
        private const val ID = 7521
        private const val CHANNEL = "diary_reminder"
        private fun prefs(c: Context) = c.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
        private fun day(now: Calendar) = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now.time)
        private fun manager(c: Context) = c.getSystemService(NotificationManager::class.java)
        fun allowed(c: Context): Boolean = manager(c).areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 26 || manager(c).getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)

        fun update(c: Context, plan: Map<*, *>): Boolean {
            val enabled = plan["enabled"] == true
            val settings = prefs(c).edit()
            if (!enabled) settings.clear()
            else settings.putBoolean("enabled", true)
                .putInt("minute", (plan["minute"] as Number).toInt())
                .putString("skip", plan["skip"] as String)
                .putString("body", plan["body"] as String)
                .putLong("until", (plan["until"] as? Number)?.toLong() ?: Long.MAX_VALUE)
                .putString("fallback", plan["fallback"] as? String)
            if (!settings.commit()) return false
            if (!enabled || plan["skip"] == day(Calendar.getInstance())) manager(c).cancel(ID)
            schedule(c)
            return !enabled || allowed(c)
        }

        // Inexact local alarms need no exact-alarm entitlement. Recompute each
        // wall-clock occurrence, including after DST, reboot and timezone changes.
        private fun schedule(c: Context) {
            val p = prefs(c)
            val alarm = c.getSystemService(AlarmManager::class.java)
            val intent = Intent(c, DailyReminder::class.java).setAction(FIRE)
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            if (!p.getBoolean("enabled", false)) {
                alarm.cancel(PendingIntent.getBroadcast(c, ID, intent, flags))
                return
            }
            val now = Calendar.getInstance()
            val minute = p.getInt("minute", 1260)
            val target = ReminderDates.next(now, minute,
                p.getString("skip","") == day(now) || p.getString("sent","") == day(now))
            intent.putExtra("day", day(target)).putExtra("minute", minute)
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, target.timeInMillis,
                PendingIntent.getBroadcast(c, ID, intent, flags))
        }
    }

    @Suppress("DEPRECATION")
    override fun onReceive(c: Context, intent: Intent) {
        val p = prefs(c)
        if (!p.getBoolean("enabled",false)) return
        val now = Calendar.getInstance()
        val today = day(now)
        if (intent.action == FIRE && intent.getStringExtra("day") == today &&
            intent.getIntExtra("minute",-1) == p.getInt("minute",1260) &&
            now.get(Calendar.HOUR_OF_DAY)*60 + now.get(Calendar.MINUTE) >= p.getInt("minute",1260) &&
            today != p.getString("skip","") && today != p.getString("sent","") && allowed(c)) {
            val key = if (now.timeInMillis >= p.getLong("until",Long.MAX_VALUE)) "fallback" else "body"
            val body = p.getString(key, null)
            if (body != null) {
                val open = Intent(c, MainActivity::class.java).setAction(OPEN)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                val tap = PendingIntent.getActivity(c, ID, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val builder = if (Build.VERSION.SDK_INT >= 26) {
                    manager(c).createNotificationChannel(NotificationChannel(CHANNEL,"日記の通知",NotificationManager.IMPORTANCE_DEFAULT))
                    Notification.Builder(c, CHANNEL)
                } else Notification.Builder(c)
                try {
                    manager(c).notify(ID,builder.setSmallIcon(R.drawable.ic_diary_reminder)
                        .setContentTitle("おしゃべり日記").setContentText(body)
                        .setStyle(Notification.BigTextStyle().bigText(body))
                        .setContentIntent(tap).setAutoCancel(true).build())
                    p.edit().putString("sent",today).apply()
                } catch (_: SecurityException) { /* Permission changed during delivery. */ }
            }
        }
        schedule(c)
    }
}

internal object ReminderDates {
    fun next(now: Calendar, minute: Int, skip: Boolean): Calendar {
        val target = now.clone() as Calendar
        if (skip || now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE) >= minute) {
            target.add(Calendar.DAY_OF_MONTH, 1)
        }
        target.set(Calendar.HOUR_OF_DAY, minute / 60)
        target.set(Calendar.MINUTE, minute % 60)
        target.set(Calendar.SECOND, 0)
        target.set(Calendar.MILLISECOND, 0)
        return target
    }
}
