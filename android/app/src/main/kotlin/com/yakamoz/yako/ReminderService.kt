package com.yakamoz.yako

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import java.util.Locale

/**
 * Sohbet yokken hatırlatmayı söyler; "Hey Yako" açıksa ardından "tamam" veya "ertele"
 * cevabını bekler. Android arkadaki uygulamayı ancak böyle bir hizmetle konuşturur.
 * Bütün alanlara ana iş parçacığından erişilir.
 */
class ReminderService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private val waiting = ArrayDeque<Int>()
    private var current: Int? = null
    private var lastStart = 0

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var speech = 0
    private var text = ""
    private var onSpoken: ((Boolean) -> Unit)? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION, notification(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION, notification())
            }
        } catch (e: RuntimeException) {
            Log.w(TAG, "Hizmet öne alınamadı", e)
            Reminders.vibrate(this)
            stopSelf()
            return START_NOT_STICKY
        }
        running = this
        lastStart = startId
        val id = intent?.getIntExtra(ReminderReceiver.ID, -1) ?: -1
        if (id != current && id !in waiting) waiting.add(id)
        if (current == null) next()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (running === this) running = null
        hush()
        tts?.shutdown()
        audio.abandonAudioFocus(focusListener)
        super.onDestroy()
    }

    /** Sıradaki hatırlatmaya geçer, kalmadıysa hizmeti bitirir. */
    private fun next() {
        hush()
        current = null
        while (waiting.isNotEmpty()) {
            val reminder = Reminders.find(this, waiting.removeFirst()) ?: continue
            current = reminder.id
            audio.requestAudioFocus(
                focusListener, AudioManager.STREAM_ALARM, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
            )
            val question = if (WakeService.waiting) " Tamam mı, erteleyeyim mi?" else ""
            val words = if (reminder.study == null) {
                "Hatırlatma: ${reminder.text}.$question"
            } else {
                reminder.question + question
            }
            say(words) { spoken ->
                if (!spoken) Reminders.vibrate(this)
                if (spoken && WakeService.waiting) ask(reminder.id) else next()
            }
            return
        }
        stopSelf(lastStart) // Bu sırada yeni bir hatırlatma geldiyse hizmet sürer.
    }

    private fun ask(id: Int) {
        // Odadaki yankısı cevap sanılmasın.
        main.postDelayed({
            WakeService.onAnswer = { done -> main.post { if (current == id) answer(id, done) } }
        }, ECHO_MS)
        main.postDelayed({ next() }, ECHO_MS + ANSWER_MS)
    }

    private fun answer(id: Int, done: Boolean) {
        hush()
        current = null // Aşağıdaki işlem, bu hizmeti yeniden susturmasın.
        if (done && Reminders.find(this, id)?.study != null) return begin(id)
        if (done) Reminders.done(this, id) else Reminders.snooze(this, id)
        say(if (done) "Tamam, kapattım." else "Tamam, 10 dakika sonra yine söylerim.") { next() }
    }

    /** Ders teklifine "tamam" dendi. Uygulama açılamıyorsa bildirimi durur. */
    private fun begin(id: Int) {
        if (WakeService.canOpenItself(this)) {
            startActivity(Reminders.studyIntent(this, id))
            next()
        } else {
            say("Başlamak için bildirime dokun.") { next() }
        }
    }

    /** Konuşmayı, cevap beklemeyi ve bunların zamanlayıcılarını bitirir. */
    private fun hush() {
        main.removeCallbacksAndMessages(null)
        WakeService.onAnswer = null
        speech++
        onSpoken = null
        tts?.stop()
    }

    // --- Konuşma ---

    private val audio by lazy { getSystemService(AudioManager::class.java) }
    private val focusListener = AudioManager.OnAudioFocusChangeListener {}

    private fun say(words: String, then: (Boolean) -> Unit) {
        text = words
        onSpoken = then
        // Ses motoru takılırsa hizmet açık kalmasın.
        main.postDelayed({ spoken(false) }, SPEECH_LIMIT_MS)
        if (ttsReady) startSpeaking() else if (tts == null) openTts(engine = null)
    }

    private fun spoken(ok: Boolean) {
        val then = onSpoken ?: return
        hush()
        then(ok)
    }

    /** Önce telefonun varsayılan sesini, Türkçesi yoksa Google'ınkini dener. */
    private fun openTts(engine: String?) {
        tts = TextToSpeech(this, { status ->
            // hush() bekleyen işleri siler; bu haber kaybolmasın diye ayrı Handler.
            Handler(Looper.getMainLooper()).post { onTtsOpened(status, engine) }
        }, engine)
    }

    private fun onTtsOpened(status: Int, engine: String?) {
        val opened = tts ?: return
        if (running !== this) return
        if (status == TextToSpeech.SUCCESS &&
            opened.setLanguage(Locale.forLanguageTag("tr-TR")) >= TextToSpeech.LANG_AVAILABLE
        ) {
            // Medya sesi kapalıyken de duyulsun.
            opened.setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build(),
            )
            opened.setOnUtteranceProgressListener(progress)
            ttsReady = true
            if (onSpoken != null) startSpeaking()
            return
        }
        opened.shutdown()
        tts = null
        if (engine == null) openTts(GOOGLE_TTS) else spoken(false)
    }

    private fun startSpeaking() {
        val id = (++speech).toString()
        if (tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS) {
            spoken(false)
        }
    }

    private val progress = object : UtteranceProgressListener() {
        override fun onStart(id: String) {}
        override fun onDone(id: String) = end(id, true)
        override fun onError(id: String, errorCode: Int) = end(id, false)

        @Deprecated("Deprecated in Java")
        override fun onError(id: String) = end(id, false)

        private fun end(id: String, ok: Boolean) {
            main.post { if (id == speech.toString()) spoken(ok) }
        }
    }

    private fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(
                    CHANNEL, "Hatırlatma söylenirken", NotificationManager.IMPORTANCE_LOW,
                ),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder.setSmallIcon(R.drawable.ic_wake)
            .setContentTitle("Yako konuşuyor")
            .build()
    }

    companion object {
        private const val TAG = "YakoHatirlatma"
        private const val CHANNEL = "hatirlatma_hizmeti"
        private const val NOTIFICATION = 2
        private const val ECHO_MS = 300L
        private const val ANSWER_MS = 15_000L
        private const val SPEECH_LIMIT_MS = 60_000L
        private const val GOOGLE_TTS = "com.google.android.tts"

        private var running: ReminderService? = null

        fun start(context: Context, id: Int) {
            val intent = Intent(context, ReminderService::class.java)
                .putExtra(ReminderReceiver.ID, id)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: RuntimeException) {
                Log.w(TAG, "Hizmet başlatılamadı", e)
                Reminders.vibrate(context)
            }
        }

        /** Düğmeyle veya sohbette cevaplandı: susar, sıradakine geçer. */
        fun answered(id: Int) {
            running?.run {
                waiting.remove(id)
                if (current == id) next()
            }
        }

        /** Sohbet dinlemeye başladı: söylenmekte olan hatırlatmayı sohbet sürdürür. */
        fun handOver() {
            val service = running ?: return
            val id = service.current ?: return
            val talk = Reminders.onDue ?: return
            val reminder = Reminders.find(service, id)
            service.next()
            if (reminder != null) talk(reminder) {}
        }
    }
}
