package com.yakamoz.yako

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File

/** 16 kHz sesin içinde "Hey Yako" sözünü ve hatırlatmaya verilen cevabı arar. Tek iş parçacığı içindir. */
class WakeDetector(private val model: Model) : AutoCloseable {
    private val recognizer = Recognizer(model, SAMPLE_RATE.toFloat(), GRAMMAR).apply {
        setWords(true)
    }

    /** Ses parçasını işler; uyandırma sözü bittiyse true döner. */
    fun accept(samples: ShortArray, count: Int): Boolean =
        recognizer.acceptWaveForm(samples, count) && isWake(recognizer.result)

    fun reset() = recognizer.reset()

    // Hatırlatma çalmadıkça gerekmez.
    private var answers: Recognizer? = null

    /** Yeni soru: önceki sesler cevap sayılmasın. */
    fun resetAnswer() {
        answers?.reset()
    }

    /** "Tamam" dendiyse true, "ertele" dendiyse false, yoksa null. */
    fun acceptAnswer(samples: ShortArray, count: Int): Boolean? {
        val current = answers
            ?: Recognizer(model, SAMPLE_RATE.toFloat(), ANSWER_GRAMMAR)
                .apply { setWords(true) }.also { answers = it }
        return if (current.acceptWaveForm(samples, count)) answerIn(current.result) else null
    }

    override fun close() {
        answers?.close()
        recognizer.close()
        model.close()
    }

    companion object {
        const val SAMPLE_RATE = 16000
        private const val ASSETS = "model-tr"

        // Beş doğal sesle denendi: 30 çağrının 26sı yakalandı, 189 başka sözün 2si yanıldı.
        private const val MIN_NAME_CONFIDENCE = 0.9
        private const val MIN_CALL_CONFIDENCE = 0.5
        private const val MAX_GAP_SECONDS = 0.35

        private val CALLS = listOf("hey", "ey", "hay")

        // Modelin sözlüğünde "yako" yok; "yak o" aynı okunur.
        private val NAMES = listOf(listOf("yak", "o"), listOf("yakamoz"))

        // Benzer sözler de listede olmalı, yoksa model onları "yako"ya benzetir.
        private val DECOYS = listOf(
            "yak o", "yakamoz", "yakup", "yakın", "yaka", "yakala", "onu", "bey", "ne", "[unk]",
        )
        private val GRAMMAR = JSONArray(
            CALLS.flatMap { call -> NAMES.map { "$call ${it.joinToString(" ")}" } } + DECOYS,
        ).toString()

        // Altı sesle denendi: "tamam" 18/18, "ertele" 18/18. Yanlış "tamam" hatırlatmayı
        // kaybettirir, yanlış "ertele" yalnızca geciktirir; eşikler bu yüzden farklı.
        private const val MIN_DONE_CONFIDENCE = 0.9
        private const val MIN_SNOOZE_CONFIDENCE = 0.5

        // "Ertele" de sözlükte yok; benzer okunan parçalarla yakalanır.
        private val DONE = listOf("tamam", "tamamdır")
        private val SNOOZE = listOf("er te le", "erteledi", "erteledim")
        private val ANSWER_DECOYS = listOf(
            "tamamen", "zaman", "devam", "imam", "akşam", "selam", "adam", "tam", "ama",
            "erteleme", "ertesi", "erken", "erkek", "tel", "telefon", "elle", "terle", "ele", "ver", "[unk]",
        )
        private val ANSWER_GRAMMAR = JSONArray(DONE + SNOOZE + ANSWER_DECOYS).toString()

        /** Yalnızca sözün tamamı cevapsa; odadaki konuşmadan geçen "tamam" sayılmaz. */
        fun answerIn(json: String): Boolean? {
            val list = JSONObject(json).optJSONArray("result") ?: return null
            val words = List(list.length()) { Word(list.getJSONObject(it)) }
            val sure = words.minOfOrNull { it.confidence } ?: return null
            return when (words.joinToString(" ") { it.text }) {
                in DONE -> if (sure >= MIN_DONE_CONFIDENCE) true else null
                in SNOOZE -> if (sure >= MIN_SNOOZE_CONFIDENCE) false else null
                else -> null
            }
        }

        private class Word(json: JSONObject) {
            val text: String = json.getString("word")
            val confidence = json.getDouble("conf")
            val start = json.getDouble("start")
            val end = json.getDouble("end")
        }

        /** Söz "hey" + ad ile bitiyor ve arada duraklama yoksa true. */
        private fun isWake(json: String): Boolean {
            val list = JSONObject(json).optJSONArray("result") ?: return false
            val words = List(list.length()) { Word(list.getJSONObject(it)) }
            return NAMES.any { parts ->
                val name = words.takeLast(parts.size)
                val call = words.getOrNull(words.size - parts.size - 1)
                call != null && call.text in CALLS && call.confidence >= MIN_CALL_CONFIDENCE &&
                    name.map { it.text } == parts &&
                    name.all { it.confidence >= MIN_NAME_CONFIDENCE } &&
                    name.first().start - call.end <= MAX_GAP_SECONDS
            }
        }

        /** Vosk dosya yolu istediği için modeli ilk seferde uygulama klasörüne açar. */
        fun open(context: Context): WakeDetector {
            val target = File(context.noBackupFilesDir, ASSETS)
            val done = File(target, "tamam")
            if (!done.exists()) {
                target.deleteRecursively()
                copy(context, ASSETS, target)
                done.createNewFile()
            }
            return WakeDetector(Model(target.path))
        }

        private fun copy(context: Context, asset: String, target: File) {
            val children = context.assets.list(asset).orEmpty()
            if (children.isEmpty()) {
                context.assets.open(asset).use { input ->
                    target.outputStream().use { input.copyTo(it) }
                }
            } else {
                target.mkdirs()
                children.forEach { copy(context, "$asset/$it", File(target, it)) }
            }
        }
    }
}
