package com.yakamoz.yako

import android.content.Context
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

/**
 * Dart'ın tuttuğu küçük verileri uygulamanın kendi klasöründe saklar (lib/notes/store.dart).
 * Yazarken telefon kapanırsa eski hali kalır.
 */
class StoreBridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/store")

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val file = AtomicFile(File(context.noBackupFilesDir, "${call.argument<String>("name")}.json"))
        try {
            when (call.method) {
                "read" -> result.success(
                    try {
                        file.readFully().toString(Charsets.UTF_8)
                    } catch (e: FileNotFoundException) {
                        null
                    },
                )
                "write" -> {
                    val stream = file.startWrite()
                    try {
                        stream.write(call.argument<String>("text")!!.toByteArray())
                        file.finishWrite(stream)
                    } catch (e: IOException) {
                        file.failWrite(stream)
                        throw e
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: IOException) {
            result.error("failed", null, null)
        }
    }

    fun dispose() = channel.setMethodCallHandler(null)
}
