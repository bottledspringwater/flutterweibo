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
        private const val CHANNEL_ID = "weibo_background_keepalive_v2"
        private const val NOTIFICATION_ID = 41022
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
        val isAppInForeground: Boolean get() = appInForeground
        private const val PREF_CONSECUTIVE_EMPTY = "consecutiveEmpty"
        private const val PREF_NEXT = "nextCheckAtWallMs"
        private const val PREF_LAST = "lastCheckAtWallMs"
        private const val PREF_TRIGGER = "lastTrigger"
        private var nextCheckAtElapsedMs: Long? = null
        private var lastCheckElapsedMs = 0L
        private var check: HeadlessCheckSession? = null

        fun preferences(context: Context): SharedPreferences =
            context.getSharedPreferences("weibo_keepalive", Context.MODE_PRIVATE)

        fun nextCheckAtWallMs(prefs: SharedPreferences) = prefs.getLong(PREF_NEXT, 0L).takeIf { it > 0 }
        fun lastCheckAtWallMs(prefs: SharedPreferences) = prefs.getLong(PREF_LAST, 0L).takeIf { it > 0 }
        fun lastTrigger(prefs: SharedPreferences) = prefs.getString(PREF_TRIGGER, null)

        fun setAppForeground(context: Context, foreground: Boolean) {
            if (appInForeground == foreground) return
            appInForeground = foreground
            if (foreground) {
                cancelPollAlarm(context)
                return
            }
            val prefs = preferences(context)
            prefs.edit().putInt(PREF_CONSECUTIVE_EMPTY, 0).apply()
            if (prefs.getBoolean(PREF_ENABLED, false)) {
                schedulePollAlarm(context, NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
            }
        }

        fun tryStartFromBackground(context: Context, action: String): Boolean {
            val appContext = context.applicationContext
            val intent = Intent(appContext, NotificationKeepAliveService::class.java).setAction(action)
            val started = try {
                appContext.startForegroundService(intent) != null
            } catch (e: RuntimeException) {
                Log.w(TAG, "Foreground service start failed", e)
                false
            }
            if (started) startPending = true
            return started
        }

        fun blockedUntilWallMs(prefs: SharedPreferences): Long =
            maxOf(prefs.getLong(PREF_COOLDOWN, 0L), prefs.getLong(PREF_RATE_LIMIT, 0L))

        fun pollBroadcastPendingIntent(context: Context): PendingIntent {
            val appContext = context.applicationContext
            return PendingIntent.getBroadcast(
                appContext, NOTIFICATION_ID,
                Intent(appContext, NotificationKeepAliveReceiver::class.java).setAction(ACTION_POLL_TICK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun alarmManager(context: Context): AlarmManager {
            val appContext = context.applicationContext
            val manager = appContext.getSystemService(AlarmManager::class.java)!!
            val legacy = PendingIntent.getService(
                appContext, NOTIFICATION_ID,
                Intent(appContext, NotificationKeepAliveService::class.java).setAction(ACTION_POLL_TICK),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            )
            if (legacy != null) {
                manager.cancel(legacy)
                legacy.cancel()
            }
            return manager
        }

        fun schedulePollAlarm(context: Context, requestedMs: Long) {
            val prefs = preferences(context)
            val now = System.currentTimeMillis()
            val delay = NotificationKeepAlivePolicy.clampDelayMs(maxOf(requestedMs, blockedUntilWallMs(prefs) - now))
            val at = SystemClock.elapsedRealtime() + delay
            alarmManager(context).setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pollBroadcastPendingIntent(context),
            )
            nextCheckAtElapsedMs = at
            prefs.edit().putLong(PREF_NEXT, now + delay).apply()
        }

        fun cancelPollAlarm(context: Context) {
            alarmManager(context).cancel(pollBroadcastPendingIntent(context))
            nextCheckAtElapsedMs = null
            preferences(context).edit().remove(PREF_NEXT).apply()
        }

        fun disablePolling(context: Context) {
            check?.finish(null)
            cancelPollAlarm(context)
        }

        fun runHeadlessFromReceiver(context: Context, trigger: String, onDone: () -> Unit) {
            startCheck(context.applicationContext, trigger, null, onDone)
        }

        private fun startCheck(
            context: Context,
            trigger: String,
            owner: NotificationKeepAliveService?,
            onDone: () -> Unit = {},
        ) {
            if (check != null) return onDone()
            cancelPollAlarm(context)
            val session = HeadlessCheckSession(context, trigger, owner, onDone)
            check = session
            session.start()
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
        val notificationsSubmitted: Int = 0,
    ) {
        companion object {
            fun fromResult(value: Any?): CheckOutcome? {
                val values = value as? Map<*, *> ?: return null
                return CheckOutcome(
                    nextDelayMs = (values["nextDelayMs"] as? Number)?.toLong() ?: return null,
                    notificationsSubmitted = (values["notificationsSubmitted"] as? Number)?.toInt() ?: 0,
                    stopService = values["stopService"] as? Boolean ?: return null,
                    cooldownUntilMs = (values["cooldownUntilMs"] as? Number)?.toLong() ?: 0L,
                    rateLimitedUntilMs = (values["rateLimitedUntilMs"] as? Number)?.toLong() ?: 0L,
                )
            }
        }
    }

    private val prefs by lazy { preferences(this) }
    private val mainHandler = Handler(Looper.getMainLooper())
    private val notificationManager by lazy { getSystemService(NotificationManager::class.java)!! }
    private val connectivityManager by lazy { getSystemService(ConnectivityManager::class.java) }
    private var isForeground = false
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
            stopPreservingSchedule()
            return START_NOT_STICKY
        }
        activeInstance = this

        when (action) {
            ACTION_POLL_TICK -> onPollTickAlarm()
            ACTION_SET_FOREGROUND -> setAppForeground(
                applicationContext,
                intent.getBooleanExtra(EXTRA_APP_IN_FOREGROUND, appInForeground),
            )
            ACTION_START_OR_UPDATE, null -> {
                intent?.let {
                    setAppForeground(applicationContext, it.getBooleanExtra(EXTRA_APP_IN_FOREGROUND, appInForeground))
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
            cancelPollAlarm(applicationContext)
        } else if (nextCheckAtElapsedMs == null && check == null) {
            schedulePollAlarm(applicationContext, NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
        }
    }

    fun onPollTickAlarm() {
        if (appInForeground || activeInstance !== this) return
        val scheduledAt = nextCheckAtElapsedMs
        if (scheduledAt != null && SystemClock.elapsedRealtime() + 2_000L < scheduledAt) {
            // A premature tick must still re-arm the one-shot wakeup alarm.
            schedulePollAlarm(applicationContext, scheduledAt - SystemClock.elapsedRealtime())
            return
        }
        if (blockedUntilWallMs(prefs) > System.currentTimeMillis()) {
            schedulePollAlarm(applicationContext, NotificationKeepAlivePolicy.MIN_POLL_DELAY_MS)
            return
        }
        maybeTriggerCheck("alarm")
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
        startCheck(applicationContext, trigger, this)
    }

    // All check admission, completion and cancellation runs on the main looper.
    // A receiver session owns its own handler and survives service teardown.
    private class HeadlessCheckSession(
        private val context: Context,
        private val trigger: String,
        val owner: NotificationKeepAliveService?,
        private val onDone: () -> Unit,
    ) {
        private val prefs = preferences(context)
        private val handler = Handler(Looper.getMainLooper())
        private val effectiveEmpty = NotificationKeepAlivePolicy.effectiveEmptyCount(
            prefs.getInt(PREF_CONSECUTIVE_EMPTY, 0), trigger,
        )
        private val timeoutMs = if (owner == null) NotificationKeepAlivePolicy.BROADCAST_CHECK_TIMEOUT_MS
            else NotificationKeepAlivePolicy.SERVICE_CHECK_TIMEOUT_MS
        private val dartDeadlineMs = if (owner == null) NotificationKeepAlivePolicy.BROADCAST_DART_DEADLINE_MS
            else NotificationKeepAlivePolicy.SERVICE_DART_DEADLINE_MS
        private var wakeLock: PowerManager.WakeLock? = null
        private var engine: FlutterEngine? = null
        private var channel: MethodChannel? = null
        private var nativeHttp: NativeHttpBridge? = null

        fun start() {
            handler.postDelayed({ finish(retryOutcome(prefs)) }, timeoutMs)
            try {
                prefs.edit().putString(PREF_TRIGGER, trigger).apply()
                val power = context.getSystemService(PowerManager::class.java)
                wakeLock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG)
                wakeLock?.acquire(timeoutMs)
                val dispatcher = liveTickDispatcher
                if (owner != null && dispatcher != null) dispatcher(trigger, ::complete) else runHeadless()
            } catch (e: Throwable) {
                Log.w(TAG, "Couldn't start notification check", e)
                finish(retryOutcome(prefs))
            }
        }

        private fun complete(outcome: CheckOutcome) {
            // Reply to Dart before tearing down its messenger.
            handler.post { finish(outcome) }
        }

        private fun runHeadless() {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val engine = FlutterEngine(context)
            this.engine = engine
            // The headless check calls Weibo too; give it the same native transport.
            nativeHttp = NativeHttpBridge(context, engine.dartExecutor.binaryMessenger)
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, HEADLESS_CHANNEL)
            this.channel = channel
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
            engine.dartExecutor.executeDartEntrypoint(
                entrypoint,
                listOf(trigger, effectiveEmpty.toString(), dartDeadlineMs.toString()),
            )
        }

        fun finish(outcome: CheckOutcome?) {
            if (check !== this) return
            check = null
            try {
                handler.removeCallbacksAndMessages(null)
                runCatching { channel?.setMethodCallHandler(null) }
                runCatching { nativeHttp?.dispose() }
                runCatching { engine?.destroy() }.onFailure { Log.w(TAG, "Engine cleanup failed", it) }
                if (outcome != null) recordOutcome(outcome)
            } finally {
                runCatching { wakeLock?.let { if (it.isHeld) it.release() } }
                onDone()
            }
        }

        private fun recordOutcome(outcome: CheckOutcome) {
            lastCheckElapsedMs = SystemClock.elapsedRealtime()
            val editor = prefs.edit()
                .putLong(PREF_LAST, System.currentTimeMillis())
                .putLong(PREF_COOLDOWN, outcome.cooldownUntilMs)
                .putLong(PREF_RATE_LIMIT, outcome.rateLimitedUntilMs)
                .putInt(PREF_CONSECUTIVE_EMPTY, NotificationKeepAlivePolicy.nextConsecutiveEmpty(
                    effectiveEmpty, outcome.notificationsSubmitted,
                ))
            if (outcome.stopService) editor.putBoolean(PREF_ENABLED, false)
            editor.apply()
            if (!prefs.getBoolean(PREF_ENABLED, false)) {
                activeInstance?.stopNow() ?: cancelPollAlarm(context)
            } else if (!appInForeground) {
                schedulePollAlarm(context, outcome.nextDelayMs)
            }
        }
    }

    private fun releaseOwnedCheck() {
        if (activeInstance === this) activeInstance = null
        check?.takeIf { it.owner === this }?.finish(null)
    }

    private fun stopInstance() {
        releaseOwnedCheck()
        isForeground = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    internal fun stopNow() {
        disablePolling(applicationContext)
        stopInstance()
    }

    private fun stopPreservingSchedule() {
        stopInstance()
        if (prefs.getBoolean(PREF_ENABLED, false) && !appInForeground) {
            schedulePollAlarm(applicationContext, NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopPreservingSchedule()
    }

    override fun onDestroy() {
        if (userPresentRegistered) unregisterReceiver(userPresentReceiver)
        if (networkCallbackRegistered) {
            runCatching { connectivityManager?.unregisterNetworkCallback(networkCallback) }
        }
        releaseOwnedCheck()
        val preserve = NotificationKeepAlivePolicy.shouldPreserveScheduleAfterServiceStop(
            prefs.getBoolean(PREF_ENABLED, false), stopRequested,
        )
        if (!preserve) {
            cancelPollAlarm(applicationContext)
        } else if (!appInForeground && nextCheckAtElapsedMs == null) {
            schedulePollAlarm(applicationContext, NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
        }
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
    } catch (e: RuntimeException) {
        Log.w(TAG, "Foreground promotion failed", e)
        false
    }

    private fun isChineseLocale(): Boolean =
        resources.configuration.locales.let { locales ->
            !locales.isEmpty && locales[0].language == "zh"
        }

    private fun ensureChannel() {
        runCatching { notificationManager.deleteNotificationChannel("weibo_background_keepalive") }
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
                    NotificationManager.IMPORTANCE_LOW,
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
