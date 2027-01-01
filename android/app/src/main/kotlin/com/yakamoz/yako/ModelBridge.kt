package com.yakamoz.yako

import android.app.ActivityManager
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.concurrent.thread

/**
 * Telefonda çalışan Gemma 4 E2B (lib/ai/local_model.dart). Model ayrı indirilir, yalnızca
 * ders sohbetinde kullanılır, ders bitince bellekten çıkar. Söylenenler telefonda kalır.
 */
class ModelBridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/model")
    private val main = Handler(Looper.getMainLooper())
    private val prefs = context.getSharedPreferences("model", Context.MODE_PRIVATE)
    private val downloads = context.getSystemService(DownloadManager::class.java)

    /** DownloadManager yalnızca buraya yazabilir; uygulama silinince dosya da silinir. */
    private val file get() = context.getExternalFilesDir(null)?.let { File(it, NAME) }

    /** Modelin bütün işleri sırayla burada yapılır. */
    private val worker = Executors.newSingleThreadExecutor()
    private var engine: Engine? = null

    @Volatile
    private var conversation: Conversation? = null

    /** Açık sohbetin bildikleri: sistem sözü, ardından sırayla sözler. */
    private var known: List<String> = emptyList()

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "download" -> download(result)
            "delete" -> {
                delete()
                result.success(status())
            }
            "use" -> {
                prefs.edit().putBoolean(USE, call.arguments as Boolean).apply()
                result.success(status())
            }
            "reply" -> run(result) {
                reply(call.argument("system")!!, call.argument("messages")!!)
            }
            "warm" -> run(result) { open(); null }
            "cancel" -> {
                cancel()
                result.success(null)
            }
            "close" -> {
                cancel()
                run(result) { close(); null }
            }
            else -> result.notImplemented()
        }
    }

    // --- Dosya ---

    private fun status(): Map<String, Any> {
        val base = mapOf("use" to prefs.getBoolean(USE, true), "total" to SIZE)
        fun of(state: String, done: Long = 0) = base + mapOf("state" to state, "done" to done)
        if (prefs.getBoolean(VERIFIED, false)) {
            if (file?.length() == SIZE) return of("ready", SIZE)
            prefs.edit().remove(VERIFIED).apply()
        }
        if (verifying) return of("verifying", SIZE)
        val id = prefs.getLong(DOWNLOAD, -1)
        if (id < 0) return of(if (prefs.getBoolean(FAILED, false)) "failed" else "none")
        downloads.query(DownloadManager.Query().setFilterById(id)).use {
            if (it.moveToFirst()) {
                fun long(name: String) = it.getLong(it.getColumnIndexOrThrow(name))
                val done = long(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                when (long(DownloadManager.COLUMN_STATUS).toInt()) {
                    DownloadManager.STATUS_SUCCESSFUL -> {
                        verify()
                        return of("verifying", SIZE)
                    }
                    DownloadManager.STATUS_PAUSED -> return of("waiting", done)
                    DownloadManager.STATUS_FAILED ->
                        Log.w(TAG, "İndirilemedi: ${long(DownloadManager.COLUMN_REASON)}")
                    else -> return of("downloading", done)
                }
            }
        }
        discard(failed = true)
        return of("failed")
    }

    private fun download(result: MethodChannel.Result) {
        val target = file ?: return result.error("no_space", null, null)
        val memory = ActivityManager.MemoryInfo()
        context.getSystemService(ActivityManager::class.java).getMemoryInfo(memory)
        if (memory.totalMem < MIN_MEMORY) return result.error("weak", null, null)
        if (target.parentFile!!.usableSpace < SIZE + SPARE) {
            return result.error("no_space", null, null)
        }
        if (status()["state"] !in listOf("none", "failed")) return result.success(status())
        target.delete()
        val id = downloads.enqueue(
            DownloadManager.Request(Uri.parse(URL))
                .setTitle("Yako'nun telefondaki modeli")
                .setDestinationInExternalFilesDir(context, null, NAME)
                .setAllowedOverMetered(false)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE),
        )
        prefs.edit().putLong(DOWNLOAD, id).remove(FAILED).apply()
        result.success(status())
    }

    private fun delete() {
        cancel()
        worker.execute { close() }
        discard(failed = false)
    }

    private fun discard(failed: Boolean) {
        val id = prefs.getLong(DOWNLOAD, -1)
        if (id >= 0) downloads.remove(id) // Yarım dosyayı da siler.
        prefs.edit().remove(DOWNLOAD).remove(VERIFIED).putBoolean(FAILED, failed).apply()
        file?.delete()
    }

    @Volatile
    private var verifying = false

    /** İnen dosya beklenenin aynısı mı? Değilse silinir. */
    private fun verify() {
        verifying = true
        thread(name = "model-denetim") {
            val ok = try {
                file?.length() == SIZE && sha256(file!!) == SHA256
            } catch (e: Exception) {
                Log.w(TAG, "Model okunamadı", e)
                false
            }
            main.post {
                verifying = false
                // Bu sırada silinmiş olabilir.
                if (prefs.getLong(DOWNLOAD, -1) < 0) return@post
                // DownloadManager kaydı silinirse dosya da silinir; kayıt bu yüzden durur.
                if (ok) prefs.edit().putBoolean(VERIFIED, true).apply() else discard(failed = true)
            }
        }
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use {
            val buffer = ByteArray(1 shl 20)
            while (true) {
                val count = it.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    // --- Model ---

    private fun run(result: MethodChannel.Result, work: () -> Any?) = worker.execute {
        val outcome = runCatching(work)
        main.post {
            outcome.fold(result::success) {
                Log.w(TAG, "Model cevap veremedi", it)
                result.error("failed", null, null)
            }
        }
    }

    private fun open(): Engine {
        engine?.let { return it }
        check(prefs.getBoolean(VERIFIED, false)) { "Model hazır değil" }
        val opened = Engine(
            EngineConfig(
                modelPath = file!!.path,
                backend = Backend.CPU(),
                maxNumTokens = MAX_TOKENS,
                cacheDir = context.cacheDir.path,
            ),
        )
        try {
            opened.initialize()
        } catch (e: Exception) {
            opened.close()
            throw e
        }
        engine = opened
        return opened
    }

    /** [messages] sırayla kullanıcı ve Yako'nun sözleridir, kullanıcınınkiyle biter. */
    private fun reply(system: String, messages: List<String>): String {
        val engine = open()
        val before = listOf(system) + messages.dropLast(1)
        // Sohbet sürüyorsa eskisi baştan okunmaz; yoksa her cevap saniyelerce gecikir.
        val current = conversation?.takeIf { known == before } ?: run {
            conversation?.close()
            conversation = null
            engine.createConversation(
                ConversationConfig(
                    systemInstruction = Contents.of(system),
                    initialMessages = messages.dropLast(1).mapIndexed { i, text ->
                        if (i % 2 == 0) Message.user(text) else Message.model(text)
                    },
                ),
            ).also { conversation = it }
        }
        known = emptyList() // Yarıda kalırsa bu sohbet bir daha kullanılmaz.
        val answer = current.sendMessage(messages.last()).toString().trim()
        known = before + messages.last() + answer
        return answer
    }

    /** Süren cevabı keser. */
    private fun cancel() {
        try {
            conversation?.cancelProcess()
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cevap kesilemedi", e)
        }
    }

    private fun close() {
        conversation?.close()
        conversation = null
        known = emptyList()
        engine?.close()
        engine = null
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        cancel()
        worker.execute { close() }
        worker.shutdown()
    }

    private companion object {
        const val TAG = "YakoModel"
        const val USE = "use"
        const val DOWNLOAD = "download"
        const val VERIFIED = "verified"
        const val FAILED = "failed"
        const val MAX_TOKENS = 4096
        const val MIN_MEMORY = 5_500_000_000L
        const val SPARE = 1_000_000_000L

        // Sürüm sabit; dosya değişirse denetim tutmaz.
        const val NAME = "gemma-4-E2B-it.litertlm"
        const val URL = "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/" +
            "resolve/c6a1202a829ddd234650c1adaebfa7215c935c8b/$NAME"
        const val SIZE = 2_481_831_936L
        const val SHA256 = "3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415"
    }
}
