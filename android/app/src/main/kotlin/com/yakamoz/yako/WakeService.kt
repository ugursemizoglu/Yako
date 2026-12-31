package com.yakamoz.yako

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import kotlin.concurrent.thread

/**
 * Uygulama ekranda değilken veya sohbet uzun sessizlikle durmuşken "Hey Yako"
 * sözünü bekler, duyunca uygulamayı açar ya da sohbeti yeniden başlatır.
 * Ses yalnızca bellekte işlenir; kaydedilmez ve telefondan çıkmaz.
 *
 * Android mikrofonlu hizmeti yalnızca uygulama öndeyken başlatmaya izin verir; bu
 * yüzden hizmet uygulama açılınca başlar, mikrofonu ise uygulama gizlenince alır.
 */
class WakeService : Service() {
    @Volatile
    private var running = true
    private var worker: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISABLE) {
            setEnabled(this, false)
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(
                    NOTIFICATION, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                )
            } else {
                startForeground(NOTIFICATION, notification())
            }
        } catch (e: RuntimeException) {
            Log.w(TAG, "Hizmet öne alınamadı", e)
            stopSelf()
            return START_NOT_STICKY
        }
        waiting = true
        if (worker == null) worker = thread(name = "hey-yako") { work() }
        // Arka planda yeniden başlatılan hizmet mikrofon alamaz; uygulama açılınca başlar.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        waiting = false
        synchronized(lock) { lock.notifyAll() }
        super.onDestroy()
    }

    private fun work() {
        try {
            WakeDetector.open(this).use { detector ->
                while (running) {
                    waitForMicrophone()
                    if (running && listen(detector)) wake()
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Uyandırma dinlemesi durdu", e)
            stopSelf()
        }
    }

    private fun waitForMicrophone() = synchronized(lock) {
        while (running && inTalk) lock.wait()
    }

    /** Uyandırma sözünü duyarsa true; mikrofon sohbete gerekirse veya hizmet durursa false. */
    @SuppressLint("MissingPermission") // İzin start() içinde denetleniyor.
    private fun listen(detector: WakeDetector): Boolean {
        val rate = WakeDetector.SAMPLE_RATE
        val mono = AudioFormat.CHANNEL_IN_MONO
        val pcm = AudioFormat.ENCODING_PCM_16BIT
        val audio = getSystemService(AudioManager::class.java)
        // Medya çalarken telefonun kendi sesini bastıran görüşme mikrofonu gerekir;
        // yoksa video sesi "Hey Yako"yu örter (ölçüm: 8 çağrının 0'ı yerine 6-8'i).
        val echo = audio.isMusicActive
        val format = AudioFormat.Builder()
            .setSampleRate(rate).setChannelMask(mono).setEncoding(pcm).build()
        val record = AudioRecord.Builder()
            .setAudioSource(
                if (echo) {
                    MediaRecorder.AudioSource.VOICE_COMMUNICATION
                } else {
                    MediaRecorder.AudioSource.VOICE_RECOGNITION
                },
            )
            .setAudioFormat(format)
            .setBufferSizeInBytes(maxOf(AudioRecord.getMinBufferSize(rate, mono, pcm), rate * 2))
            .apply {
                // Beklerken başka uygulamaların ses kaydını susturmasın.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) setPrivacySensitive(false)
            }
            .build()
        try {
            if (record.state != AudioRecord.STATE_INITIALIZED) {
                Thread.sleep(RETRY_MS)
                return false
            }
            detector.reset()
            record.startRecording()
            val chunk = ShortArray(rate / 10)
            var chunks = 0
            while (running && !inTalk) {
                // Medya başlayınca veya bitince mikrofon ayarı değişsin.
                if (++chunks % 10 == 0 && audio.isMusicActive != echo) return false
                val count = record.read(chunk, 0, chunk.size)
                if (count <= 0) {
                    Thread.sleep(RETRY_MS)
                    return false
                }
                if (detector.accept(chunk, count)) return true
            }
            return false
        } finally {
            record.release()
        }
    }

    private fun wake() {
        Log.i(TAG, "Uyandırma sözü duyuldu")
        if (appVisible) {
            resting = false
            Handler(Looper.getMainLooper()).post { onWoken?.invoke() }
            return
        }
        startActivity(
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_WOKEN, true),
        )
        // Uygulama öne gelene kadar kendi sesini yeniden dinlemesin.
        synchronized(lock) { if (running && !appVisible) lock.wait(OPEN_WAIT_MS) }
    }

    private fun notification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Hey Yako", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val disable = PendingIntent.getService(
            this, 0, Intent(this, WakeService::class.java).setAction(ACTION_DISABLE),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return builder
            .setSmallIcon(R.drawable.ic_wake)
            .setContentTitle("Yako seni bekliyor")
            .setContentText("\"Hey Yako\" deyince açılır. Ses telefondan çıkmaz.")
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Kapat", disable).build())
            .build()
    }

    companion object {
        const val EXTRA_WOKEN = "yako.woken"
        private const val TAG = "HeyYako"
        private const val ACTION_DISABLE = "yako.wake.DISABLE"
        private const val CHANNEL = "hey_yako"
        private const val NOTIFICATION = 1
        private const val RETRY_MS = 2000L
        private const val OPEN_WAIT_MS = 5000L
        private val lock = Object()

        @Volatile
        var appVisible = false
            set(value) = synchronized(lock) {
                field = value
                lock.notifyAll()
            }

        /** Uygulama ekranda ama sohbet uzun sessizlikle durmuş. */
        @Volatile
        var resting = false
            set(value) = synchronized(lock) {
                field = value
                lock.notifyAll()
            }

        /** Sohbet sürerken mikrofon sohbete kalır. */
        private val inTalk get() = appVisible && !resting

        /** Hizmet çalışıyor mu? */
        @Volatile
        var waiting = false
            private set

        /** Uygulama ekrandayken söz duyulunca ana iş parçacığında çağrılır. */
        var onWoken: (() -> Unit)? = null

        private fun prefs(context: Context) =
            context.getSharedPreferences("wake", Context.MODE_PRIVATE)

        fun isEnabled(context: Context) = prefs(context).getBoolean("enabled", false)

        fun hasMic(context: Context) =
            context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED

        /** Android, arkadaki bir uygulamanın kendini açmasına bu izinle izin verir. */
        fun canOpenItself(context: Context) = Settings.canDrawOverlays(context)

        fun setEnabled(context: Context, enabled: Boolean) {
            prefs(context).edit().putBoolean("enabled", enabled).apply()
            if (enabled) startIfEnabled(context) else context.stopService(service(context))
        }

        /** Yalnızca uygulama ekrandayken çağrılmalı. */
        fun startIfEnabled(context: Context) {
            if (!isEnabled(context) || !hasMic(context)) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(service(context))
            } else {
                context.startService(service(context))
            }
        }

        private fun service(context: Context) = Intent(context, WakeService::class.java)
    }
}
