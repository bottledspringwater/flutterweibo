package com.flutterweibo.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.session.MediaSession
import android.os.Build
import android.os.IBinder

/**
 * Lightweight foreground media playback service that keeps audio/video active
 * in the background and exposes Play/Pause/Seek/Stop controls in the system
 * notification shade and lock screen.
 */
class MediaPlaybackService : Service() {

    companion object {
        const val CHANNEL_ID = "flutterweibo_media_playback"
        const val NOTIFICATION_ID = 41021

        const val ACTION_UPDATE = "com.flutterweibo.app.media.UPDATE"
        const val ACTION_STOP_SERVICE = "com.flutterweibo.app.media.STOP_SERVICE"

        const val EXTRA_TITLE = "title"
        const val EXTRA_SUBTITLE = "subtitle"
        const val EXTRA_IS_PLAYING = "isPlaying"
        const val EXTRA_IS_LIVE = "isLive"

        @Volatile
        var sessionToken: MediaSession.Token? = null

        // In-process coordination with MediaPlaybackController. Service lifecycle
        // callbacks and Flutter method calls both run on the main thread.

        /** Service instance that has successfully called startForeground(). */
        @Volatile
        var activeInstance: MediaPlaybackService? = null
            private set

        /** A startForegroundService() launch whose onStartCommand has not run yet. */
        @Volatile
        var startPending = false

        /** Stop requested while [startPending]; honoured right after startForeground(). */
        @Volatile
        var stopRequested = false

        /** Latest now-playing state; preferred over (possibly stale) intent extras. */
        @Volatile
        var latestState: NowPlaying? = null
    }

    data class NowPlaying(
        val title: String,
        val subtitle: String,
        val isPlaying: Boolean,
        val isLive: Boolean,
    )

    private var isForeground = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val launchedViaStartForeground = startPending
        startPending = false

        if (intent?.action == ACTION_STOP_SERVICE || stopRequested) {
            stopRequested = false
            // A startForegroundService() launch must still reach startForeground(),
            // otherwise the system throws ForegroundServiceDidNotStartInTimeException.
            if (launchedViaStartForeground && !isForeground) {
                promoteToForeground(currentState(intent))
            }
            stopNow()
            return START_NOT_STICKY
        }

        val state = currentState(intent)
        if (isForeground) {
            refreshNotification(state)
        } else if (!promoteToForeground(state)) {
            stopNow()
            return START_NOT_STICKY
        }
        activeInstance = this
        return START_NOT_STICKY
    }

    private fun currentState(intent: Intent?): NowPlaying {
        latestState?.let { return it }
        return NowPlaying(
            title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: "FlutterWeibo",
            subtitle = intent?.getStringExtra(EXTRA_SUBTITLE) ?: "",
            isPlaying = intent?.getBooleanExtra(EXTRA_IS_PLAYING, true) ?: true,
            isLive = intent?.getBooleanExtra(EXTRA_IS_LIVE, false) ?: false,
        )
    }

    /** Returns false when the platform refuses foreground promotion. */
    private fun promoteToForeground(state: NowPlaying): Boolean {
        return try {
            ensureChannel()
            val notification = buildNotification(state.title, state.subtitle, state.isPlaying, state.isLive)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForeground = true
            true
        } catch (e: IllegalStateException) {
            // API 31+: ForegroundServiceStartNotAllowedException (an IllegalStateException).
            false
        } catch (e: SecurityException) {
            // Missing FOREGROUND_SERVICE(_MEDIA_PLAYBACK) permission / type mismatch.
            false
        }
    }

    /** Updates the notification of an already-foregrounded service in place. */
    fun refreshNotification(state: NowPlaying? = latestState) {
        if (!isForeground || state == null) return
        runCatching {
            ensureChannel()
            getSystemService(NotificationManager::class.java)?.notify(
                NOTIFICATION_ID,
                buildNotification(state.title, state.subtitle, state.isPlaying, state.isLive),
            )
        }
    }

    /** Leaves the foreground state and stops the service. Main thread only. */
    fun stopNow() {
        if (activeInstance === this) activeInstance = null
        isForeground = false
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        stopSelf()
    }

    private fun isChineseLocale(): Boolean =
        resources.configuration.locales.let { locales ->
            !locales.isEmpty && locales[0].language == "zh"
        }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val zh = isChineseLocale()
        val channelName = if (zh) "视频与音频后台播放" else "Video & audio background playback"
        val channelDescription = if (zh) {
            "后台播放视频与直播音频时的媒体控制通知"
        } else {
            "Background video and audio playback controls"
        }
        val existing = manager.getNotificationChannel(CHANNEL_ID)
        if (existing == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                channelName,
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = channelDescription
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        } else if (existing.name != channelName || existing.description != channelDescription) {
            existing.name = channelName
            existing.description = channelDescription
            manager.createNotificationChannel(existing)
        }
    }

    private fun actionPendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(action).setPackage(packageName)
        return PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildNotification(
        title: String,
        subtitle: String,
        isPlaying: Boolean,
        isLive: Boolean,
    ): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        val rewindAction = Notification.Action.Builder(
            android.R.drawable.ic_media_rew,
            "-10s",
            actionPendingIntent(MediaPlaybackController.ACTION_MEDIA_REWIND, 101),
        ).build()

        val zh = isChineseLocale()
        val playPauseAction = Notification.Action.Builder(
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (isPlaying) (if (zh) "暂停" else "Pause") else (if (zh) "播放" else "Play"),
            actionPendingIntent(MediaPlaybackController.ACTION_MEDIA_TOGGLE, 102),
        ).build()

        val forwardAction = Notification.Action.Builder(
            android.R.drawable.ic_media_ff,
            "+10s",
            actionPendingIntent(MediaPlaybackController.ACTION_MEDIA_FORWARD, 103),
        ).build()

        val stopAction = Notification.Action.Builder(
            android.R.drawable.ic_menu_close_clear_cancel,
            if (zh) "关闭" else "Stop",
            actionPendingIntent(MediaPlaybackController.ACTION_MEDIA_STOP, 104),
        ).build()

        val style = Notification.MediaStyle()
        if (isLive) {
            style.setShowActionsInCompactView(0, 1)
        } else {
            style.setShowActionsInCompactView(0, 1, 2)
        }
        sessionToken?.let { style.setMediaSession(it) }

        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setContentIntent(contentIntent)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        if (!isLive) {
            builder.addAction(rewindAction)
        }
        builder.addAction(playPauseAction)
        if (!isLive) {
            builder.addAction(forwardAction)
        }
        builder.addAction(stopAction)
            .setStyle(style)
        return builder.build()
    }

    override fun onDestroy() {
        if (activeInstance === this) activeInstance = null
        isForeground = false
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        super.onDestroy()
    }
}
