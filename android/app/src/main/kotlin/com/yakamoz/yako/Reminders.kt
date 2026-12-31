package com.yakamoz.yako

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/** Hatırlatmaları cihazda saklar ve zamanı gelince bildirim gösterir. */
object Reminders {
    data class Reminder(val id: Int, val at: Long, val text: String)

    private const val KEY = "list"
    private const val CHANNEL = "hatirlatma"

    private fun prefs(context: Context) =
        context.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    @Synchronized
    fun all(context: Context): List<Reminder> {
        val list = JSONArray(prefs(context).getString(KEY, "[]"))
        return List(list.length()) {
            val item = list.getJSONObject(it)
            Reminder(item.getInt("id"), item.getLong("at"), item.getString("text"))
        }.sortedBy { it.at }
    }

    @Synchronized
    fun add(context: Context, at: Long, text: String) {
        val list = all(context)
        val reminder = Reminder((list.maxOfOrNull { it.id } ?: 0) + 1, at, text)
        save(context, list + reminder)
        schedule(context, reminder)
    }

    @Synchronized
    fun remove(context: Context, id: Int) {
        alarms(context).cancel(pending(context, id))
        save(context, all(context).filter { it.id != id })
    }

    /** Telefon yeniden başlayınca Android zamanlamaları siler. */
    fun scheduleAll(context: Context) = all(context).forEach { schedule(context, it) }

    @Synchronized
    fun fire(context: Context, id: Int) {
        val reminder = all(context).find { it.id == id } ?: return
        remove(context, id)
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Hatırlatmalar", NotificationManager.IMPORTANCE_HIGH),
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        manager.notify(
            CHANNEL, id,
            builder.setSmallIcon(R.drawable.ic_wake)
                .setContentTitle("Yako hatırlatıyor")
                .setContentText(reminder.text)
                .setStyle(Notification.BigTextStyle().bigText(reminder.text))
                .setCategory(Notification.CATEGORY_REMINDER)
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }

    private fun save(context: Context, list: List<Reminder>) {
        val json = JSONArray()
        list.forEach {
            json.put(JSONObject().put("id", it.id).put("at", it.at).put("text", it.text))
        }
        prefs(context).edit().putString(KEY, json.toString()).commit()
    }

    private fun schedule(context: Context, reminder: Reminder) {
        val alarms = alarms(context)
        val intent = pending(context, reminder.id)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.at, intent)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.at, intent)
        }
    }

    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)

    private fun pending(context: Context, id: Int) = PendingIntent.getBroadcast(
        context, id,
        Intent(context, ReminderReceiver::class.java).putExtra(ReminderReceiver.ID, id),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            Reminders.scheduleAll(context)
            WakeService.offerAfterBoot(context)
        } else {
            Reminders.fire(context, intent.getIntExtra(ID, -1))
        }
    }

    companion object {
        const val ID = "id"
    }
}
