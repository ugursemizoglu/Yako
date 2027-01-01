package com.yakamoz.yako

import android.content.Context
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper

/**
 * Ses veya videonun bir cümlelik parçasını çalar; videonun yalnızca sesi duyulur.
 * Aynı dosyanın sonraki cümlesi için oynatıcı açık tutulur. Ana iş parçacığında kullanılır.
 */
class ClipPlayer(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var source = ""
    private var ready = false

    /** Çalan parça; susturulunca boşalır, geç gelen haberler yok sayılır. */
    private var clip: Clip? = null

    private class Clip(val from: Int, val to: Int, val rate: Float, val done: (Boolean) -> Unit)

    /** [done] parça bitince true, çalınamazsa false alır; [stop] edilirse çağrılmaz. */
    fun play(uri: String, from: Int, to: Int, rate: Float, done: (Boolean) -> Unit) {
        stop()
        clip = Clip(from, to, rate, done)
        if (ready && source == uri) return seek()
        release(keepClip = true)
        source = uri
        val fresh = MediaPlayer()
        player = fresh
        fresh.setOnPreparedListener {
            if (player === fresh) {
                ready = true
                seek()
            }
        }
        fresh.setOnSeekCompleteListener { if (player === fresh) start() }
        fresh.setOnCompletionListener { if (player === fresh) finish(true) }
        fresh.setOnErrorListener { _, _, _ ->
            if (player === fresh) fail()
            true
        }
        try {
            fresh.setDataSource(context, Uri.parse(uri))
            fresh.prepareAsync()
        } catch (e: Exception) {
            fail()
        }
    }

    private fun seek() {
        val from = clip?.from ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            player?.seekTo(from.toLong(), MediaPlayer.SEEK_CLOSEST)
        } else {
            player?.seekTo(from)
        }
    }

    private fun start() {
        val current = player ?: return
        val playing = clip ?: return
        try {
            current.playbackParams = current.playbackParams.setSpeed(playing.rate)
            current.start()
        } catch (e: RuntimeException) {
            return fail()
        }
        watch(playing)
    }

    private fun watch(playing: Clip) {
        if (clip !== playing) return
        if ((player?.currentPosition ?: return) >= playing.to) return finish(true)
        main.postDelayed({ watch(playing) }, 30)
    }

    private fun finish(ok: Boolean) {
        val playing = clip ?: return
        stop()
        playing.done(ok)
    }

    private fun fail() {
        val playing = clip
        release()
        playing?.done?.invoke(false)
    }

    fun stop() {
        clip = null
        main.removeCallbacksAndMessages(null)
        if (ready && player?.isPlaying == true) player?.pause()
    }

    fun release(keepClip: Boolean = false) {
        if (!keepClip) clip = null
        main.removeCallbacksAndMessages(null)
        player?.release()
        player = null
        source = ""
        ready = false
    }
}
