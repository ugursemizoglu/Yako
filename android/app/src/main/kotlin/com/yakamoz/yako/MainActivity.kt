package com.yakamoz.yako

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var voice: VoiceBridge? = null
    private var wake: WakeBridge? = null
    private var phone: PhoneBridge? = null
    private var files: FileBridge? = null
    private var store: StoreBridge? = null
    private var library: LibraryBridge? = null
    private var model: ModelBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        showOverLock(called(intent))
        // Ekran yeniden kurulurken eski "Başla" yinelenmesin.
        if (savedInstanceState == null) takeOffer(intent)
        super.onCreate(savedInstanceState)
    }

    private fun takeOffer(intent: Intent) {
        val id = intent.getIntExtra(Reminders.EXTRA_STUDY, -1)
        if (id >= 0) Reminders.offered = id
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeOffer(intent)
        showOverLock(called(intent))
        // Ekrandayken uyuyorsa uyanır, Kütüphane açıksa sohbete döner.
        if (called(intent)) WakeService.onWoken?.invoke()
    }

    /** "Hey Yako", bildirimdeki "Konuş" veya yan tuş (asistan) ile mi çağrıldı? */
    private fun called(intent: Intent) =
        intent.action == Intent.ACTION_ASSIST ||
            intent.getBooleanExtra(WakeService.EXTRA_WOKEN, false)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        voice = VoiceBridge(this, messenger)
        wake = WakeBridge(this, messenger)
        phone = PhoneBridge(this, messenger)
        files = FileBridge(this, messenger)
        store = StoreBridge(this, messenger)
        library = LibraryBridge(this, messenger)
        model = ModelBridge(applicationContext, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        voice?.dispose()
        voice = null
        wake?.dispose()
        wake = null
        phone?.dispose()
        phone = null
        files?.dispose()
        files = null
        store?.dispose()
        store = null
        library?.dispose()
        library = null
        model?.dispose()
        model = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        files?.onActivityResult(requestCode, resultCode, data)
        library?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        voice?.onPermissionResult(requestCode, grantResults)
        wake?.onPermissionResult(requestCode)
        phone?.onPermissionResult(requestCode, grantResults)
    }

    override fun onStart() {
        super.onStart()
        WakeService.resting = false
        WakeService.appVisible = true
        WakeService.startIfEnabled(this)
    }

    // Uygulama ekrandan gidince sohbet biter, mikrofon "Hey Yako" beklemeye geçer.
    override fun onStop() {
        voice?.quiet()
        showOverLock(false)
        WakeService.appVisible = false
        super.onStop()
    }

    /** Yalnızca Yako çağrıldığında ekranı yakar ve kilidin üstünde görünür. */
    private fun showOverLock(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(show)
            setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) window.addFlags(flags) else window.clearFlags(flags)
        }
    }
}
