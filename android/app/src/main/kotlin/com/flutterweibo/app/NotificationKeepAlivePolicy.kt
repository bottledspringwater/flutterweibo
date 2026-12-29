package com.flutterweibo.app

object NotificationKeepAlivePolicy {
    const val DEFAULT_POLL_DELAY_MS = 120_000L
    const val MIN_POLL_DELAY_MS = 120_000L
    const val MAX_POLL_DELAY_MS = 8 * 3_600_000L
    const val EVENT_DEBOUNCE_MS = 60_000L
    const val FALLBACK_RETRY_DELAY_MS = 15 * 60_000L
    const val POST_UPDATE_POLL_DELAY_MS = 180_000L

    const val SERVICE_CHECK_TIMEOUT_MS = 25_000L
    const val BROADCAST_CHECK_TIMEOUT_MS = 8_500L
    const val SERVICE_DART_DEADLINE_MS = 20_000L
    const val BROADCAST_DART_DEADLINE_MS = 6_500L
    const val MAX_CONSECUTIVE_EMPTY = 100

    fun effectiveEmptyCount(storedEmpty: Int, trigger: String): Int = when (trigger) {
        "user_present", "network_reconnect" -> 0
        else -> storedEmpty.coerceIn(0, MAX_CONSECUTIVE_EMPTY)
    }

    fun nextConsecutiveEmpty(effectiveEmpty: Int, notificationsSubmitted: Int): Int =
        if (notificationsSubmitted > 0) 0 else effectiveEmpty.coerceIn(0, MAX_CONSECUTIVE_EMPTY - 1) + 1

    fun shouldPreserveScheduleAfterServiceStop(enabled: Boolean, stopRequested: Boolean): Boolean =
        enabled && !stopRequested

    /**
     * An app update must not start a background check right away: the first
     * foreground launch after the update needs to restore the login session
     * without racing a headless poll over the same credential stores.
     */
    fun shouldScheduleOnlyOnBootOrUpdate(action: String?): Boolean =
        action == "android.intent.action.MY_PACKAGE_REPLACED"

    fun clampDelayMs(requestedMs: Long): Long =
        requestedMs.coerceIn(MIN_POLL_DELAY_MS, MAX_POLL_DELAY_MS)

    fun shouldTriggerEventCheck(
        appInForeground: Boolean,
        checkInFlight: Boolean,
        nowElapsedMs: Long,
        lastCheckElapsedMs: Long,
        cooldownUntilWallMs: Long,
        rateLimitedUntilWallMs: Long,
        nowWallMs: Long,
        trigger: String,
    ): Boolean {
        if (appInForeground || checkInFlight) return false
        if (lastCheckElapsedMs > 0L && nowElapsedMs - lastCheckElapsedMs < EVENT_DEBOUNCE_MS) {
            return false
        }
        if (rateLimitedUntilWallMs > nowWallMs) return false
        return trigger != "user_present" || cooldownUntilWallMs <= nowWallMs
    }
}
