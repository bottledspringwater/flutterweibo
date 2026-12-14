package com.flutterweibo.app

object NotificationKeepAlivePolicy {
    const val DEFAULT_POLL_DELAY_MS = 120_000L
    const val MIN_POLL_DELAY_MS = 120_000L
    const val MAX_POLL_DELAY_MS = 8 * 3_600_000L
    const val EVENT_DEBOUNCE_MS = 60_000L
    const val FALLBACK_RETRY_DELAY_MS = 15 * 60_000L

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
