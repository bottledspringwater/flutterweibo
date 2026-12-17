package com.flutterweibo.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class PhotoCompressor(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "weibo/photo_compress")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val qualities = intArrayOf(90, 84, 78, 70)

    @Volatile private var disposed = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "compressVisualLossless") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            worker.execute {
                try {
                    val photo = compress(call)
                    main.post { if (!disposed) result.success(photo) }
                } catch (error: Exception) {
                    val reason = "${error.javaClass.simpleName}: ${error.message ?: "unknown"}"
                    main.post { if (!disposed) result.error("photo_compression_failed", reason, null) }
                }
            }
        }
    }

    private fun checkedPath(path: String?): File {
        require(path != null && !path.contains('\u0000') && File(path).isAbsolute) {
            "Invalid path argument"
        }
        val file = File(path).canonicalFile
        val roots = listOfNotNull(
            context.cacheDir,
            context.filesDir,
            context.codeCacheDir,
            context.externalCacheDir,
            context.getExternalFilesDir(null),
            context.getDir("flutter", Context.MODE_PRIVATE),
            File(System.getProperty("java.io.tmpdir") ?: context.cacheDir.path),
        )
        require(roots.any {
            val root = it.canonicalFile
            file != root && file.toPath().startsWith(root.toPath())
        }) {
            "Path outside allowed app storage: ${file.parent}"
        }
        return file
    }

    private fun compress(call: MethodCall): Map<String, Any> {
        val input = checkedPath(call.argument("path"))
        val output = checkedPath(call.argument("outputPath"))
        require(input.isFile && input.length() > 0)
        require(output != input && (!output.exists() || output.isFile))
        val parent = requireNotNull(output.parentFile)
        require(parent.isDirectory || parent.mkdirs() || parent.isDirectory)
        val maxLongEdge = (call.argument<Number>("maxLongEdge"))?.toInt() ?: 2560
        val longImageShortEdge = (call.argument<Number>("longImageShortEdge"))?.toInt() ?: 1440
        val longImageMaxEdge = (call.argument<Number>("longImageMaxEdge"))?.toInt() ?: 8192
        val targetBytes = (call.argument<Number>("targetBytes"))?.toInt() ?: 4718592
        require(minOf(maxLongEdge, longImageShortEdge, longImageMaxEdge, targetBytes) > 0)

        var bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(input)) { decoder, info, _ ->
            val w = info.size.width
            val h = info.size.height
            require(w > 0 && h > 0)
            val short = min(w, h)
            val long = max(w, h)
            val scale = if (long.toDouble() / short >= 2.5) {
                minOf(1.0, longImageShortEdge.toDouble() / short, longImageMaxEdge.toDouble() / long)
            } else {
                min(1.0, maxLongEdge.toDouble() / long)
            }
            decoder.setTargetSize(scaled(w, scale), scaled(h, scale))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }

        try {
            if (bitmap.hasAlpha()) {
                val opaque = Bitmap.createBitmap(bitmap.width, bitmap.height, Bitmap.Config.ARGB_8888)
                try {
                    Canvas(opaque).apply {
                        drawColor(Color.WHITE)
                        drawBitmap(bitmap, null, Rect(0, 0, bitmap.width, bitmap.height), null)
                    }
                } catch (error: Exception) {
                    opaque.recycle()
                    throw error
                }
                bitmap.recycle()
                bitmap = opaque
            }

            val encoded = ByteArrayOutputStream()
            for (pass in 0..2) {
                for (quality in qualities) {
                    encoded.reset()
                    check(bitmap.compress(Bitmap.CompressFormat.JPEG, quality, encoded))
                    if (encoded.size() < targetBytes) break
                }
                if (encoded.size() < targetBytes || pass == 2) break
                val resized = Bitmap.createScaledBitmap(
                    bitmap, scaled(bitmap.width, 0.8), scaled(bitmap.height, 0.8), true,
                )
                if (resized === bitmap) break
                bitmap.recycle()
                bitmap = resized
            }
            val temporary = File.createTempFile("weibo-jpeg-", ".tmp", parent)
            try {
                temporary.outputStream().use { encoded.writeTo(it) }
                Files.move(temporary.toPath(), output.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
            } finally {
                temporary.delete()
            }
            return mapOf(
                "path" to output.path, "bytes" to encoded.size(),
                "width" to bitmap.width, "height" to bitmap.height, "format" to "jpg",
            )
        } finally {
            bitmap.recycle()
        }
    }

    private fun scaled(dimension: Int, scale: Double): Int =
        max(1, (dimension * scale).roundToInt())

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        worker.shutdownNow()
        main.removeCallbacksAndMessages(null)
    }
}
