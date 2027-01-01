package com.yakamoz.yako

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import org.json.JSONArray
import org.json.JSONObject

/**
 * Hatırlatmaları cihazda saklar. Zamanı gelince bildirim gösterir ve söyletir; "tamam"
 * veya "ertele" cevabı gelene kadar saklar, [GAP_MS] arayla en fazla [ROUNDS] kez söyler.
 * Yinelenen hatırlatma cevaptan sonra silinmez, sıradaki zamanına geçer.
 */
object Reminders {
    /**
     * [next] sıradaki söyleme zamanı, [rounds] kaç kez söylendiği, [repeat] yineleniyorsa
     * [Repeat] yazılışı. Yinelenende [at] ertelense de asıl zamandır.
     */
    data class Reminder(
        val id: Int,
        val at: Long,
        val text: String,
        val next: Long = at,
        val rounds: Int = 0,
        val repeat: String? = null,
        /** Ders teklifiyse dilin klasör adı ("ingilizce"); "Başla" denince açılır. */
        val study: String? = null,
    ) {
        /** Cevaplanmasa da sıradaki yineleme çalmalı. */
        val ringsAgain get() = rounds < limit || repeat != null

        /** Ders teklifi üstelemez, bir kez söylenir. */
        val limit get() = if (study == null) ROUNDS else 1

        /** Söylenecek ve bildirimde görünecek söz. */
        val question
            get() = when (study) {
                null -> text
                else -> "${TITLES[study] ?: "Ders"} vakti geldi. Başlayalım mı?"
            }
    }

    private val TITLES =
        mapOf("ingilizce" to "İngilizce", "rusca" to "Rusça", "almanca" to "Almanca")

    private const val ROUNDS = 5
    private const val GAP_MS = 2 * 60_000L
    private const val SNOOZE_MS = 10 * 60_000L

    /** Telefon açılır açılmaz konuşmasın; ses motoru da hazır olsun. */
    private const val BOOT_DELAY_MS = 20_000L

    const val EXTRA_STUDY = "yako.study"

    /** "Başla" denen ders teklifinin kimliği; Dart alana kadar durur. */
    var offered: Int? = null

    private const val KEY = "list"
    private const val CHANNEL = "hatirlatma_sesli"
    private const val OLD_CHANNEL = "hatirlatma"

    // "Hey Yako" ve ReminderService bildirimleriyle çakışmasın.
    private const val NOTIFICATION_BASE = 1000

    /**
     * Sohbet sürerken hatırlatmayı sohbete verir; sohbet almazsa ikinci işlev false alır.
     * Uygulama kapalıyken null'dur.
     */
    var onDue: ((Reminder, (Boolean) -> Unit) -> Unit)? = null

    private fun prefs(context: Context) =
        context.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    @Synchronized
    fun all(context: Context): List<Reminder> {
        val list = JSONArray(prefs(context).getString(KEY, "[]"))
        return List(list.length()) {
            val item = list.getJSONObject(it)
            val at = item.getLong("at")
            Reminder(
                item.getInt("id"), at, item.getString("text"),
                item.optLong("next", at), item.optInt("rounds"),
                if (item.has("repeat")) item.getString("repeat") else null,
                if (item.has("study")) item.getString("study") else null,
            )
        }.sortedBy { it.at }
    }

    fun find(context: Context, id: Int) = all(context).find { it.id == id }

    @Synchronized
    fun add(context: Context, at: Long, text: String, repeat: String?, study: String?) {
        val list = all(context)
        val first = Repeat.parse(repeat)?.first(at, System.currentTimeMillis()) ?: at
        val id = (list.maxOfOrNull { it.id } ?: 0) + 1
        val reminder = Reminder(id, first, text, repeat = repeat, study = study)
        save(context, list + reminder)
        schedule(context, reminder)
    }

    /** "Tamam" dendi. */
    @Synchronized
    fun done(context: Context, id: Int) {
        val old = find(context, id) ?: return
        val repeat = Repeat.parse(old.repeat) ?: return remove(context, id)
        val at = repeat.first(old.at, System.currentTimeMillis())
        schedule(context, update(context, old.copy(at = at, next = at, rounds = 0)))
        clear(context, id)
    }

    /** Hatırlatma silindi; yineleniyorsa bir daha çalmaz. */
    @Synchronized
    fun remove(context: Context, id: Int) {
        alarms(context).cancel(pending(context, id))
        save(context, all(context).filter { it.id != id })
        clear(context, id)
    }

    /** "Ertele" dendi: 10 dakika sonra baştan başlar. */
    @Synchronized
    fun snooze(context: Context, id: Int) {
        val old = find(context, id) ?: return
        val at = System.currentTimeMillis() + SNOOZE_MS
        val later = old.copy(at = if (old.repeat == null) at else old.at, next = at, rounds = 0)
        schedule(context, update(context, later))
        clear(context, id)
    }

    /** Uygulama zorla durdurulunca Android zamanlamaları siler; açılınca yeniden kurulur. */
    fun scheduleAll(context: Context) =
        all(context).filter { it.ringsAgain }.forEach { schedule(context, it) }

    /** Telefon yeniden başlayınca zamanlamalar ve bildirimler silinir. */
    fun restore(context: Context) {
        val soonest = System.currentTimeMillis() + BOOT_DELAY_MS
        all(context).forEach {
            if (it.rounds > 0) show(context, it)
            if (it.ringsAgain) schedule(context, it, maxOf(it.next, soonest))
        }
    }

    @Synchronized
    fun fire(context: Context, id: Int) {
        var old = find(context, id) ?: return
        val now = System.currentTimeMillis()
        val repeat = Repeat.parse(old.repeat)
        if (repeat != null) {
            // Önceki cevapsız kalmış olabilir; yeni yineleme baştan sayılır.
            val latest = repeat.latest(old.at, now)
            if (latest != old.at) old = old.copy(at = latest, rounds = 0)
        }
        if (old.rounds >= old.limit) return
        val rounds = old.rounds + 1
        val next = if (rounds < old.limit) now + GAP_MS else repeat?.next(old.at) ?: now
        val reminder = update(context, old.copy(next = next, rounds = rounds))
        if (reminder.ringsAgain) schedule(context, reminder)
        show(context, reminder)
        if (isQuiet(context)) return vibrate(context)
        val talk = onDue
        if (talk != null && WakeService.inTalk) {
            talk(reminder) { taken -> if (!taken) ReminderService.start(context, id) }
        } else {
            ReminderService.start(context, id)
        }
    }

    /** Sessiz, titreşim, rahatsız etme veya görüşme sırasında konuşmaz. */
    private fun isQuiet(context: Context): Boolean {
        val audio = context.getSystemService(AudioManager::class.java)
        val filter = context.getSystemService(NotificationManager::class.java)
            .currentInterruptionFilter
        return audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
            audio.mode != AudioManager.MODE_NORMAL ||
            filter > NotificationManager.INTERRUPTION_FILTER_ALL
    }

    /** Alarm türünde titrer; başka türler sessiz modda ve arka planda yok sayılır. */
    fun vibrate(context: Context) {
        val vibrator = context.getSystemService(Vibrator::class.java)
        val pattern = longArrayOf(0, 500, 250, 500, 250, 500)
        val alarm = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1), alarm)
        } else {
            vibrator.vibrate(pattern, -1, alarm)
        }
    }

    private fun show(context: Context, reminder: Reminder) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Sesi ve titreşimi Yako verir; bildirim sesi sözüne karışmasın.
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL, "Sesli hatırlatmalar", NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                },
            )
            manager.deleteNotificationChannel(OLD_CHANNEL)
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        fun button(title: String, action: String) =
            Notification.Action.Builder(null, title, pending(context, reminder.id, action)).build()
        builder.setSmallIcon(R.drawable.ic_wake)
            .setContentText(reminder.question)
            .setStyle(Notification.BigTextStyle().bigText(reminder.question))
            .setCategory(Notification.CATEGORY_REMINDER)
        if (reminder.study == null) {
            builder.setContentTitle("Yako hatırlatıyor")
                .setContentIntent(open)
                .setOngoing(true)
                .addAction(button("Tamam", ReminderReceiver.DONE))
                .addAction(button("10 dk ertele", ReminderReceiver.SNOOZE))
        } else {
            val begin = PendingIntent.getActivity(
                context, NOTIFICATION_BASE + reminder.id, studyIntent(context, reminder.id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            builder.setContentTitle("Ders zamanı")
                .setContentIntent(begin)
                .addAction(Notification.Action.Builder(null, "Başla", begin).build())
                .addAction(button("10 dk ertele", ReminderReceiver.SNOOZE))
                .addAction(button("Bugün olmaz", ReminderReceiver.DONE))
        }
        manager.notify(NOTIFICATION_BASE + reminder.id, builder.build())
    }

    /** Uygulamayı açar; ders teklifini Dart "offered" ile alır. */
    fun studyIntent(context: Context, id: Int): Intent =
        Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(WakeService.EXTRA_WOKEN, true)
            .putExtra(EXTRA_STUDY, id)

    /** Bildirimi kaldırır, söyleniyorsa susturur. */
    private fun clear(context: Context, id: Int) {
        context.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_BASE + id)
        ReminderService.answered(id)
    }

    private fun update(context: Context, reminder: Reminder): Reminder {
        save(context, all(context).map { if (it.id == reminder.id) reminder else it })
        return reminder
    }

    private fun save(context: Context, list: List<Reminder>) {
        val json = JSONArray()
        list.forEach {
            json.put(
                JSONObject().put("id", it.id).put("at", it.at).put("text", it.text)
                    .put("next", it.next).put("rounds", it.rounds)
                    .putOpt("repeat", it.repeat).putOpt("study", it.study),
            )
        }
        prefs(context).edit().putString(KEY, json.toString()).commit()
    }

    private fun schedule(context: Context, reminder: Reminder, at: Long = reminder.next) {
        val alarms = alarms(context)
        val intent = pending(context, reminder.id)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        }
    }

    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)

    private fun pending(context: Context, id: Int, action: String? = null) =
        PendingIntent.getBroadcast(
            context, id,
            Intent(context, ReminderReceiver::class.java).setAction(action)
                .putExtra(ReminderReceiver.ID, id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(ID, -1)
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED -> {
                Reminders.restore(context)
                WakeService.offerAfterBoot(context)
            }
            DONE -> Reminders.done(context, id)
            SNOOZE -> Reminders.snooze(context, id)
            else -> Reminders.fire(context, id)
        }
    }

    companion object {
        const val ID = "id"
        const val DONE = "yako.reminder.DONE"
        const val SNOOZE = "yako.reminder.SNOOZE"
    }
}
