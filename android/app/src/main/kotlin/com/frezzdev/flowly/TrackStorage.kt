package com.frezzdev.flowly

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Android's directory grant lets the user select a folder on internal or
 * removable storage without giving FlowLy access to the whole filesystem. */
class TrackStorage(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val resolver = activity.contentResolver
    private val published = activity.getSharedPreferences("flowly_saved_files", Context.MODE_PRIVATE)
    private var picker: MethodChannel.Result? = null

    companion object {
        private const val PICK = 0x4612
        private const val FLAGS = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        private val io = Executors.newSingleThreadExecutor()
        private val main = Handler(Looper.getMainLooper())
    }

    @Suppress("DEPRECATION")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "choose") {
            if (picker != null) {
                result.error("BUSY", "Folder chooser already open", null)
                return
            }
            picker = result
            try {
                activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    addFlags(FLAGS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                    putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                }, PICK)
            } catch (_: Exception) {
                picker = null
                result.error("NO_PICKER", "Folder chooser unavailable", null)
            }
            return
        }
        if (call.method == "audio") {
            background(result) {
                val extractor = MediaExtractor()
                try {
                    extractor.setDataSource(stagedFile(call).path)
                    (0 until extractor.trackCount).any { index ->
                        extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                            ?.startsWith("audio/") == true
                    }
                } finally {
                    extractor.release()
                }
            }
            return
        }
        if (call.method !in setOf("save", "size", "readable", "remove")) {
            result.notImplemented()
            return
        }
        background(result) {
            val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
            require(uri.scheme == "content")
            when (call.method) {
                "save" -> save(uri, call)
                "readable" -> resolver.openInputStream(uri)?.use { it.read() >= 0 } == true
                "size" -> resolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use {
                    if (!it.moveToFirst()) null else it.getLong(0)
                }
                else -> {
                    // Never remove an arbitrary document referenced by an import.
                    check(published.contains(uri.toString()))
                    check(DocumentsContract.deleteDocument(resolver, uri))
                    published.edit().remove(uri.toString()).apply()
                    null
                }
            }
        }
    }

    fun onResult(request: Int, code: Int, intent: Intent?): Boolean {
        if (request != PICK) return false
        val result = picker ?: return true
        picker = null
        val tree = intent?.data
        if (code != Activity.RESULT_OK || tree == null) {
            result.success(null)
            return true
        }
        background(result) {
            val id = DocumentsContract.getTreeDocumentId(tree)
            val dir = DocumentsContract.buildDocumentUriUsingTree(tree, id)
            val cols = arrayOf(OpenableColumns.DISPLAY_NAME, DocumentsContract.Document.COLUMN_FLAGS)
            val name = resolver.query(dir, cols, null, null, null)?.use {
                check(it.moveToFirst())
                check((it.getInt(1) and DocumentsContract.Document.FLAG_DIR_SUPPORTS_CREATE) != 0)
                it.getString(0)
            }
            resolver.takePersistableUriPermission(tree, FLAGS)
            mapOf("uri" to tree.toString(), "label" to (name ?: id))
        }
        return true
    }

    private fun stagedFile(call: MethodCall): File {
        val source = File(requireNotNull(call.argument<String>("source"))).canonicalFile
        require(source.parentFile == File(activity.filesDir, "FlowLy/downloads").canonicalFile &&
            source.extension == "part" && source.length() > 0)
        return source
    }

    private fun save(tree: Uri, call: MethodCall): String {
        val source = stagedFile(call)
        val name = requireNotNull(call.argument<String>("name"))
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val type = when (name.substringAfterLast('.')) {
            "mp3" -> "audio/mpeg"
            "m4a" -> "audio/mp4"
            "webm" -> "audio/webm"
            "ogg" -> "audio/ogg"
            else -> error("Unsupported extension")
        }
        // createDocument picks a unique filename instead of replacing an existing song.
        val doc = checkNotNull(DocumentsContract.createDocument(resolver, parent, type, name))
        try {
            checkNotNull(resolver.openOutputStream(doc, "w")).use { output ->
                val count = source.inputStream().use { it.copyTo(output, 65536) }
                check(count == source.length())
            }
            published.edit().putBoolean(doc.toString(), true).apply()
            return doc.toString()
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(resolver, doc) }
            throw e
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val answer = work()
                main.post { result.success(answer) }
            } catch (_: Exception) {
                main.post { result.error("FOLDER", "Storage unavailable", null) }
            }
        }
    }
}
