package com.flutterweibo.app

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/** Only fixed diagnostic types and validated code locations cross the channel. */
data class NativeIncident(
    val id: String, val atMs: Long, val kind: String, val source: String, val evidence: String,
    val platform: String = "android", val version: String = "unknown", val build: String = "unknown",
    val osVersion: String = "unknown", val buildMode: String = "unknown", val versionSource: String = "unknown",
    val timeBasis: String = "exact", val durationMs: Long? = null, val reason: Int? = null,
    val signal: Int? = null, val frames: List<String> = emptyList(),
) {
    fun channelValue(): Map<String, Any> = buildMap {
        put("id", id); put("atMs", atMs); put("kind", kind); put("source", source)
        put("platform", platform); put("evidence", evidence); put("version", version)
        put("build", build); put("osVersion", osVersion); put("buildMode", buildMode)
        put("versionSource", versionSource); put("timeBasis", timeBasis)
        durationMs?.let { put("durationMs", it) }
        reason?.let { put("reason", it) }; signal?.let { put("signal", it) }
        if (frames.isNotEmpty()) put("frames", frames)
    }
}

data class NativeProcessMetadata(
    val version: String = "unknown", val build: String = "unknown",
    val osVersion: String = "unknown", val buildMode: String = "unknown",
)
data class NativeStall(val kind: String, val durationMs: Long)

object NativeDiagnosticsRules {
    const val RETENTION_MS = 30L * 86_400_000
    const val MAX_BYTES = 128 * 1024
    private val idPattern = Regex("[a-fA-F0-9-]{1,80}")
    private val dotted = Regex("[0-9]{1,10}(\\.[0-9]{1,10}){0,3}")
    private val number = Regex("[0-9]{1,12}")
    private const val CLASS_SYMBOL = "[A-Za-z_$][A-Za-z0-9_$]*(?:\\.[A-Za-z_$][A-Za-z0-9_$]*)+"
    private const val METHOD_SYMBOL = "(?:[A-Za-z_$][A-Za-z0-9_$]*|<init>|<clinit>)"
    private val classPattern = Regex(CLASS_SYMBOL)
    private val methodPattern = Regex(METHOD_SYMBOL)
    private val framePattern = Regex("java:$CLASS_SYMBOL\\.$METHOD_SYMBOL:[0-9]{1,10}")

    fun dottedVersion(value: String): String = if (value.length <= 32 && dotted.matches(value)) value else "unknown"
    fun numericBuild(value: String): String = if (number.matches(value)) value else "unknown"
    fun mode(value: String): String = if (value in setOf("debug", "profile", "release")) value else "unknown"

    fun safeFrames(frames: Array<StackTraceElement>): List<String> = frames.asSequence().mapNotNull { frame ->
        if (!classPattern.matches(frame.className) || !methodPattern.matches(frame.methodName)) null
        else "java:${frame.className}.${frame.methodName}:${frame.lineNumber.coerceAtLeast(0)}"
            .takeIf { it.length <= 220 }
    }.take(16).toList()

    fun normalize(event: NativeIncident, now: Long): NativeIncident? {
        if (!idPattern.matches(event.id) || event.atMs <= 0 || event.atMs < now - RETENTION_MS || event.atMs > now + 300_000) return null
        val validType = when (event.source) {
            "androidExit" -> event.kind in setOf("crash", "anr") && event.evidence == "system"
            "androidUncaught" -> event.kind == "crash" && event.evidence == "uncaught"
            "watchdog" -> event.kind in setOf("mainThreadStall", "dartStall") && event.evidence == "suspected"
            else -> false
        }
        if (!validType || event.platform != "android" || event.timeBasis != "exact") return null
        return event.copy(
            version = dottedVersion(event.version), build = numericBuild(event.build),
            osVersion = dottedVersion(event.osVersion), buildMode = mode(event.buildMode),
            versionSource = event.versionSource.takeIf { it in setOf("process", "diagnostic") } ?: "unknown",
            durationMs = event.durationMs?.takeIf { it in 0L..86_400_000L },
            reason = event.reason?.takeIf { it in 0..65_535 }, signal = event.signal?.takeIf { it in 0..255 },
            frames = event.frames.asSequence().filter { it.length <= 220 && framePattern.matches(it) }.take(16).toList(),
        )
    }

    // ActivityManager limits the entire process-state summary to 128 bytes.
    // No identity, process name, or runtime payload is included.
    fun processSummary(metadata: NativeProcessMetadata): ByteArray {
        val clean = listOf("WND1", dottedVersion(metadata.version), numericBuild(metadata.build), dottedVersion(metadata.osVersion), mode(metadata.buildMode))
        val bytes = clean.joinToString("|").toByteArray(Charsets.US_ASCII)
        return if (bytes.size <= 128) bytes else "WND1|unknown|unknown|unknown|unknown".toByteArray(Charsets.US_ASCII)
    }

    fun metadataFromSummary(summary: ByteArray?): NativeProcessMetadata {
        if (summary == null || summary.size > 128) return NativeProcessMetadata()
        val parts = summary.toString(Charsets.US_ASCII).split('|')
        if (parts.size != 5 || parts[0] != "WND1") return NativeProcessMetadata()
        return NativeProcessMetadata(dottedVersion(parts[1]), numericBuild(parts[2]), dottedVersion(parts[3]), mode(parts[4]))
    }

    fun safeAnrFrames(trace: ByteArray): List<String> {
        if (trace.size > 32_768) return emptyList()
        val header = Regex("^\"main\"\\s+.*\\btid=1\\b.*$")
        val javaFrame = Regex("^\\s+at\\s+($CLASS_SYMBOL)\\.($METHOD_SYMBOL)\\s*\\(([^)]{0,220})\\)\\s*$")
        val frames = mutableListOf<StackTraceElement>()
        var inMain = false
        for (line in trace.toString(Charsets.UTF_8).lineSequence().take(2048)) {
            if (!inMain) { if (header.matches(line)) inMain = true; continue }
            if (line.startsWith('"')) break
            val match = javaFrame.matchEntire(line) ?: continue
            val location = match.groupValues[3]
            val lineNumber = if (location == "Native method" || location == "Unknown Source") 0
                else location.substringAfterLast(':', "").toIntOrNull()?.takeIf { it >= 0 } ?: continue
            frames.add(StackTraceElement(match.groupValues[1], match.groupValues[2], null, lineNumber))
            if (frames.size == 16) break
        }
        return safeFrames(frames.toTypedArray())
    }

    fun historicalExit(atMs: Long, pid: Int, reason: Int, status: Int, summary: ByteArray?): NativeIncident? {
        // Public ApplicationExitInfo reason codes, available on API 30+.
        val kind = when (reason) { 4, 5 -> "crash"; 6 -> "anr"; else -> return null }
        val metadata = metadataFromSummary(summary)
        return NativeIncident(
            id = stableId("exit:$atMs:$pid:$reason:$status"), atMs = atMs,
            kind = kind, source = "androidExit", evidence = "system",
            version = metadata.version, build = metadata.build, osVersion = metadata.osVersion,
            buildMode = metadata.buildMode,
            versionSource = if (metadata.version != "unknown" || metadata.build != "unknown") "process" else "unknown",
            reason = reason, signal = status.takeIf { reason == 5 && it in 1..255 },
        )
    }

    fun stableId(value: String): String = MessageDigest.getInstance("SHA-256")
        .digest(value.toByteArray(Charsets.US_ASCII)).take(20).joinToString("") { "%02x".format(it) }
}

/** Small private binary archive; no raw platform JSON, stack dump, or throwable text is stored. */
class NativeIncidentStore(private val file: File, private val clock: () -> Long = System::currentTimeMillis) {
    private val lock = ReentrantLock()
    private var loaded = false
    private var events = emptyList<NativeIncident>()

    fun record(event: NativeIncident, crash: Boolean = false) {
        // A dying thread must never wait indefinitely for an export/watchdog writer.
        val acquired = if (crash) lock.tryLock(20, TimeUnit.MILLISECONDS) else { lock.lock(); true }
        if (!acquired) return
        try {
            restore()
            val now = clock()
            val clean = NativeDiagnosticsRules.normalize(event, now) ?: return
            val retained = bounded(listOf(clean) + events, now)
            if (retained != events) { events = retained; rewrite() }
        } catch (_: Throwable) {
            // Diagnostics must not replace the original failure or prevent startup.
        } finally { lock.unlock() }
    }

    fun snapshot(): List<NativeIncident> = lock.withLock {
        try {
            restore()
            val retained = bounded(events, clock())
            if (retained != events) { events = retained; rewrite() }
            events.toList()
        } catch (_: Throwable) { emptyList() }
    }

    private fun bounded(candidates: List<NativeIncident>, now: Long): List<NativeIncident> {
        val retained = candidates.mapNotNull { NativeDiagnosticsRules.normalize(it, now) }
            .distinctBy { it.id }.sortedByDescending { it.atMs }.take(32).toMutableList()
        while (retained.isNotEmpty() && encode(retained).size > NativeDiagnosticsRules.MAX_BYTES) retained.removeAt(retained.lastIndex)
        return retained
    }

    private fun restore() {
        if (loaded) return
        loaded = true
        var needsRewrite = false
        events = try {
            if (!file.isFile) emptyList()
            else if (file.length() > NativeDiagnosticsRules.MAX_BYTES) { needsRewrite = true; emptyList() }
            else {
                val bytes = file.inputStream().use { input ->
                    val buffer = ByteArray(NativeDiagnosticsRules.MAX_BYTES + 1)
                    var size = 0
                    while (size < buffer.size) {
                        val read = input.read(buffer, size, buffer.size - size)
                        if (read <= 0) break
                        size += read
                    }
                    require(size <= NativeDiagnosticsRules.MAX_BYTES)
                    buffer.copyOf(size)
                }
                val decoded = decode(bytes)
                val retained = bounded(decoded, clock())
                needsRewrite = retained != decoded
                retained
            }
        } catch (_: Throwable) { needsRewrite = true; emptyList() }
        if (needsRewrite) try { rewrite() } catch (_: Throwable) { }
    }

    private fun rewrite() {
        val bytes = encode(events)
        require(bytes.size <= NativeDiagnosticsRules.MAX_BYTES)
        file.parentFile?.mkdirs()
        val temporary = File(file.parentFile, "${file.name}.tmp")
        try {
            FileOutputStream(temporary).use { it.write(bytes); it.flush() }
            // Both files live in the same noBackup directory/filesystem.
            Files.move(temporary.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } finally { temporary.delete() }
    }

    private fun encode(values: List<NativeIncident>): ByteArray {
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use { output ->
            output.writeInt(0x574e4431) // WND1
            output.writeInt(values.size)
            for (value in values) {
                output.writeUTF(value.id); output.writeLong(value.atMs)
                listOf(value.kind, value.source, value.evidence, value.platform, value.version, value.build,
                    value.osVersion, value.buildMode, value.versionSource, value.timeBasis).forEach(output::writeUTF)
                output.writeLong(value.durationMs ?: -1); output.writeInt(value.reason ?: -1); output.writeInt(value.signal ?: -1)
                output.writeInt(value.frames.size); value.frames.forEach(output::writeUTF)
            }
        }
        return bytes.toByteArray()
    }

    private fun decode(bytes: ByteArray): List<NativeIncident> = DataInputStream(ByteArrayInputStream(bytes)).use { input ->
        require(input.readInt() == 0x574e4431)
        val count = input.readInt(); require(count in 0..32)
        val decoded = List(count) {
            val id = input.readUTF(); val atMs = input.readLong()
            val kind = input.readUTF(); val source = input.readUTF(); val evidence = input.readUTF(); val platform = input.readUTF()
            val version = input.readUTF(); val build = input.readUTF(); val osVersion = input.readUTF(); val buildMode = input.readUTF()
            val versionSource = input.readUTF(); val timeBasis = input.readUTF()
            val duration = input.readLong(); val reason = input.readInt(); val signal = input.readInt()
            val frames = input.readInt(); require(frames in 0..16)
            NativeIncident(id, atMs, kind, source, evidence, platform, version, build, osVersion, buildMode,
                versionSource, timeBasis, duration.takeIf { it >= 0 }, reason.takeIf { it >= 0 }, signal.takeIf { it >= 0 },
                List(frames) { input.readUTF() })
        }
        require(input.available() == 0)
        decoded
    }
}

/** Uses monotonic foreground time; stale main-queue acknowledgements cannot reset a new session. */
class NativeForegroundWatchdog {
    private var foreground = false
    private var generation = 0L
    private var mainProbe: Pair<Long, Long>? = null
    private var mainReported = false
    private var dartAt: Long? = null
    private var dartReported = false
    private var lastPollAt: Long? = null

    @Synchronized fun setForeground(active: Boolean, now: Long) {
        foreground = active
        reset()
        lastPollAt = now
    }
    private fun reset() {
        generation++; mainProbe = null; mainReported = false; dartAt = null; dartReported = false
    }
    @Synchronized fun beginMainProbe(now: Long): Long? {
        if (!foreground || mainProbe != null) return null
        val token = ++generation
        mainProbe = token to now
        return token
    }
    @Synchronized fun acknowledgeMain(token: Long) {
        if (mainProbe?.first == token) { mainProbe = null; mainReported = false }
    }
    @Synchronized fun heartbeat(now: Long) {
        if (foreground) { dartAt = now; dartReported = false }
    }
    @Synchronized fun poll(now: Long, debugger: Boolean, processForeground: Boolean = true): List<NativeStall> {
        if (!foreground) return emptyList()
        val schedulingGap = lastPollAt?.let { now < it || now - it > 2500 } ?: false
        lastPollAt = now
        if (debugger || !processForeground || schedulingGap) { reset(); return emptyList() }
        val stalls = mutableListOf<NativeStall>()
        mainProbe?.second?.let { started ->
            if (!mainReported && now - started >= 5000) {
                mainReported = true
                stalls.add(NativeStall("mainThreadStall", (now - started).coerceAtMost(86_400_000)))
            }
        }
        dartAt?.let { started ->
            if (!dartReported && now - started >= 5000) {
                dartReported = true
                stalls.add(NativeStall("dartStall", (now - started).coerceAtMost(86_400_000)))
            }
        }
        return stalls
    }
}

class NativePreservingUncaughtHandler(
    private val capture: (Thread, Throwable) -> Unit,
    private val previous: Thread.UncaughtExceptionHandler?,
    private val terminate: () -> Unit,
) : Thread.UncaughtExceptionHandler {
    private val capturing = AtomicBoolean(false)
    override fun uncaughtException(thread: Thread, error: Throwable) {
        try {
            if (capturing.compareAndSet(false, true)) try { capture(thread, error) } catch (_: Throwable) { }
        } finally {
            try { previous?.uncaughtException(thread, error) } catch (_: Throwable) { }
            finally { terminate() }
        }
    }
}
