package com.flutterweibo.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.IntentFilter
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.RoundedCorner
import android.view.ViewConfiguration
import android.provider.Settings
import android.content.ContentValues
import android.net.Uri
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import java.io.File
import java.io.IOException
import java.io.DataInputStream
import java.io.DataOutputStream
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaMetadataRetriever
import android.media.MediaCodec
import java.nio.ByteBuffer
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private var audioRecorder: AudioRecorder? = null
    private var imageVision: ImageVision? = null
    private var photoCompressor: PhotoCompressor? = null
    private var appUpdater: AppUpdater? = null
    private var chatFiles: ChatFiles? = null
    private var mediaPlaybackController: MediaPlaybackController? = null
    private var notificationKeepAliveController: NotificationKeepAliveController? = null
    private var recentsPrivacyChannel: MethodChannel? = null
    private var translationChannel: MethodChannel? = null
    private var notificationSettingsChannel: MethodChannel? = null
    private var mediaSaveChannel: MethodChannel? = null
    private var deviceInfoChannel: MethodChannel? = null
    private var nativeHttpBridge: NativeHttpBridge? = null
    private val displayManager by lazy { getSystemService(DisplayManager::class.java) }
    private val powerManager by lazy { getSystemService(PowerManager::class.java) }
    private val keyguardManager by lazy { getSystemService(KeyguardManager::class.java) }
    private val mainHandler = Handler(Looper.getMainLooper())

    // Refresh-rate policy: never pin the display mode blindly. Battery Saver
    // always wins; otherwise the mode is only pinned once, and only when the
    // ROM has throttled Flutter down to 60 Hz on a panel that can go higher.
    private var refreshProbeDone = false
    private var refreshProbeScheduled = false
    private var fallbackModeId = 0
    private val refreshProbe = Runnable {
        refreshProbeScheduled = false
        runRefreshProbe()
    }
    private val powerSaveReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) = applyRefreshPolicy()
    }
    private var powerSaveReceiverRegistered = false
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = applyRefreshPolicy()
        override fun onDisplayRemoved(displayId: Int) = applyRefreshPolicy()
        override fun onDisplayChanged(displayId: Int) {
            if (currentDisplay()?.displayId == displayId) applyRefreshPolicy()
        }
    }

    override fun onResume() {
        recentsPrivacyChannel?.invokeMethod("screenLockState", false)
        super.onResume()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            displayManager?.registerDisplayListener(displayListener, mainHandler)
            if (!powerSaveReceiverRegistered) {
                registerReceiver(powerSaveReceiver, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED))
                powerSaveReceiverRegistered = true
            }
            applyRefreshPolicy()
        }
    }

    override fun onPause() {
        val lockedOrOff = (powerManager?.isInteractive == false) ||
            (keyguardManager?.isKeyguardLocked == true)
        recentsPrivacyChannel?.invokeMethod("screenLockState", lockedOrOff)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            displayManager?.unregisterDisplayListener(displayListener)
            if (powerSaveReceiverRegistered) {
                unregisterReceiver(powerSaveReceiver)
                powerSaveReceiverRegistered = false
            }
        }
        mainHandler.removeCallbacks(refreshProbe)
        refreshProbeScheduled = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode) {
            mediaPlaybackController?.onPictureInPictureModeChanged(true)
        }
        super.onPause()
    }

    @Suppress("DEPRECATION")
    private fun currentDisplay(): Display? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay

    private fun isPowerSave(): Boolean = powerManager?.isPowerSaveMode == true

    private fun setPreferredMode(modeId: Int) {
        val attributes = window.attributes
        if (attributes.preferredDisplayModeId != modeId) {
            attributes.preferredDisplayModeId = modeId
            window.attributes = attributes
        }
    }

    /** Called on resume, display changes and Battery Saver toggles. Cheap: no probing here. */
    private fun applyRefreshPolicy() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (isPowerSave()) {
            mainHandler.removeCallbacks(refreshProbe)
            refreshProbeScheduled = false
            setPreferredMode(0)
        } else if (!refreshProbeDone) {
            if (!refreshProbeScheduled) {
                refreshProbeScheduled = true
                // Let Flutter render a few frames so the ROM's real rate is visible.
                mainHandler.postDelayed(refreshProbe, 1500L)
            }
        } else {
            // Probe already decided: restore the fallback after Battery Saver, else stay at 0.
            setPreferredMode(fallbackModeId)
        }
    }

    /** One-shot: pin the best same-resolution mode only if the ROM left us at <= 61 Hz. */
    private fun runRefreshProbe() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || refreshProbeDone) return
        if (isPowerSave()) {
            setPreferredMode(0)
            return
        }
        val screen = currentDisplay() ?: return
        val active = screen.mode
        val best = screen.supportedModes
            .filter { it.physicalWidth == active.physicalWidth && it.physicalHeight == active.physicalHeight }
            .maxByOrNull { it.refreshRate }
        refreshProbeDone = true
        if (best == null || best.refreshRate <= 60.5f) return
        if (screen.refreshRate <= 61f) {
            fallbackModeId = best.modeId
            setPreferredMode(fallbackModeId)
        } else {
            // Already above 60 Hz: leave the mode unpinned so LTPO can drop when idle.
            setPreferredMode(0)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (chatFiles?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }
    override fun onStart() {
        super.onStart()
        notificationKeepAliveController?.onActivityVisibilityChanged(true)
    }
    override fun onStop() {
        notificationKeepAliveController?.onActivityVisibilityChanged(false)
        audioRecorder?.stopForBackground()
        super.onStop()
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (audioRecorder?.permissionResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
    override fun onUserLeaveHint() {
        mediaPlaybackController?.onUserLeaveHint()
        super.onUserLeaveHint()
    }
    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        mediaPlaybackController?.onPictureInPictureModeChanged(isInPictureInPictureMode)
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
    }
    override fun onDestroy() {
        mediaPlaybackController?.dispose()
        audioRecorder?.dispose()
        imageVision?.dispose()
        photoCompressor?.dispose()
        appUpdater?.dispose()
        appUpdater = null
        chatFiles?.dispose()
        super.onDestroy()
    }

    private var systemEntries: SystemEntryBridge? = null
    private var restoringActivity = false

    override fun onCreate(savedInstanceState: Bundle?) {
        restoringActivity = savedInstanceState != null
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        systemEntries?.accept(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        systemEntries = SystemEntryBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        if (!restoringActivity && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
            systemEntries?.accept(intent)
        }
        nativeHttpBridge = NativeHttpBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        NativeDiagnostics.register(application, flutterEngine.dartExecutor.binaryMessenger)
        recentsPrivacyChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "weibo/recents_privacy")
        recentsPrivacyChannel?.setMethodCallHandler { call, result ->
                val enabled = call.arguments as? Boolean
                when {
                    call.method != "setRecentsPrivacy" -> result.notImplemented()
                    enabled == null -> result.error("bad_arguments", "Expected a privacy setting", null)
                    else -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            setRecentsScreenshotEnabled(!enabled)
                        }
                        result.success(null)
                    }
                }
            }

        appUpdater = AppUpdater(this, flutterEngine.dartExecutor.binaryMessenger)
        chatFiles = ChatFiles(this, flutterEngine.dartExecutor.binaryMessenger)
        imageVision = ImageVision(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        photoCompressor = PhotoCompressor(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        audioRecorder = AudioRecorder(this, flutterEngine.dartExecutor.binaryMessenger)
        mediaPlaybackController = MediaPlaybackController(
            this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine,
        )
        notificationKeepAliveController = NotificationKeepAliveController(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        translationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "weibo/translation")
        translationChannel?.setMethodCallHandler { call, result ->
                val text = call.arguments as? String
                when {
                    call.method != "translate" -> result.notImplemented()
                    text.isNullOrBlank() || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ->
                        result.success(false)
                    else -> {
                        val opened = runCatching {
                            startActivity(Intent(Intent.ACTION_TRANSLATE)
                                .putExtra(Intent.EXTRA_TEXT, text))
                        }.isSuccess
                        result.success(opened)
                    }
                }
            }
        notificationSettingsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "weibo/notification_settings")
        notificationSettingsChannel?.setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> {
                        val primary = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        val fallback = batterySettingsIntent(
                            BatteryOptimizationNavigator.Target.AppDetails(packageName),
                        )
                        val opened = runCatching { startActivity(primary) }.isSuccess ||
                            runCatching { startActivity(fallback) }.isSuccess
                        if (opened) {
                            result.success(null)
                        } else {
                            result.error("notification_settings_unavailable", null, null)
                        }
                    }
                    "ignoringBatteryOptimizations" -> {
                        val powerManager = getSystemService(POWER_SERVICE) as PowerManager
                        result.success(powerManager.isIgnoringBatteryOptimizations(packageName))
                    }
                    "openBatteryOptimizationSettings" -> {
                        val appLabel = runCatching {
                            applicationInfo.loadLabel(packageManager).toString()
                        }.getOrDefault(packageName)
                        val targets = BatteryOptimizationNavigator.targets(
                            Build.MANUFACTURER, Build.BRAND, packageName, appLabel,
                        )
                        if (BatteryOptimizationNavigator.open(targets, ::launchBatterySettings)) {
                            result.success(null)
                        } else {
                            result.error("battery_settings_unavailable", null, null)
                        }
                    }
                    "hasAutoStartSettings" -> {
                        val targets = BatteryOptimizationNavigator.oemAutoStartTargets(
                            Build.MANUFACTURER, Build.BRAND, packageName,
                        )
                        val available = runCatching {
                            targets.any { target ->
                                val info = resolveActivityCompat(batterySettingsIntent(target))
                                info != null && info.activityInfo?.exported == true
                            }
                        }.getOrDefault(false)
                        result.success(available)
                    }
                    "openAutoStartSettings" -> {
                        val oemTargets = BatteryOptimizationNavigator.oemAutoStartTargets(
                            Build.MANUFACTURER, Build.BRAND, packageName,
                        )
                        val outcome = when {
                            BatteryOptimizationNavigator.open(oemTargets, ::launchBatterySettings) -> "oem"
                            BatteryOptimizationNavigator.open(
                                listOf(BatteryOptimizationNavigator.Target.AppDetails(packageName)),
                                ::launchBatterySettings,
                            ) -> "app_details"
                            else -> "none"
                        }
                        result.success(outcome)
                    }
                    else -> result.notImplemented()
                }
            }
        mediaSaveChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "weibo/media_save")
        mediaSaveChannel?.setMethodCallHandler { call, result ->
                val args = call.arguments as? Map<*, *>
                val path = args?.get("path") as? String
                val mime = args?.get("mime") as? String
                when {
                    (call.method == "saveLivePhoto" || call.method == "prepareLivePhoto") -> {
                        val imagePath = args?.get("imagePath") as? String
                        val videoPath = args?.get("videoPath") as? String
                        if (imagePath == null || videoPath == null) {
                            result.error("invalid_media", null, null)
                        } else Thread {
                            val outcome = runCatching {
                                val image = cachedMediaFile(imagePath, video = false)
                                val video = cachedMediaFile(videoPath, video = true)
                                require(image != video && image.parentFile == video.parentFile)
                                if (call.method == "saveLivePhoto") {
                                    saveMotionPhoto(image, video)
                                    "motionPhoto"
                                } else {
                                    val output = File.createTempFile("paired-", ".MP.jpg", image.parentFile)
                                    try {
                                        prepareMotionPhoto(image, video, output)
                                    } catch (error: Throwable) {
                                        output.delete()
                                        throw error
                                    }
                                    mapOf("kind" to "motionPhoto", "imagePath" to output.absolutePath)
                                }
                            }
                            runOnUiThread {
                                outcome.fold(
                                    onSuccess = { result.success(it) },
                                    onFailure = {
                                        val code = when (it) {
                                            is UnsupportedMotionPhoto -> "live_photo_unsupported"
                                            is IllegalArgumentException -> "invalid_media"
                                            else -> "live_photo_failed"
                                        }
                                        result.error(code, null, null)
                                    }
                                )
                            }
                        }.start()
                    }
                    call.method == "releaseLivePhoto" -> result.success(null)
                    call.method != "save" -> result.notImplemented()
                    path == null || mime == null || mime !in mediaTypes ->
                        result.error("invalid_media", null, null)
                    else -> Thread {
                        val outcome = runCatching {
                            saveMedia(cachedMediaFile(path, mime.startsWith("video/")), mime)
                        }
                        runOnUiThread {
                            outcome.fold(
                                onSuccess = { result.success(null) },
                                onFailure = {
                                    val code = if (it is IllegalArgumentException) "invalid_media" else "save_failed"
                                    result.error(code, null, null)
                                }
                            )
                        }
                    }.start()
                }
            }
        deviceInfoChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "weibo/device_info")
        deviceInfoChannel?.setMethodCallHandler { call, result ->
                when (call.method) {
                    "timezone" -> {
                        val identifier = TimeZone.getDefault().id
                        result.success(
                            if (TimeZone.getAvailableIDs().contains(identifier)) identifier else ""
                        )
                    }
                    "longPressTimeoutMs" -> result.success(ViewConfiguration.getLongPressTimeout())
                    "displayCornerRadiusDp" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val insets = window?.decorView?.rootWindowInsets
                            val bottomLeft = insets?.getRoundedCorner(RoundedCorner.POSITION_BOTTOM_LEFT)?.radius ?: 0
                            val bottomRight = insets?.getRoundedCorner(RoundedCorner.POSITION_BOTTOM_RIGHT)?.radius ?: 0
                            val radiusPx = maxOf(bottomLeft, bottomRight)
                            val density = resources.displayMetrics.density
                            if (radiusPx > 0 && density > 0f) {
                                result.success(radiusPx.toDouble() / density.toDouble())
                            } else {
                                result.success(null)
                            }
                        } else {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private val mediaTypes = setOf(
        "image/jpeg", "image/png", "image/gif", "image/webp", "image/heic",
        "video/mp4", "video/quicktime"
    )

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        recentsPrivacyChannel?.setMethodCallHandler(null)
        recentsPrivacyChannel = null
        translationChannel?.setMethodCallHandler(null)
        translationChannel = null
        notificationSettingsChannel?.setMethodCallHandler(null)
        notificationSettingsChannel = null
        mediaSaveChannel?.setMethodCallHandler(null)
        mediaSaveChannel = null
        deviceInfoChannel?.setMethodCallHandler(null)
        deviceInfoChannel = null
        notificationKeepAliveController?.detach()
        notificationKeepAliveController = null
        systemEntries?.dispose()
        systemEntries = null
        nativeHttpBridge?.dispose()
        nativeHttpBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    internal fun batterySettingsIntent(target: BatteryOptimizationNavigator.Target): Intent =
        when (target) {
            is BatteryOptimizationNavigator.Target.Activity -> Intent().apply {
                component = ComponentName(target.packageName, target.className)
                target.extras.forEach { (name, value) -> putExtra(name, value) }
            }
            is BatteryOptimizationNavigator.Target.AppDetails -> Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", target.packageName, null),
            )
            BatteryOptimizationNavigator.Target.BatteryOptimizationSettings ->
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        }

    internal fun resolveActivityCompat(intent: Intent): ResolveInfo? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.resolveActivity(intent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.resolveActivity(intent, 0)
        }

    internal fun launchBatterySettings(target: BatteryOptimizationNavigator.Target) {
        // The navigator catches launch failures. Package visibility can hide otherwise launchable targets.
        startActivity(batterySettingsIntent(target))
    }

    private fun cachedMediaFile(path: String, video: Boolean): File {
        val source = File(path)
        require(source.isAbsolute)
        val file = source.canonicalFile
        val maxBytes = (if (video) 256L else 64L) * 1024 * 1024
        require(file.path.startsWith(cacheDir.canonicalPath + File.separator) &&
            file.isFile && file.length() in 1..maxBytes)
        return file
    }

    private class UnsupportedMotionPhoto(message: String) : IOException(message)

    // Android Motion Photos are a JPEG + XMP resource directory + appended MP4.
    // This layout is also consumed by AndroidX Media3's JpegExtractor. Gallery
    // playback depends on the viewer, but the saved file retains both resources.
    private fun saveMotionPhoto(image: File, video: File) {
        val motion = File.createTempFile("weibo-motion-", "MP.jpg", cacheDir)
        try {
            prepareMotionPhoto(image, video, motion)
            saveMedia(motion, "image/jpeg")
        } finally {
            motion.delete()
        }
    }

    private fun prepareMotionPhoto(image: File, video: File, motion: File) {
        require(image.isFile && image.length() > 2 && video.isFile && video.length() > 0) {
            "Both Live Photo resources are required"
        }
        val isJpeg = image.inputStream().use { it.read() == 0xff && it.read() == 0xd8 }
        var convertedStill: File? = null
        val jpegStill = if (isJpeg) {
            image
        } else {
            val decoded = BitmapFactory.decodeFile(image.absolutePath)
                ?: throw UnsupportedMotionPhoto("Android Motion Photo requires a decodable still image")
            try {
                File.createTempFile("weibo-still-", ".jpg", cacheDir).also { temp ->
                    convertedStill = temp
                    temp.outputStream().buffered().use { out ->
                        if (!decoded.compress(Bitmap.CompressFormat.JPEG, 95, out)) {
                            throw UnsupportedMotionPhoto("Unable to encode Motion Photo JPEG still")
                        }
                    }
                }
            } finally {
                decoded.recycle()
            }
        }
        val movie = File.createTempFile("weibo-motion-", ".mp4", cacheDir)
        try {
            remuxMotionVideo(video, movie)
            val length = movie.length()
            if (length == 0L) throw IOException("The motion video is empty")
            val xmp = """
                <x:xmpmeta xmlns:x="adobe:ns:meta/">
                <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
                <rdf:Description rdf:about="" xmlns:Camera="http://ns.google.com/photos/1.0/camera/"
                  xmlns:Container="http://ns.google.com/photos/1.0/container/"
                  xmlns:Item="http://ns.google.com/photos/1.0/container/item/"
                  Camera:MotionPhoto="1" Camera:MotionPhotoVersion="1"
                  Camera:MotionPhotoPresentationTimestampUs="-1"
                  Camera:MicroVideo="1" Camera:MicroVideoVersion="1" Camera:MicroVideoOffset="$length">
                <Container:Directory><rdf:Seq>
                <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg"
                  Item:Semantic="Primary" Item:Length="0" Item:Padding="0"/></rdf:li>
                <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4"
                  Item:Semantic="MotionPhoto" Item:Length="$length"/></rdf:li>
                </rdf:Seq></Container:Directory>
                </rdf:Description></rdf:RDF></x:xmpmeta>
            """.trimIndent().toByteArray(Charsets.UTF_8)
            DataOutputStream(motion.outputStream().buffered()).use { output ->
                writeMotionJpeg(jpegStill, xmp, output)
                movie.inputStream().use { it.copyTo(output) }
            }
        } catch (error: Exception) {
            motion.delete()
            throw error
        } finally {
            convertedStill?.delete()
            movie.delete()
        }
    }

    private fun writeMotionJpeg(image: File, xmp: ByteArray, output: DataOutputStream) {
        val header = "http://ns.adobe.com/xap/1.0/\u0000".toByteArray(Charsets.US_ASCII)
        val extendedHeader = "http://ns.adobe.com/xmp/extension/\u0000".toByteArray(Charsets.US_ASCII)
        DataInputStream(image.inputStream().buffered()).use { input ->
            require(input.readUnsignedShort() == 0xffd8) { "Invalid JPEG" }
            output.writeShort(0xffd8)
            output.writeShort(0xffe1)
            output.writeShort(header.size + xmp.size + 2)
            output.write(header)
            output.write(xmp)
            var pendingMarker: Int? = null
            var sawScan = false
            while (true) {
                val marker = pendingMarker ?: run {
                    require(input.readUnsignedByte() == 0xff) { "Invalid JPEG marker" }
                    var value = input.readUnsignedByte()
                    while (value == 0xff) value = input.readUnsignedByte()
                    value
                }
                pendingMarker = null
                require(marker != 0 && marker != 0xd8) { "Invalid JPEG marker" }
                if (marker == 0xd9) {
                    require(sawScan) { "JPEG contains no image scan" }
                    output.writeShort(0xffd9)
                    // Discard any old appended movie after the JPEG EOI.
                    return
                }
                val size = input.readUnsignedShort()
                require(size >= 2) { "Invalid JPEG segment" }
                val payload = ByteArray(size - 2)
                input.readFully(payload)
                // Strip MPF (HDR gain map / multi-picture directory) and prior
                // XMP segments because everything after EOI is discarded and
                // replaced with our Motion Photo XMP + appended MP4.
                val priorMpf = marker == 0xe2 &&
                    payload.startsWithBytes(byteArrayOf(0x4d, 0x50, 0x46, 0))
                val priorXmp = marker == 0xe1 &&
                    (payload.startsWithBytes(header) || payload.startsWithBytes(extendedHeader))
                if (!priorMpf && !priorXmp) {
                    output.writeShort(0xff00 or marker)
                    output.writeShort(size)
                    output.write(payload)
                }
                if (marker == 0xda) {
                    sawScan = true
                    while (true) {
                        val value = input.readUnsignedByte()
                        if (value != 0xff) {
                            output.writeByte(value)
                            continue
                        }
                        var code = input.readUnsignedByte()
                        while (code == 0xff) code = input.readUnsignedByte()
                        if (code == 0 || code in 0xd0..0xd7) {
                            output.writeShort(0xff00 or code)
                        } else {
                            pendingMarker = code
                            break
                        }
                    }
                }
            }
        }
    }

    private fun ByteArray.startsWithBytes(prefix: ByteArray): Boolean =
        size >= prefix.size && prefix.indices.all { this[it] == prefix[it] }

    private fun remuxMotionVideo(source: File, destination: File) {
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        try {
            extractor.setDataSource(source.absolutePath)
            val tracks = mutableMapOf<Int, Int>()
            var hasVideo = false
            var hasAudio = false
            muxer = MediaMuxer(destination.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val metadata = MediaMetadataRetriever()
            try {
                metadata.setDataSource(source.absolutePath)
                metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                    ?.toIntOrNull()?.let { if (it in listOf(0, 90, 180, 270)) muxer.setOrientationHint(it) }
            } finally { metadata.release() }
            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/")) {
                    if (hasVideo) continue
                    if (mime != "video/avc" && mime != "video/hevc") {
                        throw UnsupportedMotionPhoto("Motion Photo video codec is unsupported: $mime")
                    }
                    hasVideo = true
                } else if (mime.startsWith("audio/")) {
                    if (hasAudio) continue
                    // Skip non-AAC audio tracks (e.g. QuickTime LPCM/MP3) rather
                    // than rejecting the entire Motion Photo save.
                    if (mime != "audio/mp4a-latm") continue
                    hasAudio = true
                } else continue
                extractor.selectTrack(index)
                tracks[index] = muxer.addTrack(format)
            }
            if (!hasVideo) throw UnsupportedMotionPhoto("No compatible motion video track")
            muxer.start()
            var buffer = ByteBuffer.allocate(1024 * 1024)
            val info = MediaCodec.BufferInfo()
            var videoSamples = 0
            while (extractor.sampleTrackIndex >= 0) {
                val trackIndex = extractor.sampleTrackIndex
                val sampleSize = extractor.sampleSize
                if (sampleSize < 0 || sampleSize > 64L * 1024 * 1024) {
                    throw UnsupportedMotionPhoto("Invalid motion video sample size")
                }
                if (buffer.capacity() < sampleSize) buffer = ByteBuffer.allocate(sampleSize.toInt())
                buffer.clear()
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0) break
                info.set(0, size, extractor.sampleTime, extractor.sampleFlags and MediaCodec.BUFFER_FLAG_KEY_FRAME)
                muxer.writeSampleData(tracks.getValue(trackIndex), buffer, info)
                if (extractor.getTrackFormat(trackIndex).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true) {
                    videoSamples++
                }
                extractor.advance()
            }
            if (videoSamples == 0) throw UnsupportedMotionPhoto("Motion video contains no frames")
            muxer.stop()
        } finally {
            extractor.release()
            muxer?.release()
        }
    }

    private fun saveMedia(file: File, mime: String) {
        val video = mime.startsWith("video/")
        val collection = if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val directory = if (video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$directory/Weibo")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(collection, values) ?: throw IOException("Media insert failed")
        try {
            val output = resolver.openOutputStream(uri) ?: throw IOException("Media output failed")
            output.use { target -> file.inputStream().use { it.copyTo(target) } }
            val published = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            if (resolver.update(uri, published, null, null) == 0) {
                throw IOException("Media publish failed")
            }
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }
}
