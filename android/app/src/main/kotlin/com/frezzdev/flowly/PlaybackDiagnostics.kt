package com.frezzdev.flowly

import android.os.SystemClock
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.Log
import androidx.media3.datasource.HttpDataSource
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLException

// just_audio maps Media3 source failures to code 0. Keep only the structured
// fields of the last failure until the corresponding Dart callback arrives.
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
object PlaybackDiagnostics : Log.Logger by Log.Logger.DEFAULT {
    private var pending: Map<String, Any>? = null
    private var recordedAt = 0L

    fun install() {
        Log.setLogger(this)
    }

    override fun e(tag: String, message: String, throwable: Throwable?) {
        if (tag == "ExoPlayerImplInternal" && throwable is PlaybackException) {
            val causes = generateSequence<Throwable>(throwable) { it.cause }.take(10).toList()
            val response = causes.filterIsInstance<HttpDataSource.InvalidResponseCodeException>()
                .firstOrNull()
            val reason = when {
                response != null -> "http"
                causes.any { it is UnknownHostException } -> "dns"
                causes.any { it is SocketTimeoutException } -> "timeout"
                causes.any { it is SSLException } -> "tls"
                else -> "player"
            }
            synchronized(this) {
                recordedAt = SystemClock.elapsedRealtime()
                pending = buildMap {
                    put("exo_code", throwable.errorCode)
                    put("exo_name", throwable.errorCodeName)
                    put("reason", reason)
                    if (response != null) put("http_status", response.responseCode)
                }
            }
        }
        Log.Logger.DEFAULT.e(tag, message, throwable)
    }

    @Synchronized
    fun take(): Map<String, Any>? {
        val details = pending
        pending = null
        return if (SystemClock.elapsedRealtime() - recordedAt in 0L..3000L) details else null
    }
}
