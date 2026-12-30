package com.frezzdev.flowly

import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.os.Build

/** Attach only to this player's session. Unsupported effects never stop playback. */
class PlaybackEffects {
    private var session = -1
    private var eq: Equalizer? = null
    private var dynamics: AudioEffect? = null

    fun release() {
        runCatching { eq?.release() }
        runCatching { dynamics?.release() }
        eq = null
        dynamics = null
        session = -1
    }

    fun apply(id: Int, gains: List<Int>, normalize: Boolean): Boolean {
        if (id != session) release()
        if (id <= 0) return false
        session = id
        val adjusted = runCatching {
            if (gains.any { it != 0 }) {
                val effect = eq ?: Equalizer(0, id).also { eq = it }
                val bounds = effect.bandLevelRange
                for (band in 0 until effect.numberOfBands.toInt()) {
                    val frequency = effect.getCenterFreq(band.toShort()) / 1000
                    val db = gains[if (frequency < 400) 0 else if (frequency < 3000) 1 else 2]
                    val level = (db * 100).coerceIn(bounds[0].toInt(), bounds[1].toInt())
                    effect.setBandLevel(band.toShort(), level.toShort())
                }
                effect.enabled = true
            } else {
                eq?.release()
                eq = null
            }
        }.isSuccess
        val limited = runCatching {
            if (!normalize) {
                dynamics?.release()
                dynamics = null
            } else if (dynamics == null) {
                if (Build.VERSION.SDK_INT < 28) return false
                val effect = DynamicsProcessing(0, id, null)
                dynamics = effect
                effect.setLimiterAllChannelsTo(
                    DynamicsProcessing.Limiter(true, true, 0, 5f, 120f, 6f, -12f, 5f)
                )
                effect.enabled = true
            }
        }.isSuccess
        return adjusted && limited
    }
}
