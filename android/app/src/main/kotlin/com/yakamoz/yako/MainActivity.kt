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

    override fun onCreate(savedInstanceState: Bundle?) {
        showOverLock(intent.getBooleanExtra(WakeService.EXTRA_WOKEN, false))
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        showOverLock(intent.getBooleanExtra(WakeService.EXTRA_WOKEN, false))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        voice = VoiceBridge(this, messenger)
        wake = WakeBridge(this, messenger)
        phone = PhoneBridge(this, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        voice?.dispose()
        voice = null
        wake?.dispose()
        wake = null
        phone?.dispose()
        phone = null
        super.cleanUpFlutterEngine(flutterEngine)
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

    /** Yalnızca "Hey Yako" ile açıldığında ekranı yakar ve kilidin üstünde görünür. */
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
