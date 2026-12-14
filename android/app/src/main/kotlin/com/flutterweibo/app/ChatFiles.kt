package com.flutterweibo.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executors

/** One OS picker at a time; no broad storage permission or persisted URI grants. */
class ChatFiles(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "weibo/chat_files")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: Pending? = null
    private var disposed = false

    private class Pending(val exporting: Boolean, val jsonOnly: Boolean, val result: MethodChannel.Result) {
        var snapshot: File? = null
        var copying = false
    }

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pick" && call.method != "export") {
            result.notImplemented()
            return
        }
        if (disposed || activity.isFinishing || activity.isDestroyed) {
            result.error("document_unavailable", null, null)
            return
        }
        if (pending != null) {
            result.error("document_busy", null, null)
            return
        }
        val request = Pending(call.method == "export", call.argument<String>("type") == "json", result)
        if (!request.exporting) {
            pending = request
            launch(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                if (request.jsonOnly) {
                    putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
                }
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }, PICK, request)
            return
        }
        val args = call.arguments as? Map<*, *>
        val path = args?.get("path") as? String
        val rawName = args?.get("name") as? String
        if (path == null || rawName == null) {
            result.error("invalid_document", null, null)
            return
        }
        pending = request
        worker.execute {
            var directory: File? = null
            try {
                val source = ownedSource(path)
                directory = makeDirectory()
                val name = safeName(rawName)
                val snapshot = File(directory, name)
                copyFile(source, snapshot)
                main.post {
                    if (pending !== request || disposed) {
                        snapshot.parentFile?.deleteRecursively()
                    } else {
                        request.snapshot = snapshot
                        val extension = name.substringAfterLast('.', "").lowercase()
                        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
                            ?: "application/octet-stream"
                        launch(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mime
                            putExtra(Intent.EXTRA_TITLE, name)
                            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        }, EXPORT, request)
                    }
                }
            } catch (error: Exception) {
                directory?.deleteRecursively()
                main.post { fail(request, error) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun launch(intent: Intent, code: Int, request: Pending) {
        try {
            activity.startActivityForResult(intent, code)
        } catch (_: Exception) {
            finish(request) { it.error("document_unavailable", null, null) }
        }
    }

    /** Forward from MainActivity before calling super; true means consumed. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK && requestCode != EXPORT) return false
        val request = pending ?: return true
        if ((requestCode == EXPORT) != request.exporting || request.copying) return true
        if (resultCode != Activity.RESULT_OK) {
            finish(request) { it.success(if (request.exporting) false else null) }
            return true
        }
        val uri = data?.data
        // SAF returns content URIs. A file:// URI must never expand access.
        if (uri == null || uri.scheme != "content") {
            fail(request, InvalidDocument())
            return true
        }
        request.copying = true
        worker.execute {
            if (request.exporting) exportTo(request, uri) else importFrom(request, uri)
        }
        return true
    }

    private fun importFrom(request: Pending, uri: Uri) {
        var directory: File? = null
        try {
            var name = "attachment"
            var declaredSize: Long? = null
            activity.contentResolver.query(uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameColumn = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeColumn = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameColumn >= 0 && !cursor.isNull(nameColumn)) name = safeName(cursor.getString(nameColumn))
                    if (sizeColumn >= 0 && !cursor.isNull(sizeColumn)) declaredSize = cursor.getLong(sizeColumn)
                }
            }
            val limit = if (request.jsonOnly) 2L * 1024 * 1024 else MAXIMUM_BYTES
            declaredSize?.let {
                if (it == 0L) throw InvalidDocument()
                if (it > limit) throw TooLarge()
            }
            directory = makeDirectory()
            val output = File(directory, name)
            val input = activity.contentResolver.openInputStream(uri) ?: throw IOException()
            input.use { source -> output.outputStream().use { copyBounded(source, it, limit) } }
            main.post {
                if (pending !== request || disposed) output.parentFile?.deleteRecursively()
                else finish(request) { it.success(mapOf("path" to output.absolutePath, "name" to name)) }
            }
        } catch (error: Exception) {
            directory?.deleteRecursively()
            main.post { fail(request, error) }
        }
    }

    private fun exportTo(request: Pending, uri: Uri) {
        try {
            val snapshot = request.snapshot ?: throw InvalidDocument()
            val output = activity.contentResolver.openOutputStream(uri, "wt") ?: throw IOException()
            output.use { target -> snapshot.inputStream().use { copyBounded(it, target) } }
            // Completion follows the actual copy and stream close, not selection.
            main.post { finish(request) { it.success(true) } }
        } catch (error: Exception) {
            // Remove partial files created by this save dialog when supported.
            runCatching { DocumentsContract.deleteDocument(activity.contentResolver, uri) }
            main.post { fail(request, error) }
        }
    }

    private fun finish(request: Pending, deliver: (MethodChannel.Result) -> Unit) {
        if (pending !== request) return
        pending = null
        request.snapshot?.parentFile?.deleteRecursively()
        deliver(request.result)
    }

    private fun fail(request: Pending, error: Exception) {
        val code = when (error) {
            is TooLarge -> "document_too_large"
            is InvalidDocument -> "invalid_document"
            else -> "document_copy_failed"
        }
        finish(request) { it.error(code, null, null) }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        pending?.let { finish(it) { result -> result.error("document_unavailable", null, null) } }
        worker.shutdown()
    }

    private fun makeDirectory(): File {
        val root = File(activity.cacheDir, "weibo-chat-files")
        val directory = File(root, UUID.randomUUID().toString())
        if (!directory.mkdirs()) throw IOException()
        return directory
    }

    private fun ownedSource(path: String): File {
        if (!File(path).isAbsolute || path.contains('\u0000')) throw InvalidDocument()
        val source = File(path).canonicalFile
        val roots = listOf(activity.filesDir, activity.cacheDir, activity.noBackupFilesDir,
            activity.getDir("flutter", Activity.MODE_PRIVATE))
        if (!roots.any { source.path.startsWith(it.canonicalPath + File.separator) } || !source.isFile) {
            throw InvalidDocument()
        }
        return source
    }

    private fun copyFile(source: File, destination: File) {
        if (source.length() > MAXIMUM_BYTES) throw TooLarge()
        if (source.length() == 0L) throw InvalidDocument()
        source.inputStream().use { input -> destination.outputStream().use { copyBounded(input, it) } }
    }

    private fun copyBounded(input: InputStream, output: OutputStream, limit: Long = MAXIMUM_BYTES) {
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            if (count == 0) continue
            total += count
            if (total > limit) throw TooLarge()
            output.write(buffer, 0, count)
        }
        if (total == 0L) throw InvalidDocument()
        output.flush()
    }

    private class InvalidDocument : IOException()
    private class TooLarge : IOException()

    companion object {
        private const val PICK = 0x5761
        private const val EXPORT = 0x5762
        private const val MAXIMUM_BYTES = 100L * 1024 * 1024

        private fun safeName(raw: String): String {
            val leaf = raw.replace('\\', '/').substringAfterLast('/')
            val clean = leaf.filter { !it.isISOControl() }.trim()
            return if (clean.isEmpty() || clean == "." || clean == "..") "attachment" else clean
        }
    }
}
