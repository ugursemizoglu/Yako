package com.yakamoz.yako

import android.Manifest
import android.app.Activity
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Ayarlar ekranındaki "Hey Yako" bölümünün Android tarafı (lib/wake/wake.dart). */
class WakeBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/wake")
    private var enableResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
        WakeService.onWoken = { channel.invokeMethod("woken", null) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "enable" -> enable(result)
            "disable" -> {
                WakeService.setEnabled(activity, false)
                result.success(status())
            }
            "rest" -> {
                WakeService.resting = call.arguments as Boolean
                result.success(WakeService.waiting)
            }
            "openPermission" -> {
                activity.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.fromParts("package", activity.packageName, null),
                    ),
                )
                result.success(null)
            }
            "openAssistant" -> {
                try {
                    activity.startActivity(Intent(Settings.ACTION_VOICE_INPUT_SETTINGS))
                } catch (e: ActivityNotFoundException) {
                    activity.startActivity(Intent(Settings.ACTION_SETTINGS))
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun enable(result: MethodChannel.Result) {
        enableResult?.success(status())
        enableResult = result
        // Bildirim izni şart değil ama mikrofonun açık olduğu görünsün diye istenir.
        val wanted = buildList {
            add(Manifest.permission.RECORD_AUDIO)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        activity.requestPermissions(wanted.toTypedArray(), REQUEST)
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != REQUEST) return
        if (WakeService.hasMic(activity)) WakeService.setEnabled(activity, true)
        enableResult?.success(status())
        enableResult = null
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        WakeService.onWoken = null
    }

    private fun status() = mapOf(
        "enabled" to WakeService.isEnabled(activity),
        "mic" to WakeService.hasMic(activity),
        "canOpen" to WakeService.canOpenItself(activity),
        "assistant" to isAssistant(),
    )

    private fun isAssistant() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
        activity.getSystemService(RoleManager::class.java).isRoleHeld(RoleManager.ROLE_ASSISTANT)

    private companion object {
        const val REQUEST = 4102
    }
}
