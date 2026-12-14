package com.flutterweibo.app

import android.app.Activity
import android.app.ActivityManager
import android.app.Application
import android.app.ApplicationExitInfo
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Collections
import java.util.IdentityHashMap
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.system.exitProcess

/** Local, best-effort diagnostics; native OS evidence remains distinct from suspected stalls. */
class NativeDiagnostics private constructor(private val application: Application) : Application.ActivityLifecycleCallbacks {
    private val main = Handler(Looper.getMainLooper())
    private val store = NativeIncidentStore(File(application.noBackupFilesDir, "native-diagnostics/events-v1.bin"))
    private val metadata = readMetadata()
    private val processToken = UUID.randomUUID().toString()
    private val state = NativeForegroundWatchdog()
    private val resumed = Collections.newSetFromMap(IdentityHashMap<Activity, Boolean>())
    private val worker = ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, ArrayBlockingQueue(4),
        { runnable -> Thread(runnable, "native-diagnostics-store").apply { isDaemon = true } })
    private val scheduler = ScheduledThreadPoolExecutor(1) { runnable ->
        Thread(runnable, "native-diagnostics-watchdog").apply { isDaemon = true }
    }.apply { removeOnCancelPolicy = true }
    private var watchdog: ScheduledFuture<*>? = null
    private var channel: MethodChannel? = null
    private val capabilities: List<String> = buildList {
        if (Build.VERSION.SDK_INT >= 30) add("androidExit")
        add("androidUncaught"); add("mainThreadWatchdog"); add("dartHeartbeat")
    }

    private fun start() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler(NativePreservingUncaughtHandler(
            capture = { _, error ->
                val now = System.currentTimeMillis()
                // No exception class/message, filename, thread name, cause, or raw stack text.
                val frames = NativeDiagnosticsRules.safeFrames(error.stackTrace)
                store.record(currentIncident(
                    NativeDiagnosticsRules.stableId("uncaught:$processToken"), now,
                    "crash", "androidUncaught", "uncaught", frames = frames,
                ), crash = true)
            },
            previous = previous,
            // Android's original handler normally never returns. Preserve default termination
            // if it is absent, throws, or unexpectedly returns.
            terminate = { Process.killProcess(Process.myPid()); exitProcess(10) },
        ))
        application.registerActivityLifecycleCallbacks(this)
        executeWorker {
            if (Build.VERSION.SDK_INT >= 30) {
                try {
                    application.getSystemService(ActivityManager::class.java)
                        ?.setProcessStateSummary(NativeDiagnosticsRules.processSummary(metadata))
                } catch (_: Throwable) { }
            }
            collectHistoricalExits()
            store.snapshot() // Validate/recover the bounded archive away from startup's main thread.
        }
    }

    fun register(messenger: BinaryMessenger) {
        // A recreated Activity/engine replaces the bridge; the Application collector stays alive.
        channel?.setMethodCallHandler(null)
        channel = MethodChannel(messenger, "weibo/native_diagnostics").also { bridge ->
            bridge.setMethodCallHandler { call, result ->
                when (call.method) {
                    "heartbeat" -> if (call.arguments != null) result.error("invalid_arguments", null, null) else {
                        state.heartbeat(SystemClock.uptimeMillis())
                        result.success(null)
                    }
                    "snapshot" -> if (call.arguments != null) result.error("invalid_arguments", null, null) else {
                        val accepted = executeWorker {
                            val values = try {
                                collectHistoricalExits()
                                store.snapshot().map { it.channelValue() }
                            } catch (_: Throwable) { emptyList() }
                            main.post { result.success(snapshotValue(values)) }
                        }
                        if (!accepted) result.success(snapshotValue(emptyList()))
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun snapshotValue(events: List<Map<String, Any>>): Map<String, Any> =
        mapOf("schema" to 1, "events" to events, "capabilities" to capabilities)

    private fun executeWorker(action: () -> Unit): Boolean = try {
        worker.execute { try { action() } catch (_: Throwable) { } }
        true
    } catch (_: Throwable) { false }

    private fun collectHistoricalExits() {
        if (Build.VERSION.SDK_INT < 30) return
        try {
            val manager = application.getSystemService(ActivityManager::class.java) ?: return
            val knownIds = store.snapshot().map { it.id }.toHashSet()
            val exits = manager.getHistoricalProcessExitReasons(application.packageName, 0, 32)
            for (exit in exits.take(32)) {
                val event = NativeDiagnosticsRules.historicalExit(exit.timestamp, exit.pid, exit.reason, exit.status,
                    exit.processStateSummary) ?: continue
                if (!knownIds.add(event.id)) continue
                val frames = if (exit.reason == ApplicationExitInfo.REASON_ANR) readAnrFrames(exit) else emptyList()
                store.record(event.copy(frames = frames))
            }
        } catch (_: Throwable) { }
    }

    @android.annotation.TargetApi(30)
    private fun readAnrFrames(exit: ApplicationExitInfo): List<String> = try {
        // A system ANR trace is optional. Read only a bounded prefix on the store worker,
        // and never persist its thread names, messages, paths, native text, or payloads.
        exit.traceInputStream?.use { input ->
            val bytes = ByteArray(32_768)
            var count = 0
            while (count < bytes.size) {
                val read = input.read(bytes, count, bytes.size - count)
                if (read <= 0) break
                count += read
            }
            NativeDiagnosticsRules.safeAnrFrames(bytes.copyOf(count))
        } ?: emptyList()
    } catch (_: Throwable) { emptyList() }

    private fun readMetadata(): NativeProcessMetadata = try {
        @Suppress("DEPRECATION")
        val info = application.packageManager.getPackageInfo(application.packageName, 0)
        val buildMode = when {
            application.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0 -> "debug"
            // Flutter profile and release are both non-debuggable. Do not infer release
            // without a reliable compile-time mode supplied by the build.
            else -> "unknown"
        }
        NativeProcessMetadata(
            NativeDiagnosticsRules.dottedVersion(info.versionName ?: "unknown"),
            NativeDiagnosticsRules.numericBuild(info.longVersionCode.toString()),
            NativeDiagnosticsRules.dottedVersion(Build.VERSION.RELEASE), buildMode,
        )
    } catch (_: Throwable) { NativeProcessMetadata() }

    private fun currentIncident(
        id: String, now: Long, kind: String, source: String, evidence: String,
        duration: Long? = null, frames: List<String> = emptyList(),
    ): NativeIncident = NativeIncident(
        id = id, atMs = now, kind = kind, source = source, evidence = evidence,
        version = metadata.version, build = metadata.build, osVersion = metadata.osVersion,
        buildMode = metadata.buildMode, versionSource = "process", durationMs = duration, frames = frames,
    )

    private fun foregroundChanged() {
        watchdog?.cancel(false)
        watchdog = null
        val foreground = resumed.isNotEmpty()
        state.setForeground(foreground, SystemClock.uptimeMillis())
        if (foreground) watchdog = scheduler.scheduleWithFixedDelay({ checkStalls() }, 1, 1, TimeUnit.SECONDS)
    }

    private fun checkStalls() {
        try {
            val now = SystemClock.uptimeMillis()
            val processInfo = ActivityManager.RunningAppProcessInfo()
            ActivityManager.getMyMemoryState(processInfo)
            if (processInfo.importance != ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND) {
                // Main-thread lifecycle delivery may itself be delayed by a stalled main queue.
                state.poll(now, debugger = false, processForeground = false)
                return
            }
            val debugger = Debug.isDebuggerConnected() || Debug.waitingForDebugger()
            val stalls = state.poll(now, debugger)
            if (!debugger) state.beginMainProbe(now)?.let { token ->
                main.post { state.acknowledgeMain(token) }
            }
            for (stall in stalls) {
                val frames = if (stall.kind == "mainThreadStall") NativeDiagnosticsRules.safeFrames(Looper.getMainLooper().thread.stackTrace) else emptyList()
                val event = currentIncident(UUID.randomUUID().toString(), System.currentTimeMillis(),
                    stall.kind, "watchdog", "suspected", stall.durationMs, frames)
                executeWorker { store.record(event) }
            }
        } catch (_: Throwable) { }
    }

    override fun onActivityResumed(activity: Activity) {
        if (resumed.add(activity) && resumed.size == 1) foregroundChanged()
    }
    override fun onActivityPaused(activity: Activity) {
        if (resumed.remove(activity) && resumed.isEmpty()) foregroundChanged()
    }
    override fun onActivityDestroyed(activity: Activity) {
        if (resumed.remove(activity) && resumed.isEmpty()) foregroundChanged()
    }
    override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit

    companion object {
        @Volatile private var instance: NativeDiagnostics? = null
        @Synchronized fun install(application: Application): NativeDiagnostics? {
            instance?.let { return it }
            // Services/plugins may use their own process. Only the main app owns this archive.
            return try {
                if (Application.getProcessName() != application.packageName) null
                else NativeDiagnostics(application).also { instance = it; it.start() }
            } catch (_: Throwable) { null }
        }
        fun register(application: Application, messenger: BinaryMessenger) {
            try { (instance ?: install(application))?.register(messenger) } catch (_: Throwable) { }
        }
    }
}
