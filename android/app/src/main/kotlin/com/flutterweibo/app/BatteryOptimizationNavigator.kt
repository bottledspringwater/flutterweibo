package com.flutterweibo.app

internal object BatteryOptimizationNavigator {
    sealed interface Target {
        data class Activity(
            val packageName: String,
            val className: String,
            val extras: Map<String, String> = emptyMap(),
        ) : Target

        data class AppDetails(val packageName: String) : Target
        data object BatteryOptimizationSettings : Target
    }

    private enum class Family { XIAOMI, OPLUS, VIVO, HUAWEI, HONOR, SAMSUNG, MEIZU }

    private fun family(value: String): Family? = when (value.trim().lowercase()) {
        "xiaomi", "redmi", "poco", "blackshark" -> Family.XIAOMI
        "oppo", "oneplus", "realme" -> Family.OPLUS
        "vivo", "iqoo" -> Family.VIVO
        "huawei" -> Family.HUAWEI
        "honor" -> Family.HONOR
        "samsung" -> Family.SAMSUNG
        "meizu" -> Family.MEIZU
        else -> null
    }

    fun targets(manufacturer: String, brand: String, packageName: String, appLabel: String): List<Target> {
        val appDetails = Target.AppDetails(packageName)
        val standardSettings = Target.BatteryOptimizationSettings
        val oemTargets = when (family(brand) ?: family(manufacturer)) {
            Family.XIAOMI -> listOf(
                Target.Activity(
                    "com.miui.powerkeeper",
                    "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                    mapOf("package_name" to packageName, "package_label" to appLabel),
                ),
                Target.Activity(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity",
                ),
            )
            Family.OPLUS -> listOf(
                Target.Activity("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity"),
                Target.Activity("com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity"),
                Target.Activity("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
                Target.Activity("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
            )
            Family.VIVO -> listOf(
                Target.Activity("com.iqoo.powersaving", "com.iqoo.powersaving.PowerSavingManagerActivity"),
                Target.Activity("com.vivo.abe", "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity"),
                Target.Activity("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
            )
            Family.HUAWEI -> listOf(
                Target.Activity("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                Target.Activity("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"),
            )
            Family.HONOR -> listOf(
                Target.Activity("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                Target.Activity("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            )
            Family.SAMSUNG -> emptyList()
            Family.MEIZU -> listOf(
                Target.Activity("com.meizu.safe", "com.meizu.safe.powerui.PowerAppPermissionActivity"),
            )
            null -> return listOf(standardSettings, appDetails)
        }
        return oemTargets + listOf(appDetails, standardSettings)
    }

    fun autoStartTargets(manufacturer: String, brand: String, packageName: String): List<Target> {
        val appDetails = Target.AppDetails(packageName)
        val oemTargets = when (family(brand) ?: family(manufacturer)) {
            Family.XIAOMI -> listOf(
                Target.Activity(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity",
                ),
            )
            Family.OPLUS -> listOf(
                Target.Activity("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
                Target.Activity("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            )
            Family.VIVO -> listOf(
                Target.Activity("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
                Target.Activity("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
            )
            Family.HUAWEI -> listOf(
                Target.Activity("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                Target.Activity("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"),
            )
            Family.HONOR -> listOf(
                Target.Activity("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                Target.Activity("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            )
            Family.MEIZU -> listOf(
                Target.Activity("com.meizu.safe", "com.meizu.safe.powerui.PowerAppPermissionActivity"),
            )
            Family.SAMSUNG, null -> emptyList()
        }
        return oemTargets + listOf(appDetails)
    }

    fun open(targets: List<Target>, launch: (Target) -> Unit): Boolean =
        targets.any { target -> runCatching { launch(target) }.isSuccess }
}
