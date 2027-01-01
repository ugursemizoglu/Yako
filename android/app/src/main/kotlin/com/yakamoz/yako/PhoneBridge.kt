package com.yakamoz.yako

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.Telephony
import android.telecom.TelecomManager
import android.util.Log
import android.view.KeyEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Yako'nun telefonda yaptığı işler (lib/tasks/phone.dart). Onay sorma, eşleştirme
 * ve cümleler Dart tarafındadır; burası yalnızca Android'e iletir.
 */
class PhoneBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/phone")
    private var permissionResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
        Reminders.scheduleAll(activity)
        Reminders.onDue = { reminder, taken ->
            channel.invokeMethod(
                "reminder", reminder.toMap(),
                object : MethodChannel.Result {
                    override fun success(result: Any?) = taken(result == true)
                    override fun error(code: String, message: String?, details: Any?) = taken(false)
                    override fun notImplemented() = taken(false)
                },
            )
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "locked" -> result.success(keyguard.isKeyguardLocked)
                "unlock" -> unlock(result)
                "allow" -> allow(call.arguments as String, result)
                "contacts" -> result.success(contacts())
                "apps" -> result.success(apps())
                else -> result.success(act(call))
            }
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", null, null)
        } catch (e: SecurityException) {
            result.error("denied", null, null)
        }
    }

    private fun act(call: MethodCall): Any? {
        when (call.method) {
            "alarm" -> start(
                Intent(AlarmClock.ACTION_SET_ALARM)
                    .putExtra(AlarmClock.EXTRA_HOUR, call.argument<Int>("hour"))
                    .putExtra(AlarmClock.EXTRA_MINUTES, call.argument<Int>("minute"))
                    .putExtra(AlarmClock.EXTRA_MESSAGE, call.argument<String>("note"))
                    .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                    .apply {
                        val days = call.argument<List<Int>>("days").orEmpty()
                        if (days.isNotEmpty()) putExtra(AlarmClock.EXTRA_DAYS, ArrayList(days))
                    },
            )
            "event" -> startInCalendar(
                Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                    .putExtra(CalendarContract.Events.TITLE, call.argument<String>("title"))
                    .putExtra(CalendarContract.Events.EVENT_LOCATION, call.argument<String>("place"))
                    .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, call.long("start"))
                    .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, call.long("end")),
            )
            // Başka arama uygulamaları da kuruluyken "hangisiyle" penceresi çıkmasın.
            "call" -> telecom.placeCall(tel(call.arguments as String), null)
            "dial" -> dialEmergency(tel(call.arguments as String))
            "sms" -> start(
                Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", call.argument("number"), null))
                    .putExtra("sms_body", call.argument<String>("text"))
                    .setPackage(Telephony.Sms.getDefaultSmsPackage(activity)),
            )
            "whatsapp" -> {
                val uri = Uri.parse("https://wa.me/" + call.argument<String>("number"))
                    .buildUpon().appendQueryParameter("text", call.argument("text")).build()
                startIn(uri, "com.whatsapp", "com.whatsapp.w4b")
            }
            "directions" -> {
                val uri = Uri.parse("https://www.google.com/maps/dir/?api=1").buildUpon()
                    .appendQueryParameter("destination", call.argument("place"))
                    .appendQueryParameter("travelmode", call.argument("mode")).build()
                startIn(uri, "com.google.android.apps.maps", null)
            }
            "navigate" -> {
                val mode = when (call.argument<String>("mode")) {
                    "walking" -> "w"
                    "bicycling" -> "b"
                    else -> "d"
                }
                val avoid = if (call.argument<Boolean>("avoidTolls") == true) "&avoid=t" else ""
                val place = Uri.encode(call.argument<String>("place"))
                startIn(
                    Uri.parse("google.navigation:q=$place&mode=$mode$avoid"),
                    "com.google.android.apps.maps",
                )
            }
            "close" -> {
                stopMedia()
                start(
                    Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
                )
            }
            "open" -> start(
                activity.packageManager.getLaunchIntentForPackage(call.arguments as String)
                    ?: throw ActivityNotFoundException(),
            )
            // Samsung Notes notlarını okutmaz, yalnızca paylaşılan yazıyı alır.
            "shareNote" -> shareNote(call.arguments as String)
            "remind" -> Reminders.add(
                activity, call.long("at"), call.argument("text")!!, call.argument("repeat"),
                call.argument("study"),
            )
            "offered" -> {
                val id = Reminders.offered ?: return null
                Reminders.offered = null
                return Reminders.find(activity, id)?.toMap()
            }
            "reminders" -> return Reminders.all(activity).map { it.toMap() }
            "done" -> Reminders.done(activity, call.arguments as Int)
            "snooze" -> Reminders.snooze(activity, call.arguments as Int)
            "forget" -> Reminders.remove(activity, call.arguments as Int)
            else -> throw IllegalArgumentException(call.method)
        }
        return null
    }

    /**
     * Numarayı yazıp çevirme ekranını açar. Kilitliyken normal çevirme ekranı kilidin
     * arkasında kalır; kilit ekranındaki "Acil arama" ekranı ise kilit açmadan görünür.
     * Samsung o ekrana numarayı yazmaz; kullanıcı kendisi tuşlar.
     */
    private fun dialEmergency(number: Uri) {
        if (keyguard.isKeyguardLocked) {
            // Belgelenmemiş bir ekran; yalnızca telefonun kendi uygulamasına güvenilir.
            val emergency = Intent(ACTION_EMERGENCY_DIAL, number)
            val screen = activity.packageManager
                .queryIntentActivities(emergency, PackageManager.MATCH_SYSTEM_ONLY)
                .firstOrNull()?.activityInfo
            if (screen != null) {
                try {
                    return start(emergency.setClassName(screen.packageName, screen.name))
                } catch (e: RuntimeException) {
                    Log.w("Yako", "Acil arama ekranı açılamadı", e)
                }
            }
        }
        start(Intent(Intent.ACTION_DIAL, number).setPackage(telecom.defaultDialerPackage))
    }

    private fun shareNote(text: String) {
        val share = Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, text).setPackage("com.samsung.android.app.notes")
        // İki ekranı var: yeni not ve var olan notu seçme (MemoPicker). Sormadan yeni not.
        activity.packageManager.queryIntentActivities(share, 0)
            .map { it.activityInfo }.firstOrNull { "Picker" !in it.name }
            ?.let { share.setClassName(it.packageName, it.name) }
        start(share)
    }

    /** Outlook gibi uygulamalar da takvim açabildiği için "hangisiyle" penceresi çıkmasın. */
    private fun startInCalendar(intent: Intent) {
        val calendar = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_CALENDAR)
            .resolveActivity(activity.packageManager)?.packageName
        try {
            start(Intent(intent).setPackage(calendar))
        } catch (e: ActivityNotFoundException) {
            start(intent) // Seçilmiş bir takvim yok; Android sorar.
        }
    }

    private val keyguard get() = activity.getSystemService(KeyguardManager::class.java)

    private val telecom get() = activity.getSystemService(TelecomManager::class.java)

    // Küçük sayılar Dart'tan Int olarak gelebilir.
    private fun MethodCall.long(name: String) = argument<Number>(name)!!.toLong()

    private fun tel(number: String) = Uri.fromParts("tel", number, null)

    // Ayrı görevde açılmazsa "Hey Yako" Yako'yu değil, en son açılan ekranı getirir.
    private fun start(intent: Intent) =
        activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    /**
     * Çalan müziği veya videoyu durdurur: önce kulaklıktaki duraklat tuşu gibi,
     * onu dinlemeyen uygulamalar için de ses önceliğini kalıcı olarak alarak.
     */
    private fun stopMedia() {
        val audio = activity.getSystemService(AudioManager::class.java)
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            audio.dispatchMediaKeyEvent(KeyEvent(action, KeyEvent.KEYCODE_MEDIA_PAUSE))
        }
        val listener = AudioManager.OnAudioFocusChangeListener {}
        @Suppress("DEPRECATION")
        audio.requestAudioFocus(
            listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN,
        )
        @Suppress("DEPRECATION")
        audio.abandonAudioFocus(listener)
    }

    /** Bağlantıyı sırayla verilen uygulamalarda dener; null, herhangi biri demektir. */
    private fun startIn(uri: Uri, vararg packages: String?) {
        packages.forEachIndexed { i, name ->
            try {
                return start(Intent(Intent.ACTION_VIEW, uri).setPackage(name))
            } catch (e: ActivityNotFoundException) {
                if (i == packages.lastIndex) throw e
            }
        }
    }

    /** Kilitliyken başkası arama yapamasın, rehbere bakamasın: önce kilit açılır. */
    private fun unlock(result: MethodChannel.Result) {
        if (!keyguard.isKeyguardLocked) return result.success(true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return result.success(false)
        keyguard.requestDismissKeyguard(
            activity,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = result.success(true)
                override fun onDismissCancelled() = result.success(false)
                override fun onDismissError() = result.success(false)
            },
        )
    }

    private fun allow(what: String, result: MethodChannel.Result) {
        val permission = when (what) {
            "contacts" -> Manifest.permission.READ_CONTACTS
            "call" -> Manifest.permission.CALL_PHONE
            "notify" ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    Manifest.permission.POST_NOTIFICATIONS
                } else {
                    return result.success(true)
                }
            else -> throw IllegalArgumentException(what)
        }
        if (activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            return result.success(true)
        }
        permissionResult?.success(false)
        permissionResult = result
        activity.requestPermissions(arrayOf(permission), REQUEST)
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != REQUEST) return
        permissionResult?.success(grants.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        permissionResult = null
    }

    private fun contacts(): List<Map<String, String>> {
        val found = LinkedHashMap<Long, Map<String, String>>()
        activity.contentResolver.query(
            Phone.CONTENT_URI,
            arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER),
            null, null,
            // Kişinin birden çok numarası varsa varsayılanı, yoksa cep numarası.
            "${Phone.IS_SUPER_PRIMARY} DESC, ${Phone.TYPE} = ${Phone.TYPE_MOBILE} DESC",
        )?.use {
            while (it.moveToNext()) {
                val name = it.getString(1) ?: continue
                val number = it.getString(2) ?: continue
                found.putIfAbsent(it.getLong(0), mapOf("name" to name, "id" to number))
            }
        }
        return found.values.toList()
    }

    private fun apps(): List<Map<String, String>> {
        val manager = activity.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return manager.queryIntentActivities(launcher, 0)
            .map { mapOf("name" to it.loadLabel(manager).toString(), "id" to it.activityInfo.packageName) }
            .distinctBy { it["id"] }
    }

    private fun Reminders.Reminder.toMap() = mapOf(
        "id" to id, "at" to at, "text" to text, "repeat" to repeat, "study" to study,
    )

    fun dispose() {
        channel.setMethodCallHandler(null)
        Reminders.onDue = null
    }

    private companion object {
        const val REQUEST = 4103
        const val ACTION_EMERGENCY_DIAL = "com.android.phone.EmergencyDialer.DIAL"
    }
}
