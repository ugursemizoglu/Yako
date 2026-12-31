package com.yakamoz.yako

import android.media.AudioFormat
import android.os.SystemClock
import kotlin.math.sqrt

/**
 * Ses motorunun ürettiği sesten ağız açıklığını çıkarır. Ses, çalınmadan önce
 * parça parça gelir; [levelNow] çalma anına karşılık gelen değeri verir.
 */
class MouthTrack {
    private val levels = ArrayList<Float>()
    private var window = 0
    private var sum = 0.0
    private var count = 0
    private var loudest = QUIET
    private var startedAt = 0L

    val size: Int
        @Synchronized get() = levels.size

    @Synchronized
    fun reset() {
        levels.clear()
        window = 0
        sum = 0.0
        count = 0
        loudest = QUIET
        startedAt = 0
    }

    @Synchronized
    fun begin(rate: Int, format: Int, channels: Int) {
        window = if (format == AudioFormat.ENCODING_PCM_16BIT) {
            (rate * channels * STEP_MS / 1000).toInt()
        } else {
            0 // Bilinmeyen biçim: ağız kendi ritmiyle oynar.
        }
    }

    @Synchronized
    fun add(pcm: ByteArray) {
        if (window == 0) return
        for (i in 0 until pcm.size - 1 step 2) {
            val sample = (pcm[i + 1].toInt() shl 8) or (pcm[i].toInt() and 0xFF)
            sum += sample.toDouble() * sample
            if (++count == window) {
                val level = sqrt(sum / count).toFloat()
                loudest = maxOf(loudest, level)
                levels += level
                sum = 0.0
                count = 0
            }
        }
    }

    @Synchronized
    fun play() {
        startedAt = SystemClock.uptimeMillis()
    }

    /** 0-1 arası açıklık; ses bilgisi yoksa null. */
    @Synchronized
    fun levelNow(): Double? {
        if (levels.isEmpty() || startedAt == 0L) return null
        val index = ((SystemClock.uptimeMillis() - startedAt) / STEP_MS).toInt()
        val level = levels.getOrNull(index) ?: return 0.0
        return (level / loudest).toDouble().coerceIn(0.0, 1.0)
    }

    companion object {
        const val STEP_MS = 40L
        private const val QUIET = 1500f
    }
}
