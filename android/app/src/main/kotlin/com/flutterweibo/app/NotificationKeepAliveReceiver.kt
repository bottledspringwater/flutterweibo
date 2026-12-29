package com.flutterweibo.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.flutterweibo.app.NotificationKeepAliveService as KeepAlive
import java.util.concurrent.atomic.AtomicBoolean

class NotificationKeepAliveReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != KeepAlive.ACTION_POLL_TICK) return
        val appContext = context.applicationContext
        val prefs = KeepAlive.preferences(appContext)
        if (!prefs.getBoolean(KeepAlive.PREF_ENABLED, false) || KeepAlive.isAppInForeground) {
            KeepAlive.cancelPollAlarm(appContext)
            return
        }
        KeepAlive.activeInstance?.let {
            it.onPollTickAlarm()
            return
        }
        if (KeepAlive.blockedUntilWallMs(prefs) > System.currentTimeMillis()) {
            KeepAlive.schedulePollAlarm(appContext, NotificationKeepAlivePolicy.MIN_POLL_DELAY_MS)
            return
        }
        if (KeepAlive.tryStartFromBackground(appContext, KeepAlive.ACTION_POLL_TICK)) return

        val pendingResult = goAsync()
        val finished = AtomicBoolean()
        fun finishOnce() {
            if (finished.compareAndSet(false, true)) pendingResult.finish()
        }
        try {
            KeepAlive.runHeadlessFromReceiver(appContext, "alarm", ::finishOnce)
        } catch (e: Throwable) {
            finishOnce()
            Log.w("NotificationKeepAlive", "Broadcast check failed", e)
            KeepAlive.schedulePollAlarm(appContext, NotificationKeepAlivePolicy.FALLBACK_RETRY_DELAY_MS)
        }
    }
}

class NotificationKeepAliveBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) return
        val appContext = context.applicationContext
        if (!KeepAlive.preferences(appContext).getBoolean(KeepAlive.PREF_ENABLED, false)) return
        if (NotificationKeepAlivePolicy.shouldScheduleOnlyOnBootOrUpdate(intent.action)) {
            KeepAlive.schedulePollAlarm(appContext, NotificationKeepAlivePolicy.POST_UPDATE_POLL_DELAY_MS)
            return
        }
        if (!KeepAlive.tryStartFromBackground(appContext, KeepAlive.ACTION_START_OR_UPDATE)) {
            KeepAlive.schedulePollAlarm(appContext, NotificationKeepAlivePolicy.DEFAULT_POLL_DELAY_MS)
        }
    }
}
