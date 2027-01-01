package com.yakamoz.yako

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Yedek dosyası (lib/backup/files.dart). Dosyayı kullanıcı Android'in kendi ekranında
 * seçer; bu yüzden depolama izni gerekmez ve yalnızca seçilen dosyaya ulaşılır.
 */
class FileBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/files")
    private var result: MethodChannel.Result? = null
    private var text = ""

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val (intent, request) = when (call.method) {
            "save" -> {
                text = call.argument("text")!!
                Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/json")
                    .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")) to SAVE
            }
            // Bazı dosya uygulamaları JSON türünü tanımaz; içeriği Dart denetler.
            "open" -> Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*") to OPEN
            else -> return result.notImplemented()
        }
        this.result?.success(null)
        this.result = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(
                intent.addCategory(Intent.CATEGORY_OPENABLE), request,
            )
        } catch (e: ActivityNotFoundException) {
            this.result = null
            result.error("no_app", null, null)
        }
    }

    fun onActivityResult(request: Int, code: Int, data: Intent?) {
        if (request != SAVE && request != OPEN) return
        val waiting = result ?: return
        result = null
        val uri = data?.data
        if (code != Activity.RESULT_OK || uri == null) return waiting.success(null)
        val content = text
        // Dosya Drive gibi bir yerde olabilir; ekran donmasın.
        thread {
            val answer: () -> Unit = try {
                val value: Any = if (request == SAVE) write(uri, content) else read(uri)
                ({ waiting.success(value) })
            } catch (e: TooBig) {
                ({ waiting.error("too_big", null, null) })
            } catch (e: Exception) {
                Log.w("Yako", "Yedek dosyasına ulaşılamadı", e)
                ({ waiting.error("failed", null, null) })
            }
            activity.runOnUiThread(answer)
        }
    }

    private fun write(uri: Uri, content: String): Boolean {
        val stream = activity.contentResolver.openOutputStream(uri, "wt") ?: throw IOException()
        stream.use { it.write(content.toByteArray()) }
        return true
    }

    private fun read(uri: Uri): String {
        val stream = activity.contentResolver.openInputStream(uri) ?: throw IOException()
        val bytes = ByteArrayOutputStream()
        stream.use {
            val chunk = ByteArray(8192)
            while (true) {
                val count = it.read(chunk)
                if (count < 0) break
                bytes.write(chunk, 0, count)
                if (bytes.size() > MAX_BYTES) throw TooBig()
            }
        }
        return bytes.toString("UTF-8")
    }

    fun dispose() = channel.setMethodCallHandler(null)

    private class TooBig : Exception()

    private companion object {
        const val SAVE = 4104
        const val OPEN = 4105
        const val MAX_BYTES = 5 * 1024 * 1024
    }
}
