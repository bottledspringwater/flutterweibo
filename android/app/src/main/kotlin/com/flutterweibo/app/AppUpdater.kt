package com.flutterweibo.app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

class AppUpdater(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "weibo/app_updater")

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getInstallInfo" -> result.success(mapOf(
                        "abis" to Build.SUPPORTED_ABIS.toList(),
                        "canInstallPackages" to canInstallPackages(),
                        "updatesDir" to updatesDir().absolutePath
                    ))
                    "canInstallPackages" -> result.success(canInstallPackages())
                    "openInstallPermissionSettings" -> result.success(openSettings())
                    "cleanupStaleApks" -> {
                        val clearAll = call.argument<Boolean>("clearAll") ?: false
                        val maxAge = call.argument<Number>("maxAgeMs")?.toLong() ?: 86_400_000L
                        val cutoff = System.currentTimeMillis() - maxAge.coerceAtLeast(0L)
                        result.success(updatesDir().listFiles()?.count {
                            it.isFile && (it.extension == "apk" || it.extension == "part") &&
                                (clearAll || it.lastModified() < cutoff) && it.delete()
                        } ?: 0)
                    }
                    "installApk" -> install(call.argument<String>("path"), result)
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("install_failed", e.message, null)
            }
        }
    }

    private fun updatesDir() = File(activity.cacheDir, "updates").apply { mkdirs() }

    private fun canInstallPackages() = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
        activity.packageManager.canRequestPackageInstalls()

    private fun openSettings(): Boolean {
        val uri = Uri.parse("package:${activity.packageName}")
        return listOf(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .any { action -> runCatching { activity.startActivity(Intent(action, uri)) }.isSuccess }
    }

    private fun install(path: String?, result: MethodChannel.Result) {
        val root = updatesDir().canonicalFile
        val file = path?.takeIf { it.isNotBlank() }?.let { File(it).canonicalFile }
        if (file == null || !file.path.startsWith(root.path + File.separator) ||
            !file.isFile || file.length() <= 0L) {
            return result.error("invalid_path", "APK path must reside inside cache/updates", null)
        }
        val pm = activity.packageManager
        val archiveInfo = if (Build.VERSION.SDK_INT >= 33) {
            pm.getPackageArchiveInfo(file.absolutePath, PackageManager.PackageInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(file.absolutePath, 0)
        }
        if (archiveInfo == null || archiveInfo.packageName != activity.packageName) {
            return result.error("invalid_apk", "Unexpected APK package", null)
        }
        if (!canInstallPackages()) return result.success("permission_required")
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.update_provider", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(intent)
        result.success("launched")
    }

    fun dispose() = channel.setMethodCallHandler(null)
}
