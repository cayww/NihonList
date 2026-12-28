package com.nihonlist.app.util

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import com.nihonlist.app.MainActivity
import com.nihonlist.app.R

/**
 * 每日学习提醒 + 桌面角标（对应 iOS Services/NotificationService.swift）。
 * 提醒：AlarmManager 每日重复，标题 "NihonList"，正文 "今天的学习任务还没完成"。
 * 角标：Android 无统一的 App 图标计数 API，用带 number 的静默通知 + 渠道 setShowBadge 实现，
 * 具体是否显示数字由桌面决定（见 MIGRATION_NOTES.md）。
 */
object ReminderService {
    const val CHANNEL_REMINDER = "daily_reminder"
    const val CHANNEL_BADGE = "app_badge"
    private const val REQUEST_CODE_REMINDER = 4301
    private const val REQUEST_CODE_BADGE = 4302
    private const val BADGE_NOTIFICATION_ID = 4302
    private const val REMINDER_NOTIFICATION_ID = 4301
    private const val PREFS = "reminder_prefs"

    fun createChannels(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val reminder = NotificationChannel(CHANNEL_REMINDER, "每日提醒", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "每天定时提醒完成当天的学习任务"
            setShowBadge(true)
        }
        val badge = NotificationChannel(CHANNEL_BADGE, "桌面角标", NotificationManager.IMPORTANCE_LOW).apply {
            description = "在桌面图标上显示今日剩余学习任务组数"
            setShowBadge(true)
            setSound(null, null)
            enableVibration(false)
        }
        nm.createNotificationChannel(reminder)
        nm.createNotificationChannel(badge)
    }

    /** 配置每日提醒（对应 NotificationService.sync）。 */
    fun syncReminder(context: Context, enabled: Boolean, hour: Int, minute: Int) {
        val app = context.applicationContext
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("enabled", enabled)
            .putInt("hour", hour)
            .putInt("minute", minute)
            .apply()
        val am = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(app, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_REMINDER)
        val pi = PendingIntent.getBroadcast(app, REQUEST_CODE_REMINDER, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        am.cancel(pi)
        if (!enabled) return
        val trigger = nextTriggerMillis(hour, minute)
        scheduleExact(am, trigger, pi)
    }

    private fun nextTriggerMillis(hour: Int, minute: Int): Long {
        val now = System.currentTimeMillis()
        val cal = java.util.Calendar.getInstance()
        cal.set(java.util.Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
        cal.set(java.util.Calendar.MINUTE, minute.coerceIn(0, 59))
        cal.set(java.util.Calendar.SECOND, 0)
        cal.set(java.util.Calendar.MILLISECOND, 0)
        if (cal.timeInMillis <= now) cal.add(java.util.Calendar.DAY_OF_YEAR, 1)
        return cal.timeInMillis
    }

    private fun scheduleExact(am: AlarmManager, triggerAt: Long, pi: PendingIntent) {
        val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am.canScheduleExactAlarms()
        runCatching {
            if (canExact) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
            } else {
                // 未授予精确闹钟权限时退化为 setAlarmClock（系统闹钟通道，不依赖 SCHEDULE_EXACT_ALARM）
                am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAt, pi), pi)
            }
        }
    }

    /** 每日提醒触发：发通知并安排下一天的提醒。 */
    fun showReminder(context: Context) {
        val app = context.applicationContext
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val open = PendingIntent.getActivity(
            app, 0, Intent(app, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(app, CHANNEL_REMINDER)
            .setSmallIcon(R.drawable.app_icon)
            .setContentTitle("NihonList")
            .setContentText("今天的学习任务还没完成")
            .setAutoCancel(true)
            .setContentIntent(open)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
        runCatching { nm.notify(REMINDER_NOTIFICATION_ID, notif) }
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getBoolean("enabled", false)) {
            val hour = prefs.getInt("hour", 20)
            val minute = prefs.getInt("minute", 0)
            val am = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pi = PendingIntent.getBroadcast(
                app, REQUEST_CODE_REMINDER,
                Intent(app, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_REMINDER),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            scheduleExact(am, nextTriggerMillis(hour, minute), pi)
        }
    }

    /** 系统重启后恢复每日提醒。 */
    fun restoreAfterBoot(context: Context) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getBoolean("enabled", false)) {
            syncReminder(context, true, prefs.getInt("hour", 20), prefs.getInt("minute", 0))
        }
    }

    /**
     * 更新桌面角标（对应 NotificationService.updateBadge）。
     * count 为今日剩余学习任务组数，全部完成后自动清零。
     */
    fun updateBadge(context: Context, count: Int, enabled: Boolean) {
        val app = context.applicationContext
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!enabled || count <= 0) {
            runCatching { nm.cancel(BADGE_NOTIFICATION_ID) }
            return
        }
        val open = PendingIntent.getActivity(
            app, 1, Intent(app, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(app, CHANNEL_BADGE)
            .setSmallIcon(R.drawable.app_icon)
            .setContentTitle("NihonList")
            .setContentText("今天的学习任务还没完成")
            .setNumber(count)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setOngoing(false)
            .setContentIntent(open)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
        runCatching { nm.notify(BADGE_NOTIFICATION_ID, notif) }
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == ACTION_REMINDER) {
            ReminderService.showReminder(context)
        }
    }

    companion object {
        const val ACTION_REMINDER = "com.nihonlist.app.action.DAILY_REMINDER"
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == Intent.ACTION_BOOT_COMPLETED) {
            ReminderService.restoreAfterBoot(context)
        }
    }
}