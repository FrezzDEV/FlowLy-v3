package com.frezzdev.flowly

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors

object FlowLyExtractorExecutor {
    val portraits = java.util.concurrent.ThreadPoolExecutor(
        2, 2, 20L, java.util.concurrent.TimeUnit.SECONDS,
        java.util.concurrent.ArrayBlockingQueue<Runnable>(16)
    ).apply { allowCoreThreadTimeOut(true) }
    val executor = Executors.newFixedThreadPool(2)
}

class MainActivity : AudioServiceActivity() {

    private val effects = PlaybackEffects()

    override fun onDestroy() {
        effects.release()
        super.onDestroy()
    }

    private val trackStorage by lazy { TrackStorage(this) }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (!trackStorage.onResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PlaybackDiagnostics.install()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowly/playback_diagnostics")
            .setMethodCallHandler { call, result ->
                if (call.method == "takeError") result.success(PlaybackDiagnostics.take())
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowly/catalog")
            .setMethodCallHandler { call, result ->
                val uri = android.net.Uri.parse(call.arguments as? String ?: "")
                val domains = setOf("soundcloud.com", "bandcamp.com", "vk.com", "music.yandex.ru")
                if (call.method != "open" || uri.scheme != "https" || uri.host !in domains) {
                    result.notImplemented()
                } else {
                    try {
                        startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri))
                        result.success(null)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.error("NO_BROWSER", "No browser available", null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowly/effects")
            .setMethodCallHandler { call, result ->
                result.success(effects.apply(call.argument<Int>("session") ?: 0,
                    call.argument<List<Int>>("gains") ?: listOf(0, 0, 0),
                    call.argument<Boolean>("normalize") == true))
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowly/player_widget")
            .setMethodCallHandler { call, result ->
                if (call.method != "update") {
                    result.notImplemented()
                } else {
                    getSharedPreferences("playerWidget", MODE_PRIVATE).edit()
                        .putString("title", call.argument<String>("title"))
                        .putString("artist", call.argument<String>("artist"))
                        .putBoolean("playing", call.argument<Boolean>("playing") == true).apply()
                    PlayerWidget.refresh(this)
                    result.success(null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.frezzdev.flowly/track-storage")
            .setMethodCallHandler(trackStorage)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.frezzdev.flowly/newpipe")
            .setMethodCallHandler { call, result ->
                if (call.method == "notificationSettings") {
                    try {
                        val intent = if (android.os.Build.VERSION.SDK_INT >= 26) {
                            android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                android.net.Uri.parse("package:$packageName"))
                        }
                        startActivity(intent)
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("UNAVAILABLE", "Settings unavailable", null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "artistPhoto") {
                    val name = call.argument<String>("name") ?: ""
                    val started = android.os.SystemClock.elapsedRealtime()
                    try {
                        FlowLyExtractorExecutor.portraits.execute {
                            val url = if (android.os.SystemClock.elapsedRealtime() - started >= 3000) null
                            else runCatching { FlowLyNewPipe.artistPhoto(name) }.getOrNull()
                            Handler(Looper.getMainLooper()).post { result.success(url) }
                        }
                    } catch (_: java.util.concurrent.RejectedExecutionException) {
                        result.success(null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "fetchPlaylist") {
                    val playlistId = call.argument<String>("playlistId") ?: ""
                    val limit = call.argument<Int>("limit") ?: 500
                    FlowLyExtractorExecutor.executor.execute {
                        try {
                            val playlist = FlowLyNewPipe.fetchPlaylist(playlistId, limit)
                            Handler(Looper.getMainLooper()).post { result.success(playlist) }
                        } catch (error: Throwable) {
                            Handler(Looper.getMainLooper()).post { result.error("NEWPIPE_PLAYLIST_FAILED", error.message ?: error.javaClass.name, null) }
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "searchCatalog" || call.method == "resolveCatalog") {
                    val provider = call.argument<String>("provider").orEmpty()
                    val query = call.argument<String>("query").orEmpty()
                    val id = call.argument<String>("id").orEmpty()
                    val quality = call.argument<String>("quality") ?: "high"
                    FlowLyExtractorExecutor.executor.execute {
                        try {
                            val data = if (call.method == "searchCatalog")
                                FlowLyNewPipe.searchCatalog(provider, query)
                            else FlowLyNewPipe.resolveCatalog(provider, id, quality)
                            Handler(Looper.getMainLooper()).post { result.success(data) }
                        } catch (_: Exception) {
                            Handler(Looper.getMainLooper()).post {
                                result.error("CATALOG_UNAVAILABLE", "Full track unavailable", null)
                            }
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "searchMusic") {
                    val query = call.argument<String>("query") ?: ""
                    FlowLyExtractorExecutor.executor.execute {
                        try {
                            val rows = FlowLyNewPipe.searchMusic(query)
                            Handler(Looper.getMainLooper()).post { result.success(rows) }
                        } catch (error: Throwable) {
                            Handler(Looper.getMainLooper()).post { result.error("NEWPIPE_SEARCH_FAILED", error.message ?: error.javaClass.name, null) }
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "isWifi") {
                    val connectivity = getSystemService(android.net.ConnectivityManager::class.java)
                    val caps = connectivity?.getNetworkCapabilities(connectivity.activeNetwork)
                    result.success(caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true)
                    return@setMethodCallHandler
                }
                if (call.method == "isMetered") {
                    val connectivity = getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                    result.success(connectivity.isActiveNetworkMetered)
                    return@setMethodCallHandler
                }
                if (call.method != "resolveAudioStream") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val videoId = call.argument<String>("videoId")
                val quality = call.argument<String>("quality") ?: "high"
                if (videoId.isNullOrBlank()) {
                    result.error("INVALID_VIDEO_ID", "videoId is required", null)
                    return@setMethodCallHandler
                }
                FlowLyExtractorExecutor.executor.execute {
                    try {
                        val stream = FlowLyNewPipe.resolveAudioStream(videoId, quality)
                        Handler(Looper.getMainLooper()).post { result.success(stream) }
                    } catch (error: Throwable) {
                        Handler(Looper.getMainLooper()).post { result.error("NEWPIPE_EXTRACTION_FAILED", error.message ?: error.javaClass.name, null) }
                    }
                }
            }
    }

}
