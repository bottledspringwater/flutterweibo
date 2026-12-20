package com.flutterweibo.app

import android.app.Activity
import android.app.ActivityManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.database.ContentObserver
import android.graphics.drawable.Icon
import android.hardware.SensorManager
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.LongSparseArray
import android.util.Rational
import android.view.OrientationEventListener
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.exoplayer.ExoPlayer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.videoplayer.VideoPlayerPlugin
import kotlin.math.roundToInt

/**
 * Native Android controller for:
 * - True OS media volume (AudioManager.STREAM_MUSIC)
 * - True hardware window/screen brightness (WindowManager.LayoutParams.screenBrightness)
 * - System Picture-in-Picture (out-of-app floating window) with PiP remote actions
 * - MediaSession + foreground service notification for background playback controls
 */
class MediaPlaybackController(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val flutterEngine: FlutterEngine? = null,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "weibo/media_control"
        const val ACTION_MEDIA_TOGGLE = "com.flutterweibo.app.media.TOGGLE"
        const val ACTION_MEDIA_REWIND = "com.flutterweibo.app.media.REWIND"
        const val ACTION_MEDIA_FORWARD = "com.flutterweibo.app.media.FORWARD"
        const val ACTION_MEDIA_STOP = "com.flutterweibo.app.media.STOP"
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val audioManager = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private var mixWithOthers = false
    private var mediaSession: MediaSession? = null
    private var receiverRegistered = false
    private var noisyReceiverRegistered = false
    private var serviceRunning = false

    private var keepScreenOn = false
    private var autoPipEnabled = false
    private var pipActive = false
    private var pipAspectWidth = 16
    private var pipAspectHeight = 9
    private var lastIsPlaying = false
    private var lastIsLive = false
    private var backgroundPlaybackAllowed = false

    private val orientationHandler = Handler(Looper.getMainLooper())
    private var orientationSensorActive = false
    private var candidateOrientation: String? = null
    private var pendingOrientationRunnable: Runnable? = null
    private var lastEmittedOrientation: String? = null
    private var lastEmittedLocked: Boolean? = null
    private var orientationOverridden = false
    private var savedDisplayCutoutMode: Int? = null
    private var savedSystemBarsBehavior: Int? = null

    private val orientationListener by lazy {
        object : OrientationEventListener(activity, SensorManager.SENSOR_DELAY_NORMAL) {
            override fun onOrientationChanged(orientation: Int) {
                if (!orientationSensorActive || orientation == ORIENTATION_UNKNOWN) return
                val detected = when (orientation) {
                    in 335..359, in 0..25 -> "portrait"
                    in 245..295 -> "landscape"
                    in 65..115 -> "landscapeReverse"
                    else -> return
                }
                debounceOrientation(detected)
            }
        }
    }

    // A stationary phone may produce no angle events when auto-rotate changes.
    private val rotationObserver = object : ContentObserver(orientationHandler) {
        override fun onChange(selfChange: Boolean) {
            if (orientationSensorActive && pendingOrientationRunnable == null) {
                lastEmittedOrientation?.let { debounceOrientation(it) }
            }
        }
    }

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && lastIsPlaying) {
                sendRemoteCommand("pause")
            }
        }
    }

    private val remoteReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val command = when (intent?.action) {
                ACTION_MEDIA_TOGGLE -> "togglePlayPause"
                ACTION_MEDIA_REWIND -> "seekBackward"
                ACTION_MEDIA_FORWARD -> "seekForward"
                ACTION_MEDIA_STOP -> "stop"
                else -> return
            }
            sendRemoteCommand(command)
        }
    }

    init {
        channel.setMethodCallHandler(this)
        registerRemoteReceiver()
        registerNoisyReceiver()
    }

    private fun registerNoisyReceiver() {
        if (noisyReceiverRegistered) return
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(noisyReceiver, filter)
        }
        noisyReceiverRegistered = true
    }

    private fun registerRemoteReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(ACTION_MEDIA_TOGGLE)
            addAction(ACTION_MEDIA_REWIND)
            addAction(ACTION_MEDIA_FORWARD)
            addAction(ACTION_MEDIA_STOP)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(remoteReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(remoteReceiver, filter)
        }
        receiverRegistered = true
    }

    private fun sendRemoteCommand(action: String) {
        activity.runOnUiThread {
            channel.invokeMethod("onRemoteCommand", mapOf("action" to action))
        }
    }

    // The plugin only applies its shared options to future players. An active
    // silent AudioTrack can still interrupt music on single-source devices.
    private fun syncExoPlayersMixMode(mix: Boolean): Boolean {
        var hasAudiblePlayer = false
        runCatching {
            val plugin = flutterEngine?.plugins?.get(VideoPlayerPlugin::class.java) ?: return false
            val type = VideoPlayerPlugin::class.java
            val options = type.getDeclaredField("sharedOptions")
                .apply { isAccessible = true }.get(plugin) ?: return false
            options.javaClass.getDeclaredField("mixWithOthers")
                .apply { isAccessible = true }.setBoolean(options, mix)
            val players = type.getDeclaredField("videoPlayers")
                .apply { isAccessible = true }.get(plugin) as LongSparseArray<*>
            val field = Class.forName("io.flutter.plugins.videoplayer.VideoPlayer")
                .getDeclaredField("exoPlayer")
                .apply { isAccessible = true }
            val attributes = AudioAttributes.Builder()
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build()
            for (index in 0 until players.size()) {
                runCatching playerSync@{
                    val player = field.get(players.valueAt(index)) as ExoPlayer
                    val silent = player.volume <= 0.001f
                    if (!silent) hasAudiblePlayer = true
                    if (mix && !silent) return@playerSync
                    if (mix) player.volume = 0f
                    player.setAudioAttributes(attributes, !mix)
                    player.trackSelectionParameters = player.trackSelectionParameters
                        .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, mix).build()
                }
            }
        }
        return hasAudiblePlayer
    }

    private fun startOrientationSensor() {
        if (orientationSensorActive || !orientationListener.canDetectOrientation()) return
        orientationSensorActive = true
        orientationListener.enable()
        runCatching {
            activity.contentResolver.registerContentObserver(
                Settings.System.getUriFor(Settings.System.ACCELEROMETER_ROTATION),
                false,
                rotationObserver,
            )
        }
    }

    private fun stopOrientationSensor() {
        if (!orientationSensorActive) return
        orientationSensorActive = false
        pendingOrientationRunnable?.let { orientationHandler.removeCallbacks(it) }
        pendingOrientationRunnable = null
        candidateOrientation = null
        lastEmittedOrientation = null
        lastEmittedLocked = null
        orientationListener.disable()
        runCatching { activity.contentResolver.unregisterContentObserver(rotationObserver) }
    }

    private fun rotationLocked(): Boolean = runCatching {
        Settings.System.getInt(
            activity.contentResolver, Settings.System.ACCELEROMETER_ROTATION, 1,
        ) == 0
    }.getOrDefault(false)

    private fun debounceOrientation(detected: String) {
        if (candidateOrientation == detected) return
        pendingOrientationRunnable?.let { orientationHandler.removeCallbacks(it) }
        pendingOrientationRunnable = null
        candidateOrientation = null
        if (detected == lastEmittedOrientation && rotationLocked() == lastEmittedLocked) return

        candidateOrientation = detected
        val pending = Runnable {
            pendingOrientationRunnable = null
            candidateOrientation = null
            if (!orientationSensorActive) return@Runnable
            val locked = rotationLocked()
            if (detected == lastEmittedOrientation && locked == lastEmittedLocked) return@Runnable
            lastEmittedOrientation = detected
            lastEmittedLocked = locked
            channel.invokeMethod(
                "onPhysicalOrientationChanged",
                mapOf("orientation" to detected, "systemRotationLocked" to locked),
            )
        }
        pendingOrientationRunnable = pending
        orientationHandler.postDelayed(pending, 220L)
    }

    private fun setVideoFullscreenOrientation(mode: String, immersive: Boolean) {
        val target = when (mode) {
            "landscape" -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            "landscapeReverse" -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
            "portrait" -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
        if (activity.requestedOrientation != target) activity.requestedOrientation = target
        orientationOverridden = target != ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED || immersive

        val window = activity.window
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val cutoutMode = if (immersive) {
            if (savedDisplayCutoutMode == null) {
                savedDisplayCutoutMode = window.attributes.layoutInDisplayCutoutMode
                savedSystemBarsBehavior = controller.systemBarsBehavior
            }
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsetsCompat.Type.systemBars())
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        } else {
            controller.show(WindowInsetsCompat.Type.systemBars())
            savedSystemBarsBehavior?.let { controller.systemBarsBehavior = it }
            savedSystemBarsBehavior = null
            savedDisplayCutoutMode.also { savedDisplayCutoutMode = null }
        }
        val attrs = window.attributes
        if (cutoutMode != null && attrs.layoutInDisplayCutoutMode != cutoutMode) {
            attrs.layoutInDisplayCutoutMode = cutoutMode
            window.attributes = attrs
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startOrientationSensor" -> activity.runOnUiThread {
                startOrientationSensor()
                result.success(null)
            }
            "stopOrientationSensor" -> activity.runOnUiThread {
                stopOrientationSensor()
                result.success(null)
            }
            "setVideoFullscreenOrientation" -> activity.runOnUiThread {
                val args = call.arguments as? Map<*, *>
                val mode = args?.get("mode") as? String ?: "default"
                setVideoFullscreenOrientation(mode, args?.get("immersive") == true)
                result.success(null)
            }
            "setKeepScreenOn" -> {
                setKeepScreenOn(call.arguments == true)
                result.success(null)
            }
            "getSystemVolume" -> {
                val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val current = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                result.success((current.toDouble() / max.toDouble()).coerceIn(0.0, 1.0))
            }
            "setSystemVolume" -> {
                val target = (call.arguments as? Number)?.toDouble()
                if (target == null) {
                    result.success(false)
                    return
                }
                val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val index = (target.coerceIn(0.0, 1.0) * max).roundToInt().coerceIn(0, max)
                audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
                result.success(true)
            }
            "getScreenBrightness" -> {
                result.success(readScreenBrightness().toDouble())
            }
            "setScreenBrightness" -> {
                val target = (call.arguments as? Number)?.toFloat()
                if (target == null) {
                    result.success(false)
                    return
                }
                val attrs = activity.window.attributes
                attrs.screenBrightness = target.coerceIn(0.01f, 1.0f)
                activity.window.attributes = attrs
                result.success(true)
            }
            "restoreScreenBrightness" -> {
                val attrs = activity.window.attributes
                if (attrs.screenBrightness != WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE) {
                    attrs.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    activity.window.attributes = attrs
                }
                result.success(null)
            }
            "setBackgroundPlaybackEnabled" -> {
                backgroundPlaybackAllowed = call.arguments == true
                if (!backgroundPlaybackAllowed) {
                    stopPlaybackService()
                }
                result.success(null)
            }
            "setAudioMixWithOthers" -> activity.runOnUiThread {
                val requestedMix = call.arguments == true
                val hasAudiblePlayer = syncExoPlayersMixMode(requestedMix)
                mixWithOthers = requestedMix && !hasAudiblePlayer
                if (mixWithOthers) {
                    clearMediaSession()
                    stopPlaybackService()
                }
                result.success(null)
            }
            "updateNowPlaying" -> {
                if (mixWithOthers) {
                    result.success(null)
                    return
                }
                val args = call.arguments as? Map<*, *>
                if (args != null) {
                    val title = (args["title"] as? String).orEmpty().ifBlank { "FlutterWeibo" }
                    val subtitle = (args["subtitle"] as? String).orEmpty()
                    val isPlaying = args["isPlaying"] == true
                    val positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L
                    val durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L
                    val speed = (args["speed"] as? Number)?.toFloat() ?: 1.0f
                    val bgAllowed = args["backgroundAllowed"] == true
                    val isLive = args["isLive"] == true
                    lastIsPlaying = isPlaying
                    lastIsLive = isLive
                    backgroundPlaybackAllowed = bgAllowed
                    updateMediaSession(
                        title,
                        subtitle,
                        isPlaying,
                        positionMs,
                        durationMs,
                        speed,
                        isLive,
                    )
                    if (bgAllowed) {
                        startOrUpdatePlaybackService(title, subtitle, isPlaying, isLive)
                    } else {
                        stopPlaybackService()
                    }
                    syncPipParams()
                }
                result.success(null)
            }
            "clearNowPlaying" -> {
                lastIsPlaying = false
                lastIsLive = false
                autoPipEnabled = false
                syncPipParams()
                clearMediaSession()
                stopPlaybackService()
                result.success(null)
            }
            "setAutoPip" -> {
                val args = call.arguments as? Map<*, *>
                autoPipEnabled = args?.get("enabled") == true
                pipAspectWidth = (args?.get("aspectWidth") as? Number)?.toInt()?.coerceAtLeast(1) ?: 16
                pipAspectHeight = (args?.get("aspectHeight") as? Number)?.toInt()?.coerceAtLeast(1) ?: 9
                if (args?.containsKey("isLive") == true) {
                    lastIsLive = args["isLive"] == true
                }
                if (args?.containsKey("isPlaying") == true) {
                    lastIsPlaying = args["isPlaying"] == true
                }
                syncPipParams()
                result.success(null)
            }
            "enterPictureInPicture" -> {
                val args = call.arguments as? Map<*, *>
                val w = (args?.get("aspectWidth") as? Number)?.toInt()?.coerceAtLeast(1) ?: pipAspectWidth
                val h = (args?.get("aspectHeight") as? Number)?.toInt()?.coerceAtLeast(1) ?: pipAspectHeight
                if (args?.containsKey("isPlaying") == true) {
                    lastIsPlaying = args["isPlaying"] == true
                }
                if (args?.containsKey("isLive") == true) {
                    lastIsLive = args["isLive"] == true
                }
                pipAspectWidth = w
                pipAspectHeight = h
                result.success(enterPip(w, h))
            }
            "exitPictureInPicture" -> {
                // Android does not have a direct programmatic exit-PiP API; user closes/expands PiP.
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun readScreenBrightness(): Float {
        val windowBrightness = activity.window.attributes.screenBrightness
        if (windowBrightness in 0.0f..1.0f) {
            return windowBrightness.coerceIn(0.01f, 1.0f)
        }
        val raw = runCatching {
            Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS)
        }.getOrDefault(128)
        val maxResId = activity.resources.getIdentifier(
            "config_screenBrightnessSettingMaximum",
            "integer",
            "android",
        )
        val maxVal = if (maxResId != 0) {
            runCatching { activity.resources.getInteger(maxResId) }.getOrDefault(255)
        } else {
            255
        }.coerceAtLeast(255)
        val effectiveMax = if (raw > maxVal) {
            // Some OEMs expose 10-bit or 12-bit brightness scales above framework default.
            if (raw <= 1023) 1023 else if (raw <= 2047) 2047 else 4095
        } else {
            maxVal
        }
        return (raw.toFloat() / effectiveMax.toFloat()).coerceIn(0.01f, 1.0f)
    }

    private fun clampedAspectRatio(width: Int, height: Int): Rational {
        val ratio = width.toDouble() / height.coerceAtLeast(1).toDouble()
        return when {
            ratio < 0.42 -> Rational(42, 100)
            ratio > 2.38 -> Rational(238, 100)
            else -> Rational(width.coerceAtLeast(1), height.coerceAtLeast(1))
        }
    }

    private fun buildPipRemoteActions(): List<RemoteAction> {
        fun pending(action: String, code: Int) = PendingIntent.getBroadcast(
            activity,
            code,
            Intent(action).setPackage(activity.packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val rewind = RemoteAction(
            Icon.createWithResource(activity, android.R.drawable.ic_media_rew),
            "-10s",
            "Rewind 10 seconds",
            pending(ACTION_MEDIA_REWIND, 201),
        )
        val playPause = RemoteAction(
            Icon.createWithResource(
                activity,
                if (lastIsPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            ),
            if (lastIsPlaying) "Pause" else "Play",
            if (lastIsPlaying) "Pause video" else "Play video",
            pending(ACTION_MEDIA_TOGGLE, 202),
        )
        val forward = RemoteAction(
            Icon.createWithResource(activity, android.R.drawable.ic_media_ff),
            "+10s",
            "Forward 10 seconds",
            pending(ACTION_MEDIA_FORWARD, 203),
        )
        return if (lastIsLive) listOf(playPause) else listOf(rewind, playPause, forward)
    }

    private fun buildPipParams(width: Int, height: Int): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(clampedAspectRatio(width, height))
            .setActions(buildPipRemoteActions())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoPipEnabled && lastIsPlaying)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun syncPipParams() {
        runCatching {
            activity.setPictureInPictureParams(buildPipParams(pipAspectWidth, pipAspectHeight))
        }
    }

    private fun enterPip(width: Int, height: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val entered = runCatching {
            activity.enterPictureInPictureMode(buildPipParams(width, height))
        }.getOrDefault(false)
        if (entered) onPictureInPictureModeChanged(true)
        return entered
    }

    fun onUserLeaveHint() {
        // API 31+ enters PiP automatically via setAutoEnterEnabled(); a manual
        // enter here would race it.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return
        if (autoPipEnabled && lastIsPlaying && !activity.isInPictureInPictureMode) {
            enterPip(pipAspectWidth, pipAspectHeight)
        }
    }

    fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean) {
        if (pipActive == isInPictureInPictureMode) return
        pipActive = isInPictureInPictureMode
        channel.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }

    private fun ensureMediaSession(): MediaSession {
        mediaSession?.let { return it }
        val session = MediaSession(activity, "FlutterWeiboMedia").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = sendRemoteCommand("play")
                override fun onPause() = sendRemoteCommand("pause")
                override fun onFastForward() = sendRemoteCommand("seekForward")
                override fun onRewind() = sendRemoteCommand("seekBackward")
                override fun onStop() = sendRemoteCommand("stop")
            })
            isActive = true
        }
        mediaSession = session
        MediaPlaybackService.sessionToken = session.sessionToken
        return session
    }

    private fun updateMediaSession(
        title: String,
        subtitle: String,
        isPlaying: Boolean,
        positionMs: Long,
        durationMs: Long,
        speed: Float,
        isLive: Boolean,
    ) {
        val session = ensureMediaSession()
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
                .putLong(
                    MediaMetadata.METADATA_KEY_DURATION,
                    if (isLive) -1L else durationMs.coerceAtLeast(0L),
                )
                .build()
        )
        val actions = if (isLive) {
            PlaybackState.ACTION_PLAY or
                PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_STOP
        } else {
            PlaybackState.ACTION_PLAY or
                PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_REWIND or
                PlaybackState.ACTION_FAST_FORWARD or
                PlaybackState.ACTION_STOP
        }
        val state = if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(
                    state,
                    if (isLive) PlaybackState.PLAYBACK_POSITION_UNKNOWN else positionMs.coerceAtLeast(0L),
                    if (isPlaying) (if (isLive) 1f else speed) else 0f,
                )
                .build()
        )
        session.isActive = true
    }

    private fun clearMediaSession() {
        mediaSession?.let {
            it.isActive = false
            it.release()
        }
        mediaSession = null
        MediaPlaybackService.sessionToken = null
    }

    private fun startOrUpdatePlaybackService(
        title: String,
        subtitle: String,
        isPlaying: Boolean,
        isLive: Boolean,
    ) {
        MediaPlaybackService.latestState = MediaPlaybackService.NowPlaying(title, subtitle, isPlaying, isLive)

        // Already foregrounded: update the notification in place instead of
        // re-issuing startForegroundService() on every progress tick.
        MediaPlaybackService.activeInstance?.let { running ->
            MediaPlaybackService.stopRequested = false
            running.refreshNotification()
            serviceRunning = true
            return
        }

        // A launch is in flight; onStartCommand() will pick up latestState.
        if (MediaPlaybackService.startPending) {
            MediaPlaybackService.stopRequested = false
            serviceRunning = true
            return
        }

        // Only start an inactive service while playing and while the app is
        // visible; background starts throw ForegroundServiceStartNotAllowedException.
        if (!isPlaying || !isAppVisible()) return

        val intent = Intent(activity, MediaPlaybackService::class.java).apply {
            action = MediaPlaybackService.ACTION_UPDATE
            putExtra(MediaPlaybackService.EXTRA_TITLE, title)
            putExtra(MediaPlaybackService.EXTRA_SUBTITLE, subtitle)
            putExtra(MediaPlaybackService.EXTRA_IS_PLAYING, isPlaying)
            putExtra(MediaPlaybackService.EXTRA_IS_LIVE, isLive)
        }
        MediaPlaybackService.stopRequested = false
        runCatching {
            activity.startForegroundService(intent)
            MediaPlaybackService.startPending = true
            serviceRunning = true
        }
    }

    private fun isAppVisible(): Boolean {
        if (activity.isFinishing || activity.isDestroyed) return false
        val info = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(info)
        return info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE
    }

    private fun stopPlaybackService() {
        if (!serviceRunning) return
        serviceRunning = false
        val running = MediaPlaybackService.activeInstance
        when {
            running != null -> running.stopNow()
            // Calling stopService() before the pending launch reaches
            // startForeground() crashes the app; let onStartCommand() promote
            // and then stop itself instead.
            MediaPlaybackService.startPending -> MediaPlaybackService.stopRequested = true
            else -> runCatching {
                activity.stopService(Intent(activity, MediaPlaybackService::class.java))
            }
        }
    }

    private fun setKeepScreenOn(enabled: Boolean) {
        activity.runOnUiThread {
            val window = activity.window ?: return@runOnUiThread
            val currentlyOn =
                (window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
            if (keepScreenOn == enabled && currentlyOn == enabled) return@runOnUiThread
            keepScreenOn = enabled
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    fun dispose() {
        activity.runOnUiThread {
            stopOrientationSensor()
            if (orientationOverridden) setVideoFullscreenOrientation("default", false)
        }
        setKeepScreenOn(false)
        if (receiverRegistered) {
            runCatching { activity.unregisterReceiver(remoteReceiver) }
            receiverRegistered = false
        }
        if (noisyReceiverRegistered) {
            runCatching { activity.unregisterReceiver(noisyReceiver) }
            noisyReceiverRegistered = false
        }
        stopPlaybackService()
        clearMediaSession()
        channel.setMethodCallHandler(null)
    }
}
