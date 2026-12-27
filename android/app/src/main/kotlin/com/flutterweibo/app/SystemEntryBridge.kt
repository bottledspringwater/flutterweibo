package com.flutterweibo.app

import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.Os
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

internal class SystemEntryBridge(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "weibo/system_entry")
    private val pending = mutableListOf<Map<String, Any>>()
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var ready = false
    private var closed = false

    init {
        worker.execute { runCatching { sweepStaleImports() } }
        channel.setMethodCallHandler { call, result ->
            if (call.method == "consumeInitialEntries") {
                ready = true
                result.success(pending.toList())
                pending.clear()
            } else result.notImplemented()
        }
    }

    fun accept(intent: Intent) {
        if (closed || intent.action !in listOf(Intent.ACTION_VIEW, Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE)) return
        worker.execute {
            val payload = runCatching { parse(intent) }.getOrNull() ?: return@execute
            val posted = main.post {
                if (closed) {
                    cleanupPayloadFiles(payload)
                } else {
                    if (ready) channel.invokeMethod("onSystemEntry", payload)
                    else pending.add(payload)
                }
            }
            if (!posted) cleanupPayloadFiles(payload)
        }
    }

    private fun cleanupPayloadFiles(payload: Map<String, Any>?) {
        val images = payload?.get("images") as? Iterable<*> ?: return
        val dir = File(context.cacheDir, "shared_imports")
        for (path in images.filterIsInstance<String>()) {
            val file = File(path)
            if (file.parentFile == dir) runCatching { file.delete() }
        }
    }

    private fun sweepStaleImports(maxAgeMs: Long = 6L * 60 * 60 * 1000) {
        val cutoff = System.currentTimeMillis() - maxAgeMs
        val dir = File(context.cacheDir, "shared_imports")
        for (file in dir.listFiles().orEmpty()) {
            if (file.name.startsWith("share-") && file.isFile && file.lastModified() < cutoff) {
                runCatching { file.delete() }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun parse(intent: Intent): Map<String, Any>? {
        if (intent.action == Intent.ACTION_VIEW) {
            val uri = intent.data ?: return null
            if (uri.scheme == "flutterweibo" && uri.host == "shortcut") {
                val id = uri.pathSegments.singleOrNull() ?: return null
                return mapOf("type" to "shortcut", "id" to id)
            }
            return mapOf("type" to "url", "url" to uri.toString())
        }
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString().orEmpty()
        val streams = linkedSetOf<Uri>()
        if (intent.type?.startsWith("image/") == true) {
            if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.take(9)?.let { streams.addAll(it) }
            } else intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let { streams.add(it) }
            intent.clipData?.let { clip ->
                for (i in 0 until minOf(9, clip.itemCount)) clip.getItemAt(i).uri?.let { streams.add(it) }
            }
        }
        val images = streams.take(9).mapNotNull { runCatching { copyImage(it) }.getOrNull() }
        if (images.isEmpty() && text.isBlank()) return null
        return mapOf("type" to "share", "text" to text, "images" to images)
    }

    private fun copyImage(uri: Uri): String? {
        val authority = uri.authority ?: return null
        if (uri.scheme != "content" || '@' in authority || authority.startsWith(context.packageName)) return null
        val resolver = context.contentResolver
        val mime = resolver.getType(uri) ?: return null
        if (!mime.startsWith("image/")) return null
        val limit = 25L * 1024 * 1024
        val descriptor = resolver.openFileDescriptor(uri, "r") ?: return null
        ParcelFileDescriptor.AutoCloseInputStream(descriptor).use { input ->
            if (descriptor.statSize > limit) return null
            val source = Os.readlink("/proc/self/fd/${descriptor.fd}")
            if (source.startsWith("/")) {
                val path = File(source).canonicalPath
                if (path.startsWith("/data/") || path.startsWith(context.applicationInfo.dataDir) ||
                    path.contains("/Android/data/") || path.contains("/${context.packageName}/")) return null
            } else if (!source.startsWith("pipe:")) return null
            val dir = File(context.cacheDir, "shared_imports").apply { mkdirs() }
            val suffix = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "img"
            val file = File.createTempFile("share-", ".$suffix", dir)
            var keep = false
            try {
                file.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    var total = 0L
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        total += count
                        if (total > limit || Thread.currentThread().isInterrupted) return null
                        output.write(buffer, 0, count)
                    }
                }
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.path, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
                keep = true
                return file.path
            } finally {
                if (!keep) file.delete()
            }
        }
    }

    fun dispose() {
        closed = true
        channel.setMethodCallHandler(null)
        val abandoned = pending.toList()
        pending.clear()
        worker.shutdownNow()
        abandoned.forEach(::cleanupPayloadFiles)
    }
}
