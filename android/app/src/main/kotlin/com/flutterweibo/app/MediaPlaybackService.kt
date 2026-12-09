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
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_SERVICE) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: "FlutterWeibo"
        val subtitle = intent?.getStringExtra(EXTRA_SUBTITLE) ?: ""
        val isPlaying = intent?.getBooleanExtra(EXTRA_IS_PLAYING, true) ?: true
        val isLive = intent?.getBooleanExtra(EXTRA_IS_LIVE, false) ?: false

        ensureChannel()
        val notification = buildNotification(title, subtitle, isPlaying, isLive)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        return START_NOT_STICKY
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Video Playback",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Background video playback controls"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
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

        val playPauseAction = Notification.Action.Builder(
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (isPlaying) "Pause" else "Play",
            actionPendingIntent(MediaPlaybackController.ACTION_MEDIA_TOGGLE, 102),
        ).build()

        val forwardAction = Notification.Action.Builder(
            android.R.drawable.ic_media_ff,
            "+10s",
            actionPendingIntent(MediaPlaybackController.ACTION_MEDIA_FORWARD, 103),
        ).build()

        val stopAction = Notification.Action.Builder(
            android.R.drawable.ic_menu_close_clear_cancel,
            "Stop",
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
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
