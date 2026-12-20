package com.flutterweibo.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class NotificationKeepAliveService : Service() {
    companion object {
        private const val TAG = "NotificationKeepAlive"
        private const val CHANNEL_ID = "weibo_background_keepalive"
        private const val NOTIFICATION_ID = 41022
        private const val CHECK_TIMEOUT_MS = 25_000L
        private const val WAKE_LOCK_TAG = "com.flutterweibo.app:keepalive_check"
        private const val HEADLESS_CHANNEL = "weibo/notification_keepalive_headless"

        const val ACTION_START_OR_UPDATE = "com.flutterweibo.app.keepalive.START_OR_UPDATE"
        const val ACTION_SET_FOREGROUND = "com.flutterweibo.app.keepalive.SET_FOREGROUND"
        const val ACTION_STOP = "com.flutterweibo.app.keepalive.STOP"
        const val ACTION_POLL_TICK = "com.flutterweibo.app.keepalive.POLL_TICK"
        const val EXTRA_APP_IN_FOREGROUND = "appInForeground"

        const val PREF_ENABLED = "enabled"
        const val PREF_TITLE = "title"
        const val PREF_SUBTITLE = "subtitle"
        const val PREF_COOLDOWN = "cooldownUntilMs"
        const val PREF_RATE_LIMIT = "rateLimitedUntilMs"

        @Volatile
        var liveTickDispatcher: ((String, (CheckOutcome) -> Unit) -> Unit)? = null

        // Controller calls and service lifecycle callbacks run on the main thread.
        var activeInstance: NotificationKeepAliveService? = null
            private set
        var startPending = false
        var stopRequested = false
        private var appInForeground = false

        val isRunning: Boolean get() = activeInstance != null
        var nextCheckAtWallMs: Long? = null
            private set
        var lastCheckAtWallMs: Long? = null
            private set
        var lastTrigger: String? = null
            private set

        fun preferences(context: Context): SharedPreferences =
            context.getSharedPreferences("weibo_keepalive", Context.MODE_PRIVATE)

        fun setAppForeground(foreground: Boolean) {
            if (appInForeground == foreground) return
            appInForeground = foreground
            activeInstance?.onAppForegroundChanged(foreground)
        }

        fun retryOutcome(prefs: SharedPreferences) = CheckOutcome(
            nextDelayMs = NotificationKeepAlivePolicy.FALLBACK_RETRY_DELAY_MS,
            stopService = false,
            cooldownUntilMs = prefs.getLong(PREF_COOLDOWN, 0L),
            rateLimitedUntilMs = prefs.getLong(PREF_RATE_LIMIT, 0L),
        )
    }

    data class CheckOutcome(
        val nextDelayMs: Long,
        val stopService: Boolean,
        val cooldownUntilMs: Long,
        val rateLimitedUntilMs: Long,
    ) {
        companion object {
            fun fromResult(value: Any?): CheckOutcome? {
                val values = value as? Map<*, *> ?: return null
                return CheckOutcome(
                    nextDelayMs = (values["nextDelayMs"] as? Number)?.toLong() ?: return null,
                    stopService = values["stopService"] as? Boolean ?: return null,
                    cooldownUntilMs = (values["cooldownUntilMs"] as? Number)?.toLong() ?: 0L,
                    rateLimitedUntilMs = (values["rateLimitedUntilMs"] as? Number)?.toLong() ?: 0L,
                )
            }
        }
    }

    private class PendingCheck {
        var watchdog: Runnable? = null
        var wakeLock: PowerManager.WakeLock? = null
        var engine: FlutterEngine? = null
        var channel: MethodChannel? = null
        var nativeHttp: NativeHttpBridge? = null
    }

    private val prefs by lazy { preferences(this) }
    private val mainHandler = Handler(Looper.getMainLooper())
    private val alarmManager by lazy { getSystemService(AlarmManager::class.java)!! }
    private val notificationManager by lazy { getSystemService(NotificationManager::class.java)!! }
    private val connectivityManager by lazy { getSystemService(ConnectivityManager::class.java) }
    private val pollPendingIntent by lazy {
        PendingIntent.getService(
            this,
            NOTIFICATION_ID,
            Intent(this, NotificationKeepAliveService::class.java).setAction(ACTION_POLL_TICK),
            PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private var isForeground = false
    private var check: PendingCheck? = null
    private var lastCheckElapsedMs = 0L
    private var nextCheckAtElapsedMs: Long? = null
    private var userPresentRegistered = false
    private var networkCallbackRegistered = false
    private var sawLostNetwork = false

    private val userPresentReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_USER_PRESENT) {
                maybeTriggerEventCheck("user_present")
            }
        }
    }

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onLost(network: Network) {
            sawLostNetwork = true
        }

        override fun onAvailable(network: Network) {
            if (!sawLostNetwork) return
            sawLostNetwork = false
            maybeTriggerEventCheck("network_reconnect")
        }
    }

    override fun onCreate() {
        super.onCreate()
        val filter = IntentFilter(Intent.ACTION_USER_PRESENT)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(userPresentReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(userPresentReceiver, filter)
            }
            userPresentRegistered = true
        } catch (e: SecurityException) {
            Log.w(TAG, "Couldn't register unlock receiver", e)
        }

        try {
            connectivityManager?.let {
                it.registerDefaultNetworkCallback(networkCallback, mainHandler)
                networkCallbackRegistered = true
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "Couldn't register network callback", e)
        } catch (e: RuntimeException) {
            Log.w(TAG, "Network callback unavailable", e)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val launchedViaForegroundStart = startPending
        startPending = false
        val action = intent?.action
        if (action == ACTION_STOP || stopRequested || !prefs.getBoolean(PREF_ENABLED, false)) {
            stopRequested = false
            if (action == ACTION_STOP) prefs.edit().putBoolean(PREF_ENABLED, false).apply()
            // A pending foreground launch still owes the system its foreground promotion.
            if (!isForeground && (launchedViaForegroundStart || intent == null)) {
                promoteToForeground()
            }
            stopNow()
            return START_NOT_STICKY
        }

        val alreadyForeground = isForeground
        if (!alreadyForeground && !promoteToForeground()) {
            stopNow()
            return START_NOT_STICKY
        }
        activeInstance = this

        when (action) {
            ACTION_POLL_TICK -> {
                val scheduledAt = nextCheckAtElapsedMs
                if (scheduledAt == null || SystemClock.elapsedRealtime() >= scheduledAt) {
                    clearScheduleStatus()
                    maybeTriggerCheck("alarm")
                }
            }
            ACTION_SET_FOREGROUND -> setAppForeground(
                intent.getBooleanExtra(EXTRA_APP_IN_FOREGROUND, appInForeground),
            )
            ACTION_START_OR_UPDATE, null -> {
                intent?.let {
                    setAppForeground(it.getBooleanExtra(EXTRA_APP_IN_FOREGROUND, appInForeground))
                }
                if (alreadyForeground) update() else ensureSchedule()
            }
        }
        return START_STICKY
    }

    fun update() {
        refreshNotification()
        ensureSchedule()
    }

    private fun ensureSchedule() {
        if (appInForeground) {
            cancelAlarm()
        } else if (nextCheckAtWallMs == null && check == null) {
            scheduleAlarm(NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
        }
    }

    private fun onAppForegroundChanged(foreground: Boolean) {
        if (foreground) {
            cancelAlarm()
        } else {
            scheduleAlarm(NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
        }
    }

    private fun scheduleAlarm(requestedMs: Long) {
        val nowWallMs = System.currentTimeMillis()
        val delayMs = NotificationKeepAlivePolicy.clampDelayMs(
            maxOf(requestedMs, blockedUntilWallMs() - nowWallMs),
        )
        val triggerAtElapsedMs = SystemClock.elapsedRealtime() + delayMs
        alarmManager.setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            triggerAtElapsedMs,
            pollPendingIntent,
        )
        nextCheckAtElapsedMs = triggerAtElapsedMs
        nextCheckAtWallMs = nowWallMs + delayMs
    }

    private fun blockedUntilWallMs(): Long =
        maxOf(prefs.getLong(PREF_COOLDOWN, 0L), prefs.getLong(PREF_RATE_LIMIT, 0L))

    private fun cancelAlarm() {
        alarmManager.cancel(pollPendingIntent)
        clearScheduleStatus()
    }

    private fun clearScheduleStatus() {
        nextCheckAtElapsedMs = null
        nextCheckAtWallMs = null
    }

    private fun maybeTriggerEventCheck(trigger: String) {
        if (!NotificationKeepAlivePolicy.shouldTriggerEventCheck(
                appInForeground = appInForeground,
                checkInFlight = check != null,
                nowElapsedMs = SystemClock.elapsedRealtime(),
                lastCheckElapsedMs = lastCheckElapsedMs,
                cooldownUntilWallMs = prefs.getLong(PREF_COOLDOWN, 0L),
                rateLimitedUntilWallMs = prefs.getLong(PREF_RATE_LIMIT, 0L),
                nowWallMs = System.currentTimeMillis(),
                trigger = trigger,
            )
        ) return
        maybeTriggerCheck(trigger)
    }

    private fun maybeTriggerCheck(trigger: String) {
        if (activeInstance !== this || appInForeground || check != null) return
        if (trigger == "alarm" && blockedUntilWallMs() > System.currentTimeMillis()) {
            scheduleAlarm(NotificationKeepAlivePolicy.MIN_POLL_DELAY_MS)
            return
        }

        cancelAlarm()
        lastTrigger = trigger
        val pending = PendingCheck()
        check = pending
        val complete: (CheckOutcome) -> Unit = { outcome ->
            // Let a headless report reply before destroying its engine.
            mainHandler.post { onCheckComplete(pending, outcome) }
        }
        val watchdog = Runnable {
            Log.w(TAG, "Notification check timed out")
            onCheckComplete(pending, retryOutcome(prefs))
        }
        pending.watchdog = watchdog
        mainHandler.postDelayed(watchdog, CHECK_TIMEOUT_MS)

        try {
            val powerManager = getSystemService(PowerManager::class.java)
            pending.wakeLock = powerManager?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG)
            pending.wakeLock?.acquire(CHECK_TIMEOUT_MS)
            val dispatcher = liveTickDispatcher
            if (dispatcher != null) {
                dispatcher(trigger, complete)
            } else {
                runHeadless(pending, trigger, complete)
            }
        } catch (e: RuntimeException) {
            Log.w(TAG, "Couldn't start notification check", e)
            onCheckComplete(pending, retryOutcome(prefs))
        }
    }

    private fun runHeadless(
        pending: PendingCheck,
        trigger: String,
        complete: (CheckOutcome) -> Unit,
    ) {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val engine = FlutterEngine(applicationContext)
        pending.engine = engine
        // The headless check calls Weibo too; give it the same native transport.
        pending.nativeHttp = NativeHttpBridge(applicationContext, engine.dartExecutor.binaryMessenger)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, HEADLESS_CHANNEL)
        pending.channel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method != "reportOutcome") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val outcome = CheckOutcome.fromResult(call.arguments)
            if (outcome == null) {
                result.error("bad_arguments", "Expected a keep-alive check outcome", null)
            } else {
                result.success(null)
            }
            complete(outcome ?: retryOutcome(prefs))
        }
        val entrypoint = DartExecutor.DartEntrypoint(
            loader.findAppBundlePath(),
            "package:flutterweibo/messages/notifications/notification_background.dart",
            "notificationKeepAliveEntrypoint",
        )
        engine.dartExecutor.executeDartEntrypoint(entrypoint, listOf(trigger))
    }

    private fun onCheckComplete(pending: PendingCheck, outcome: CheckOutcome) {
        if (check !== pending) return
        releaseCheck(pending)
        lastCheckAtWallMs = System.currentTimeMillis()
        lastCheckElapsedMs = SystemClock.elapsedRealtime()
        val editor = prefs.edit()
            .putLong(PREF_COOLDOWN, outcome.cooldownUntilMs)
            .putLong(PREF_RATE_LIMIT, outcome.rateLimitedUntilMs)
        if (outcome.stopService) editor.putBoolean(PREF_ENABLED, false)
        editor.apply()
        if (outcome.stopService) {
            stopNow()
        } else if (activeInstance === this && !appInForeground) {
            scheduleAlarm(outcome.nextDelayMs)
        }
    }

    private fun releaseCheck(pending: PendingCheck) {
        check = null
        pending.watchdog?.let(mainHandler::removeCallbacks)
        try {
            pending.channel?.setMethodCallHandler(null)
            pending.nativeHttp?.dispose()
            pending.nativeHttp = null
            pending.engine?.destroy()
        } catch (e: RuntimeException) {
            Log.w(TAG, "Couldn't close headless Flutter engine", e)
        } finally {
            runCatching { pending.wakeLock?.let { if (it.isHeld) it.release() } }
        }
    }

    internal fun stopNow() {
        if (activeInstance === this) activeInstance = null
        cancelAlarm()
        check?.let(::releaseCheck)
        isForeground = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopNow()
    }

    override fun onDestroy() {
        if (userPresentRegistered) unregisterReceiver(userPresentReceiver)
        if (networkCallbackRegistered) {
            runCatching { connectivityManager?.unregisterNetworkCallback(networkCallback) }
        }
        if (activeInstance === this) {
            activeInstance = null
            cancelAlarm()
        }
        check?.let(::releaseCheck)
        mainHandler.removeCallbacksAndMessages(null)
        if (isForeground) stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun promoteToForeground(): Boolean = try {
        ensureChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        isForeground = true
        true
    } catch (e: IllegalStateException) {
        // Includes ForegroundServiceStartNotAllowedException on Android 12+.
        Log.w(TAG, "Foreground promotion disallowed", e)
        false
    } catch (e: SecurityException) {
        Log.w(TAG, "Foreground promotion denied", e)
        false
    }

    private fun isChineseLocale(): Boolean =
        resources.configuration.locales.let { locales ->
            !locales.isEmpty && locales[0].language == "zh"
        }

    private fun ensureChannel() {
        val zh = isChineseLocale()
        val channelName = if (zh) "后台通知检查" else "Background notification checks"
        val channelDescription = if (zh) {
            "在后台按需检查新的微博互动与私信提醒"
        } else {
            "Checks for new Weibo interactions and messages in the background"
        }
        val existing = notificationManager.getNotificationChannel(CHANNEL_ID)
        if (existing == null) {
            notificationManager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    channelName,
                    NotificationManager.IMPORTANCE_MIN,
                ).apply {
                    description = channelDescription
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                    lockscreenVisibility = Notification.VISIBILITY_SECRET
                },
            )
        } else if (existing.name != channelName || existing.description != channelDescription) {
            existing.name = channelName
            existing.description = channelDescription
            notificationManager.createNotificationChannel(existing)
        }
    }

    private fun refreshNotification() {
        ensureChannel()
        notificationManager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val contentIntent = packageManager.getLaunchIntentForPackage(packageName)?.let { launch ->
            PendingIntent.getActivity(
                this,
                NOTIFICATION_ID,
                launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(prefs.getString(PREF_TITLE, null)?.ifBlank { null } ?: "FlutterWeibo")
            .setContentText(prefs.getString(PREF_SUBTITLE, ""))
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_SECRET)
            .build()
    }
}
