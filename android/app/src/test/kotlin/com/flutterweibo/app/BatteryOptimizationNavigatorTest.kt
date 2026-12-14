package com.flutterweibo.app

import com.flutterweibo.app.BatteryOptimizationNavigator.Target.Activity
import com.flutterweibo.app.BatteryOptimizationNavigator.Target.AppDetails
import com.flutterweibo.app.BatteryOptimizationNavigator.Target.BatteryOptimizationSettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BatteryOptimizationNavigatorTest {
    private val packageName = "com.flutterweibo.app"
    private val appLabel = "微博"
    private val appDetails = AppDetails(packageName)
    private val oemFallback = listOf(appDetails, BatteryOptimizationSettings)

    private fun targets(manufacturer: String = "", brand: String = "") =
        BatteryOptimizationNavigator.targets(manufacturer, brand, packageName, appLabel)

    @Test
    fun xiaomiAliasesUsePowerKeeperWithAppExtrasAndExcludeAutostart() {
        val expected = listOf(
            Activity(
                "com.miui.powerkeeper",
                "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                mapOf("package_name" to packageName, "package_label" to appLabel),
            ),
        ) + oemFallback
        for (alias in listOf(" Xiaomi ", "Redmi", "POCO", "BlackShark")) {
            val resolved = targets(manufacturer = alias, brand = "unknown")
            assertEquals(alias, expected, resolved)
            assertFalse(
                resolved.any {
                    it is Activity &&
                        it.className == "com.miui.permcenter.autostart.AutoStartManagementActivity"
                },
            )
            assertEquals(alias, expected, targets(manufacturer = "unknown", brand = alias))
        }
    }

    @Test
    fun oplusAliasesTryBothPowerManagersThenBothStartupManagers() {
        val expected = listOf(
            Activity("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity"),
            Activity("com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity"),
            Activity("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            Activity("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
        ) + oemFallback
        for (alias in listOf("OPPO", "OnePlus", "realme")) {
            assertEquals(alias, expected, targets(manufacturer = alias))
            assertEquals(alias, expected, targets(brand = alias))
        }
    }

    @Test
    fun vivoAndIqoOUseOrderedVivoTargets() {
        val expected = listOf(
            Activity("com.iqoo.powersaving", "com.iqoo.powersaving.PowerSavingManagerActivity"),
            Activity("com.vivo.abe", "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity"),
            Activity("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
        ) + oemFallback
        assertEquals(expected, targets(manufacturer = "VIVO"))
        assertEquals(expected, targets(brand = "iQOO"))
    }

    @Test
    fun honorBrandUsesHonorTargetBeforeLegacyHuaweiTarget() {
        val huaweiStartup = Activity(
            "com.huawei.systemmanager",
            "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        )
        val honorStartup = Activity(
            "com.hihonor.systemmanager",
            "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        )
        val huaweiProtect = Activity(
            "com.huawei.systemmanager",
            "com.huawei.systemmanager.optimize.process.ProtectActivity",
        )
        assertEquals(listOf(huaweiStartup, huaweiProtect) + oemFallback, targets(manufacturer = "HUAWEI"))
        val honor = listOf(honorStartup, huaweiStartup) + oemFallback
        assertEquals(honor, targets(manufacturer = "HUAWEI", brand = "HONOR"))
        assertEquals(honor, targets(manufacturer = "HONOR"))
    }

    @Test
    fun samsungStartsWithAppDetailsAndMeizuTriesItsPowerActivityFirst() {
        assertEquals(oemFallback, targets(brand = "samsung"))
        assertEquals(oemFallback, targets(manufacturer = "SAMSUNG"))
        assertEquals(
            listOf(Activity("com.meizu.safe", "com.meizu.safe.powerui.PowerAppPermissionActivity")) + oemFallback,
            targets(manufacturer = "Meizu"),
        )
    }

    @Test
    fun otherDevicesStartWithAppDetailsBeforeStandardBatterySettings() {
        for (manufacturer in listOf("Google", "AOSP", "Motorola", "Nothing", "other", "")) {
            assertEquals(manufacturer, listOf(appDetails, BatteryOptimizationSettings), targets(manufacturer))
        }
    }

    @Test
    fun absentAndUnexportedActivitiesFallThroughToAppDetailsAndThenStandardSettings() {
        val targets = targets(manufacturer = "Huawei")
        for (available in listOf(appDetails, BatteryOptimizationSettings)) {
            val attempted = mutableListOf<BatteryOptimizationNavigator.Target>()
            assertTrue(BatteryOptimizationNavigator.open(targets) { target ->
                attempted.add(target)
                when (target) {
                    targets[0] -> throw NoSuchElementException("activity unavailable")
                    targets[1] -> throw SecurityException("activity not exported")
                    available -> Unit
                    else -> throw NoSuchElementException("settings unavailable")
                }
            })
            assertEquals(targets.take(targets.indexOf(available) + 1), attempted)
        }
    }

    @Test
    fun firstSuccessfulOemActivityStopsTheChain() {
        val targets = targets(manufacturer = "Xiaomi")
        val attempted = mutableListOf<BatteryOptimizationNavigator.Target>()
        assertTrue(BatteryOptimizationNavigator.open(targets) { attempted.add(it) })
        assertEquals(listOf(targets.first()), attempted)
    }

    @Test
    fun oemAutoStartTargetsExcludeFallbackAndReturnEmptyForGoogleAndSamsung() {
        assertEquals(
            listOf(
                Activity("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
            ),
            BatteryOptimizationNavigator.oemAutoStartTargets("Xiaomi", "Redmi", packageName),
        )
        assertEquals(
            listOf(
                Activity("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
                Activity("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            ),
            BatteryOptimizationNavigator.oemAutoStartTargets("OPPO", "OnePlus", packageName),
        )
        for ((manufacturer, brand) in listOf(
            "Google" to "Pixel",
            "Google" to "google",
            "samsung" to "samsung",
            "SAMSUNG" to "SM-S918B",
            "AOSP" to "generic",
            null to null,
        )) {
            assertEquals(
                "$manufacturer/$brand",
                emptyList<BatteryOptimizationNavigator.Target>(),
                BatteryOptimizationNavigator.oemAutoStartTargets(manufacturer, brand, packageName),
            )
        }
    }

    @Test
    fun autoStartTargetsPrioritizeOemAutostartBeforeAppDetails() {
        assertEquals(
            listOf(
                Activity("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
                appDetails,
            ),
            BatteryOptimizationNavigator.autoStartTargets("Xiaomi", "Redmi", packageName),
        )
        assertEquals(
            listOf(
                Activity("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
                Activity("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
                appDetails,
            ),
            BatteryOptimizationNavigator.autoStartTargets("OPPO", "OnePlus", packageName),
        )
        assertEquals(
            listOf(appDetails),
            BatteryOptimizationNavigator.autoStartTargets("Google", "Pixel", packageName),
        )
    }

    @Test
    fun reportsFailureOnlyAfterEveryLaunchThrows() {
        val targets = targets(manufacturer = "OnePlus")
        val attempted = mutableListOf<BatteryOptimizationNavigator.Target>()
        assertFalse(BatteryOptimizationNavigator.open(targets) { target ->
            attempted.add(target)
            throw SecurityException("activity unavailable")
        })
        assertEquals(targets, attempted)
    }
}
