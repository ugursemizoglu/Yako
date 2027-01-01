package com.yakamoz.yako

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Dart tarafındaki AndroidVoice'un karşılığı. Hata kodlarının Türkçe metinleri
 * lib/voice/voice.dart içindedir. Bütün alanlara ana iş parçacığından erişilir.
 */
class VoiceBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/voice")
    private val main = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var listenResult: MethodChannel.Result? = null
    private var listenLanguage = TURKISH
    private var awaitingPermission = false

    /** Dil başına bir ses motoru: derste cümle ile Türkçe söz art arda okunur. */
    private val engines = HashMap<String, TextToSpeech>()
    private val ready = HashSet<String>()
    private val clips = ClipPlayer(activity)
    private var speakResult: MethodChannel.Result? = null
    private var speakText = ""
    private var speakLanguage = TURKISH
    private var speakRate = 1f
    private var utterance = 0
    private val mouth = MouthTrack()

    init {
        channel.setMethodCallHandler(this)
        openTts(TURKISH, engine = null) // İlk cevap ses motorunun açılmasını beklemesin.
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listen" -> listen(call.argument("language")!!, result)
            "cancelListening" -> {
                cancelListening()
                result.success(null)
            }
            "speak" -> speak(
                call.argument("text")!!,
                call.argument("language")!!,
                call.argument<Double>("rate")!!.toFloat(),
                result,
            )
            "play" -> play(
                call.argument("uri")!!,
                call.argument("from")!!,
                call.argument("to")!!,
                call.argument<Double>("rate")!!.toFloat(),
                result,
            )
            "stopSpeaking" -> {
                stopSpeaking()
                result.success(null)
            }
            "release" -> {
                clips.release()
                releaseFocus()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Dinlemeyi iptal eder, susar ve çalan medyayı serbest bırakır. */
    fun quiet() {
        cancelListening()
        stopSpeaking()
        clips.release()
        releaseFocus()
    }

    // --- Ses önceliği: sohbet sürerken müzik duraklar, bitince kaldığı yerden çalar ---

    private val audio = activity.getSystemService(AudioManager::class.java)
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change == AudioManager.AUDIOFOCUS_LOSS) focused = false
    }
    private var focused = false

    @Suppress("DEPRECATION")
    private fun holdFocus() {
        if (focused) return
        focused = audio.requestAudioFocus(
            focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
        ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    @Suppress("DEPRECATION")
    private fun releaseFocus() {
        if (focused) audio.abandonAudioFocus(focusListener)
        focused = false
    }

    fun dispose() {
        quiet()
        channel.setMethodCallHandler(null)
        engines.values.forEach { it.shutdown() }
        engines.clear()
        ready.clear()
    }

    // --- Dinleme ---

    private fun listen(language: String, result: MethodChannel.Result) {
        if (listenResult != null) {
            result.error("busy", null, null)
            return
        }
        listenResult = result
        listenLanguage = language
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            startRecognizer()
        } else {
            awaitingPermission = true
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MIC_REQUEST)
        }
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != MIC_REQUEST || !awaitingPermission) return
        awaitingPermission = false
        if (listenResult == null) return
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            startRecognizer()
        } else {
            finishListening { it.error("mic_denied", null, null) }
        }
    }

    private fun cancelListening() {
        if (listenResult != null) finishListening { it.success(null) }
    }

    private fun startRecognizer() {
        ReminderService.handOver()
        holdFocus()
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
            finishListening { it.error("unavailable", null, null) }
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, listenLanguage)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        val current = SpeechRecognizer.createSpeechRecognizer(activity)
        recognizer = current
        current.setRecognitionListener(Listener(current, intent))
        current.startListening(intent)
    }

    private fun finishListening(answer: (MethodChannel.Result) -> Unit) {
        recognizer?.destroy()
        recognizer = null
        val result = listenResult ?: return
        listenResult = null
        answer(result)
    }

    private inner class Listener(
        private val owner: SpeechRecognizer,
        private val intent: Intent,
    ) : RecognitionListener {
        // Eski bir dinlemeden geç gelen haberler yeni dinlemeyi etkilemesin.
        private val current get() = recognizer === owner

        override fun onPartialResults(partialResults: Bundle) {
            val text = partialResults.bestText()
            if (current && text.isNotEmpty()) channel.invokeMethod("partial", text)
        }

        override fun onResults(results: Bundle) {
            if (!current) return
            val text = results.bestText()
            finishListening {
                if (text.isEmpty()) it.error("no_speech", null, null) else it.success(text)
            }
        }

        override fun onError(error: Int) {
            if (!current) return
            val code = when (error) {
                SpeechRecognizer.ERROR_NO_MATCH,
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "no_speech"
                SpeechRecognizer.ERROR_NETWORK,
                SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network"
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "mic_denied"
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "language"
                else -> "failed"
            }
            if (code == "language" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                owner.triggerModelDownload(intent)
            }
            finishListening { it.error(code, "SpeechRecognizer $error", null) }
        }

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    private fun Bundle.bestText(): String =
        getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim().orEmpty()

    // --- Konuşma ---

    private fun speak(text: String, language: String, rate: Float, result: MethodChannel.Result) {
        stopSpeaking()
        speakResult = result
        speakText = text
        speakLanguage = language
        speakRate = rate
        if (language in ready) {
            startSpeaking()
        } else if (language !in engines) {
            openTts(language, engine = null)
        }
    }

    /** Dosyadaki bir cümleyi kendi sesinden çalar. */
    private fun play(uri: String, from: Int, to: Int, rate: Float, result: MethodChannel.Result) {
        stopSpeaking()
        holdFocus()
        speakResult = result
        speakLanguage = ""
        clips.play(uri, from, to, rate) { ok ->
            finishSpeaking { if (ok) it.success(null) else it.error("no_clip", null, null) }
        }
    }

    /** Önce telefonun varsayılan sesini, o dil yoksa Google'ınkini dener. */
    private fun openTts(language: String, engine: String?) {
        engines[language] = TextToSpeech(activity, { status ->
            main.post { onTtsOpened(status, language, engine) }
        }, engine)
    }

    private fun onTtsOpened(status: Int, language: String, engine: String?) {
        val opened = engines[language] ?: return
        val waiting = speakResult != null && speakLanguage == language
        if (status == TextToSpeech.SUCCESS &&
            opened.setLanguage(Locale.forLanguageTag(language)) >= TextToSpeech.LANG_AVAILABLE
        ) {
            opened.setOnUtteranceProgressListener(progress)
            ready += language
            if (waiting) startSpeaking()
            return
        }
        opened.shutdown()
        engines -= language
        if (engine == null) {
            openTts(language, GOOGLE_TTS)
        } else if (waiting) {
            finishSpeaking { it.error("no_voice", null, null) }
        }
    }

    private fun startSpeaking() {
        val id = (++utterance).toString()
        mouth.reset()
        val tts = engines[speakLanguage]
        tts?.setSpeechRate(speakRate)
        val status = tts?.speak(speakText, TextToSpeech.QUEUE_FLUSH, null, id)
        if (status != TextToSpeech.SUCCESS) {
            // Ses hizmeti kapanmış olabilir; sonraki sefere yeniden açılsın.
            tts?.shutdown()
            engines -= speakLanguage
            ready -= speakLanguage
            finishSpeaking { it.error("failed", null, null) }
        }
    }

    private fun moveMouth(id: String) {
        if (speakResult == null || id != utterance.toString()) return
        mouth.levelNow()?.let { channel.invokeMethod("mouth", it) }
        main.postDelayed({ moveMouth(id) }, MouthTrack.STEP_MS)
    }

    private fun stopSpeaking() {
        utterance++
        engines.values.forEach { it.stop() }
        clips.stop()
        finishSpeaking { it.success(null) }
    }

    private fun finishSpeaking(answer: (MethodChannel.Result) -> Unit) {
        val result = speakResult ?: return
        speakResult = null
        answer(result)
    }

    private val progress = object : UtteranceProgressListener() {
        override fun onBeginSynthesis(id: String, rate: Int, format: Int, channels: Int) =
            mouth.begin(rate, format, channels)

        override fun onAudioAvailable(id: String, audio: ByteArray) = mouth.add(audio)

        override fun onStart(id: String) {
            main.post {
                if (id == utterance.toString()) {
                    mouth.play()
                    moveMouth(id)
                }
            }
        }

        override fun onDone(id: String) {
            Log.d("Yako", "Ağız ölçümü: ${mouth.size} parça")
            end(id) { it.success(null) }
        }
        override fun onStop(id: String, interrupted: Boolean) = end(id) { it.success(null) }
        override fun onError(id: String, errorCode: Int) =
            end(id) { it.error("failed", "TextToSpeech $errorCode", null) }

        @Deprecated("Deprecated in Java")
        override fun onError(id: String) = onError(id, TextToSpeech.ERROR)

        private fun end(id: String, answer: (MethodChannel.Result) -> Unit) {
            main.post { if (id == utterance.toString()) finishSpeaking(answer) }
        }
    }

    private companion object {
        const val MIC_REQUEST = 4101
        const val TURKISH = "tr-TR"
        const val GOOGLE_TTS = "com.google.android.tts"
    }
}
