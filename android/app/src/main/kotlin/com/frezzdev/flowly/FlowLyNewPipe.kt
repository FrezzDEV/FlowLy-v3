package com.frezzdev.flowly

import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.Page
import org.schabi.newpipe.extractor.playlist.PlaylistInfo
import org.schabi.newpipe.extractor.search.SearchInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import java.net.HttpURLConnection
import java.net.URL

private class FlowLyNewPipeDownloader : Downloader() {
    override fun execute(request: Request): Response {
        val connection = URL(request.url()).openConnection() as HttpURLConnection
        connection.connectTimeout = 30_000
        connection.readTimeout = 30_000
        connection.instanceFollowRedirects = true
        connection.requestMethod = request.httpMethod()
        request.headers().forEach { (name, values) ->
            values.forEach { value -> connection.addRequestProperty(name, value) }
        }
        if (request.headers().keys.none { it.equals("User-Agent", ignoreCase = true) }) {
            connection.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36")
        }
        request.dataToSend()?.let { body ->
            connection.doOutput = true
            connection.outputStream.use { it.write(body) }
        }
        val code = connection.responseCode
        if (code == 429) {
            connection.disconnect()
            throw ReCaptchaException("YouTube requested a reCAPTCHA challenge", request.url())
        }
        val stream = if (code >= 400) connection.errorStream else connection.inputStream
        val body = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
        val headers = mutableMapOf<String, List<String>>()
        connection.headerFields.forEach { (name, values) ->
            if (name != null) headers[name] = values ?: emptyList()
        }
        return Response(code, connection.responseMessage ?: "", headers, body, connection.url.toString())
    }
}

object FlowLyNewPipe {
    @Volatile private var initialized = false

    @Synchronized
    private fun initialize() {
        if (!initialized) {
            NewPipe.init(FlowLyNewPipeDownloader())
            initialized = true
        }
    }

    fun fetchPlaylist(playlistId: String, limit: Int): Map<String, Any> {
        require(Regex("^[A-Za-z0-9_-]{10,80}$").matches(playlistId)) { "Invalid playlist ID" }
        initialize()
        val url = "https://www.youtube.com/playlist?list=$playlistId"
        val info = PlaylistInfo.getInfo(ServiceList.YouTube, url)
        val items = info.relatedItems.toMutableList()
        var page = info.nextPage
        while (items.size < limit && Page.isValid(page)) {
            val more = PlaylistInfo.getMoreItems(ServiceList.YouTube, url, page)
            items.addAll(more.items)
            page = more.nextPage
        }
        return mapOf(
            "title" to info.name,
            "tracks" to items.take(limit).map {
                mapOf(
                    "videoId" to (Regex("(?:v=|youtu\\.be/)([A-Za-z0-9_-]{11})").find(it.url)?.groupValues?.get(1) ?: ""),
                    "title" to it.name,
                    "uploader" to (it.uploaderName ?: ""),
                    "duration" to it.duration,
                    "thumbnail" to (it.thumbnails.maxByOrNull { image -> image.height }?.url ?: "")
                )
            }
        )
    }

    fun artistPhoto(name: String): String? {
        if (name.isBlank() || name.length > 180) return null
        initialize()
        val handler = ServiceList.YouTube.searchQHFactory.fromQuery(name, listOf("music_artists"), "")
        val artist = SearchInfo.getInfo(ServiceList.YouTube, handler).relatedItems
            .filterIsInstance<org.schabi.newpipe.extractor.channel.ChannelInfoItem>()
            .firstOrNull { it.name.trim().equals(name, ignoreCase = true) }
        return artist?.thumbnails?.maxByOrNull { it.height }?.url
    }

    fun searchMusic(query: String): List<Map<String, Any>> {
        require(query.length in 1..300) { "Invalid query" }
        initialize()
        val handler = ServiceList.YouTube.searchQHFactory.fromQuery(query, listOf("music_songs"), "")
        val info = SearchInfo.getInfo(ServiceList.YouTube, handler)
        return info.relatedItems.filterIsInstance<StreamInfoItem>().take(20).map {
            mapOf(
                "videoId" to (Regex("(?:v=|youtu\\.be/)([A-Za-z0-9_-]{11})").find(it.url)?.groupValues?.get(1) ?: ""),
                "title" to it.name,
                "uploader" to (it.uploaderName ?: ""),
                "duration" to it.duration,
                "thumbnail" to (it.thumbnails.maxByOrNull { image -> image.height }?.url ?: "")
            )
        }
    }

    fun resolveAudioStream(videoId: String, quality: String): Map<String, Any> {
        require(Regex("^[A-Za-z0-9_-]{11}$").matches(videoId)) { "Invalid YouTube video ID" }
        initialize()
        val info = StreamInfo.getInfo(ServiceList.YouTube, "https://www.youtube.com/watch?v=$videoId")
        val usable = info.audioStreams
            .filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.isUrl && it.content.startsWith("https://") && it.format != null }
        val preferred = usable.sortedWith(compareBy<org.schabi.newpipe.extractor.stream.AudioStream> {
                if (it.format == MediaFormat.M4A) 0 else 1
            }.thenByDescending { it.averageBitrate })
        val cap = when (quality) { "low" -> 70; "medium" -> 128; else -> null }
        val stream = (if (cap == null) preferred.firstOrNull()
            else usable.filter { it.averageBitrate in 1..cap }.maxByOrNull { it.averageBitrate }
                ?: usable.minByOrNull { it.averageBitrate })
            ?: throw IllegalStateException("No direct audio stream was extracted")
        return mapOf("url" to stream.content, "format" to (stream.format?.suffix ?: "unknown"), "bitrate" to stream.averageBitrate)
    }
}
