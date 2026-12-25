package com.flutterweibo.app

import android.content.Intent
import android.os.Build
import android.os.PowerManager
import com.flutterweibo.app.NotificationKeepAliveService.CheckOutcome
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class NotificationKeepAliveController(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "weibo/notification_keepalive")
    private val context = activity.applicationContext
    private val prefs = NotificationKeepAliveService.preferences(context)
    private var activityVisible = false

    private val dispatcher: (String, (CheckOutcome) -> Unit) -> Unit = { trigger, complete ->
        activity.runOnUiThread {
            if (!activityVisible) {
                complete(NotificationKeepAliveService.retryOutcome(prefs))
                return@runOnUiThread
            }
            channel.invokeMethod("onKeepAliveTick", mapOf("trigger" to trigger), object : MethodChannel.Result {
                override fun success(result: Any?) {
                    complete(CheckOutcome.fromResult(result) ?: NotificationKeepAliveService.retryOutcome(prefs))
                }

                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                    complete(NotificationKeepAliveService.retryOutcome(prefs))
                }

                override fun notImplemented() {
                    complete(NotificationKeepAliveService.retryOutcome(prefs))
                }
            })
        }
    }

    init {
        channel.setMethodCallHandler(this)
    }

    fun onActivityVisibilityChanged(visible: Boolean) {
        activityVisible = visible
        if (visible) {
            NotificationKeepAliveService.liveTickDispatcher = dispatcher
        } else if (NotificationKeepAliveService.liveTickDispatcher === dispatcher) {
            NotificationKeepAliveService.liveTickDispatcher = null
        }
        setAppForeground(visible)
        if (visible && prefs.getBoolean(NotificationKeepAliveService.PREF_ENABLED, false)) {
            startServiceIfNeeded()
        }
    }

    private fun setAppForeground(foreground: Boolean) {
        NotificationKeepAliveService.setAppForeground(context, foreground)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        when (call.method) {
            "sync" -> {
                val enabled = args?.get("enabled") as? Boolean
                if (enabled == null) {
                    result.error("bad_arguments", "Expected an enabled setting", null)
                } else {
                    result.success(sync(enabled, args))
                }
            }
            "setAppForeground" -> {
                val foreground = (call.arguments as? Boolean) ?: foregroundArgument(args)
                if (foreground == null) {
                    result.error("bad_arguments", "Expected a foreground setting", null)
                } else {
                    setAppForeground(activityVisible || foreground)
                    result.success(null)
                }
            }
            "stop" -> {
                prefs.edit().putBoolean(NotificationKeepAliveService.PREF_ENABLED, false).apply()
                stopService()
                result.success(null)
            }
            "getStatus" -> result.success(status())
            "openAutoStartSettings" -> result.success(
                BatteryOptimizationNavigator.open(autoStartTargets(), activity::launchBatterySettings),
            )
            else -> result.notImplemented()
        }
    }

    private fun foregroundArgument(args: Map<*, *>?): Boolean? =
        (args?.get(NotificationKeepAliveService.EXTRA_APP_IN_FOREGROUND) as? Boolean)
            ?: (args?.get("foreground") as? Boolean)

    private fun sync(enabled: Boolean, args: Map<*, *>): Boolean {
        val shouldRun = enabled && ((args["active"] as? Boolean) ?: true)
        val editor = prefs.edit().putBoolean(NotificationKeepAliveService.PREF_ENABLED, shouldRun)
        (args["title"] as? String)?.let { editor.putString(NotificationKeepAliveService.PREF_TITLE, it) }
        (args["subtitle"] as? String)?.let { editor.putString(NotificationKeepAliveService.PREF_SUBTITLE, it) }
        editor.apply()
        val effectiveForeground = activityVisible || (foregroundArgument(args) == true)
        setAppForeground(effectiveForeground)
        if (!shouldRun) {
            stopService()
            return true
        }

        return startServiceIfNeeded()
    }

    private fun startServiceIfNeeded(): Boolean {
        NotificationKeepAliveService.stopRequested = false
        val active = NotificationKeepAliveService.activeInstance
        if (active != null) {
            active.update()
            return true
        }
        if (NotificationKeepAliveService.startPending) return true
        if (!activityVisible) return false

        return NotificationKeepAliveService.tryStartFromBackground(
            context, NotificationKeepAliveService.ACTION_START_OR_UPDATE,
        )
    }

    private fun stopService() {
        val pending = NotificationKeepAliveService.startPending
        val active = NotificationKeepAliveService.activeInstance
        if (!pending && active != null) return active.stopNow()

        NotificationKeepAliveService.disablePolling(context)
        if (pending) {
            NotificationKeepAliveService.stopRequested = true
        } else {
            context.stopService(Intent(context, NotificationKeepAliveService::class.java))
        }
    }

    private fun autoStartTargets() =
        BatteryOptimizationNavigator.oemAutoStartTargets(Build.MANUFACTURER, Build.BRAND, context.packageName)

    private fun status(): Map<String, Any?> {
        val powerManager = context.getSystemService(PowerManager::class.java)
        val hasAutoStartSettings = autoStartTargets().any { target ->
            runCatching {
                activity.resolveActivityCompat(activity.batterySettingsIntent(target))
                    ?.activityInfo?.exported == true
            }.getOrDefault(false)
        }
        return mapOf(
            "enabled" to prefs.getBoolean(NotificationKeepAliveService.PREF_ENABLED, false),
            "isRunning" to NotificationKeepAliveService.isRunning,
            "nextCheckAtWallMs" to NotificationKeepAliveService.nextCheckAtWallMs(prefs),
            "lastCheckAtWallMs" to NotificationKeepAliveService.lastCheckAtWallMs(prefs),
            "lastTrigger" to NotificationKeepAliveService.lastTrigger(prefs),
            "ignoringBatteryOptimizations" to
                (powerManager?.isIgnoringBatteryOptimizations(context.packageName) == true),
            "hasAutoStartSettings" to hasAutoStartSettings,
        )
    }

    fun detach() {
        activityVisible = false
        channel.setMethodCallHandler(null)
        if (NotificationKeepAliveService.liveTickDispatcher === dispatcher) {
            NotificationKeepAliveService.liveTickDispatcher = null
        }
    }
}
