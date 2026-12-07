package com.flutterweibo.app

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class ImageVision(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "weibo/image_vision")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "scanBarcodes" && call.method != "recognizeText") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            worker.execute {
                try {
                    val file = cacheImage(path)
                    val image = InputImage.fromFilePath(context, Uri.fromFile(file))
                    if (call.method == "scanBarcodes") {
                        val scanner = BarcodeScanning.getClient()
                        scanner.process(image).addOnCompleteListener { task ->
                            try {
                                if (task.isSuccessful) {
                                    result.success(task.result.mapNotNull { it.rawValue }.distinct().take(20))
                                } else {
                                    result.error("vision_failed", null, null)
                                }
                            } finally {
                                scanner.close()
                            }
                        }
                    } else {
                        val recognizer = TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
                        recognizer.process(image).addOnCompleteListener { task ->
                            try {
                                if (task.isSuccessful) {
                                    result.success(task.result.text.take(60000))
                                } else {
                                    result.error("vision_failed", null, null)
                                }
                            } finally {
                                recognizer.close()
                            }
                        }
                    }
                } catch (_: Exception) {
                    main.post { result.error("vision_failed", null, null) }
                }
            }
        }
    }

    private fun cacheImage(path: String?): File {
        require(path != null && !path.contains('\u0000') && File(path).isAbsolute)
        val image = File(path).canonicalFile
        require(image.path.startsWith(context.cacheDir.canonicalPath + File.separator) &&
            image.isFile && image.length() in 1..(64L * 1024 * 1024))
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(image.path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0 &&
            bounds.outWidth.toLong() * bounds.outHeight <= 24_000_000)
        return image
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }
}
