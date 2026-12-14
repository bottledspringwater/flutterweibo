package com.flutterweibo.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationKeepAlivePolicyTest {
    @Test
    fun clampsDelayAtTwoMinutesAndEightHours() {
        assertEquals(120_000L, NotificationKeepAlivePolicy.clampDelayMs(Long.MIN_VALUE))
        assertEquals(120_000L, NotificationKeepAlivePolicy.clampDelayMs(120_000L))
        assertEquals(900_000L, NotificationKeepAlivePolicy.clampDelayMs(900_000L))
        assertEquals(28_800_000L, NotificationKeepAlivePolicy.clampDelayMs(28_800_000L))
        assertEquals(28_800_000L, NotificationKeepAlivePolicy.clampDelayMs(Long.MAX_VALUE))
    }

    @Test
    fun suppressesEventsWhileForegroundOrChecking() {
        for (trigger in eventTriggers) {
            assertFalse(shouldTrigger(trigger, appInForeground = true))
            assertFalse(shouldTrigger(trigger, checkInFlight = true))
        }
    }

    @Test
    fun debouncesBothEventsUntilSixtySecondsAfterACompletedCheck() {
        for (trigger in eventTriggers) {
            assertFalse(shouldTrigger(trigger, lastCheckElapsedMs = 40_001L))
            assertTrue(shouldTrigger(trigger, lastCheckElapsedMs = 40_000L))
            assertTrue(shouldTrigger(trigger, lastCheckElapsedMs = 39_999L))
            assertTrue(shouldTrigger(trigger, nowElapsedMs = 5_000L))
        }
    }

    @Test
    fun onlyReconnectBypassesAnOrdinaryCooldown() {
        assertFalse(shouldTrigger("user_present", cooldownUntilWallMs = 1_000_001L))
        assertTrue(shouldTrigger("network_reconnect", cooldownUntilWallMs = 1_000_001L))
        assertTrue(shouldTrigger("user_present", cooldownUntilWallMs = 1_000_000L))
    }

    @Test
    fun neitherEventBypassesAnActiveRateLimit() {
        for (trigger in eventTriggers) {
            assertFalse(shouldTrigger(trigger, rateLimitedUntilWallMs = 1_000_001L))
            assertTrue(shouldTrigger(trigger, rateLimitedUntilWallMs = 1_000_000L))
        }
    }

    @Test
    fun otherTriggersUseTheCommonGuardsOnly() {
        assertTrue(shouldTrigger("other", cooldownUntilWallMs = 1_000_001L))
        assertFalse(shouldTrigger("other", rateLimitedUntilWallMs = 1_000_001L))
    }

    private val eventTriggers = listOf("user_present", "network_reconnect")

    private fun shouldTrigger(
        trigger: String,
        appInForeground: Boolean = false,
        checkInFlight: Boolean = false,
        nowElapsedMs: Long = 100_000L,
        lastCheckElapsedMs: Long = 0L,
        cooldownUntilWallMs: Long = 0L,
        rateLimitedUntilWallMs: Long = 0L,
    ) = NotificationKeepAlivePolicy.shouldTriggerEventCheck(
        appInForeground = appInForeground,
        checkInFlight = checkInFlight,
        nowElapsedMs = nowElapsedMs,
        lastCheckElapsedMs = lastCheckElapsedMs,
        cooldownUntilWallMs = cooldownUntilWallMs,
        rateLimitedUntilWallMs = rateLimitedUntilWallMs,
        nowWallMs = 1_000_000L,
        trigger = trigger,
    )
}
