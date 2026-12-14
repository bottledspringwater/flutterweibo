package com.flutterweibo.app

import java.io.File
import java.nio.file.Files

private const val NOW = 1_800_000_000_000L
private fun incident(index: Int = 1, at: Long = NOW) = NativeIncident(
    id = index.toString(16).padStart(32, '0'), atMs = at,
    kind = "crash", source = "androidUncaught", evidence = "uncaught",
)
private fun checkEqual(expected: Any?, actual: Any?) {
    check(expected == actual) { "Expected <$expected>, got <$actual>" }
}

fun main() {
    val tests = linkedMapOf<String, () -> Unit>(
        "safe frames exclude messages paths and malformed symbols" to {
            checkEqual(listOf("java:com.example.Work.run:42"), NativeDiagnosticsRules.safeFrames(arrayOf(
                StackTraceElement("com.example.Work", "run", "/secret/token.txt", 42),
                StackTraceElement("https://secret.example", "run", "secret", 2),
                StackTraceElement("com.example.Work", "get /cookie", "secret", 2),
            )))
        },
        "safe frames bound count length and unknown lines" to {
            val frames = NativeDiagnosticsRules.safeFrames(Array(25) {
                StackTraceElement("a.B", "run", "cookie", -1)
            })
            checkEqual(16, frames.size)
            checkEqual("java:a.B.run:0", frames.first())
        },
        "store retains newest 32 unique incidents and expires old evidence" to {
            val directory = Files.createTempDirectory("native-diag-test").toFile()
            try {
                val store = NativeIncidentStore(File(directory, "events")) { NOW }
                (1..40).forEach { store.record(incident(it, NOW - 40L + it)) }
                store.record(incident(40, NOW))
                store.record(incident(99, NOW - 31L * 86_400_000))
                checkEqual(32, store.snapshot().size)
                checkEqual(9.toString(16).padStart(32, '0'), store.snapshot().last().id)
                checkEqual(40.toString(16).padStart(32, '0'), store.snapshot().first().id)
                val reopened = NativeIncidentStore(File(directory, "events")) { NOW }
                checkEqual(store.snapshot(), reopened.snapshot())
                check(File(directory, "events").length() <= 131072)
            } finally { directory.deleteRecursively() }
        },
        "invalid events and corrupt oversized stores recover without leaking content" to {
            val directory = Files.createTempDirectory("native-diag-test").toFile()
            try {
                val file = File(directory, "events")
                file.writeBytes(ByteArray(131073) { 65 })
                val store = NativeIncidentStore(file) { NOW }
                checkEqual(emptyList<NativeIncident>(), store.snapshot())
                check(file.length() <= 131072) { "Malformed archive must be replaced with a capped archive" }
                store.record(incident().copy(id = "https://secret"))
                store.record(incident().copy(kind = "anr", evidence = "suspected"))
                checkEqual(emptyList<NativeIncident>(), store.snapshot())
                store.record(incident().copy(version = "cookie", frames = listOf("https://secret", "java:a.B.run:3")))
                val saved = NativeIncidentStore(file) { NOW }.snapshot().single()
                checkEqual("unknown", saved.version)
                checkEqual(listOf("java:a.B.run:3"), saved.frames)
                check(!String(file.readBytes(), Charsets.ISO_8859_1).contains("secret"))
                file.writeBytes(byteArrayOf(0, 1, 2))
                checkEqual(emptyList<NativeIncident>(), NativeIncidentStore(file) { NOW }.snapshot())
            } finally { directory.deleteRecursively() }
        },
        "historical process summary preserves original build or remains unknown" to {
            val original = NativeProcessMetadata("1.2.3", "17", "15", "release")
            val summary = NativeDiagnosticsRules.processSummary(original)
            check(summary.size <= 128)
            checkEqual(original, NativeDiagnosticsRules.metadataFromSummary(summary))
            checkEqual(NativeProcessMetadata(), NativeDiagnosticsRules.metadataFromSummary(null))
            checkEqual(NativeProcessMetadata(), NativeDiagnosticsRules.metadataFromSummary("cookie=value".toByteArray()))
            checkEqual(NativeProcessMetadata(), NativeDiagnosticsRules.metadataFromSummary(ByteArray(129)))
            checkEqual(NativeDiagnosticsRules.stableId("exit:100:20:4"), NativeDiagnosticsRules.stableId("exit:100:20:4"))
            check(NativeDiagnosticsRules.stableId("exit:100:20:4") != NativeDiagnosticsRules.stableId("exit:101:20:4"))
        },
        "OS exit mapper accepts only confirmed crash and ANR with historical metadata" to {
            val summary = NativeDiagnosticsRules.processSummary(NativeProcessMetadata("1.0.0", "7", "14", "release"))
            val crash = NativeDiagnosticsRules.historicalExit(NOW, 20, 5, 11, summary)!!
            checkEqual("crash", crash.kind)
            checkEqual("androidExit", crash.source)
            checkEqual("system", crash.evidence)
            checkEqual("1.0.0", crash.version)
            checkEqual("7", crash.build)
            checkEqual("process", crash.versionSource)
            checkEqual(11, crash.signal)
            checkEqual(crash, NativeDiagnosticsRules.historicalExit(NOW, 20, 5, 11, summary))
            checkEqual("anr", NativeDiagnosticsRules.historicalExit(NOW, 20, 6, 0, null)!!.kind)
            checkEqual("unknown", NativeDiagnosticsRules.historicalExit(NOW, 20, 4, 0, null)!!.version)
            checkEqual(null, NativeDiagnosticsRules.historicalExit(NOW, 20, 10, 0, summary))
            checkEqual(null, NativeDiagnosticsRules.historicalExit(NOW, 20, 3, 0, summary))
        },
        "watchdogs wait five seconds report once and reset after background" to {
            val state = NativeForegroundWatchdog()
            state.setForeground(true, 0)
            val probe = state.beginMainProbe(0)!!
            state.heartbeat(0)
            (1000L..4000L step 1000).forEach { state.poll(it, false) }
            checkEqual(emptyList<NativeStall>(), state.poll(4999, false))
            checkEqual(listOf(NativeStall("mainThreadStall", 5000), NativeStall("dartStall", 5000)), state.poll(5000, false))
            (6000L..8000L step 1000).forEach { state.poll(it, false) }
            checkEqual(emptyList<NativeStall>(), state.poll(9000, false))
            state.setForeground(false, 9000)
            checkEqual(emptyList<NativeStall>(), state.poll(99_000, false))
            state.setForeground(true, 100_000)
            val next = state.beginMainProbe(100_000)!!
            state.acknowledgeMain(probe)
            (101_000L..104_000L step 1000).forEach { state.poll(it, false) }
            checkEqual(listOf(NativeStall("mainThreadStall", 5000)), state.poll(105_000, false))
            state.acknowledgeMain(next)
            checkEqual(emptyList<NativeStall>(), state.poll(200_000, false))
        },
        "debugger excludes pending pauses and Dart watchdog arms only after a heartbeat" to {
            val state = NativeForegroundWatchdog()
            state.setForeground(true, 0)
            val staleProbe = state.beginMainProbe(0)!!
            state.heartbeat(0)
            checkEqual(emptyList<NativeStall>(), state.poll(10_000, true))
            val next = state.beginMainProbe(11_000)!!
            state.acknowledgeMain(staleProbe)
            (12_000L..15_000L step 1000).forEach { state.poll(it, false) }
            checkEqual(emptyList<NativeStall>(), state.poll(15_999, false))
            checkEqual(listOf(NativeStall("mainThreadStall", 5000)), state.poll(16_000, false))
            state.acknowledgeMain(next)
        },
        "OS background sampling clears pending work without disabling the next foreground probe" to {
            val state = NativeForegroundWatchdog()
            state.setForeground(true, 0)
            val old = state.beginMainProbe(0)!!
            state.heartbeat(0)
            checkEqual(emptyList<NativeStall>(), state.poll(10_000, false, false))
            state.beginMainProbe(11_000)
            state.acknowledgeMain(old)
            (12_000L..15_000L step 1000).forEach { state.poll(it, false) }
            checkEqual(listOf(NativeStall("mainThreadStall", 5000)), state.poll(16_000, false, true))
        },
        "whole-process scheduling gaps do not become suspected stalls" to {
            val state = NativeForegroundWatchdog()
            state.setForeground(true, 0)
            val old = state.beginMainProbe(0)!!
            state.heartbeat(0)
            state.poll(1000, false)
            checkEqual(emptyList<NativeStall>(), state.poll(7000, false))
            state.beginMainProbe(7000)
            state.heartbeat(7000)
            state.acknowledgeMain(old)
            (8000L..11_000L step 1000).forEach { state.poll(it, false) }
            checkEqual(listOf(NativeStall("mainThreadStall", 5000), NativeStall("dartStall", 5000)), state.poll(12_000, false))
        },
        "metadata bounds match the shared channel contract" to {
            checkEqual("unknown", NativeDiagnosticsRules.dottedVersion("1.2.3.4.5"))
            checkEqual("1.2.3.4", NativeDiagnosticsRules.dottedVersion("1.2.3.4"))
            checkEqual("unknown", NativeDiagnosticsRules.numericBuild("1234567890123"))
            checkEqual("123456789012", NativeDiagnosticsRules.numericBuild("123456789012"))
        },
        "ANR parser exports only safe main frames and obeys byte and frame bounds" to {
            val trace = """
                Exception: secret cookie and https://example.invalid/private
                "worker /private/user" prio=5 tid=2 Runnable
                  at com.other.Work.run(Other.java:91)
                "main" prio=5 tid=1 Blocked
                  | group="main" sysTid=123
                  at com.example.Work.waitForData(/private/User.java:42)
                  at android.os.Looper.loop(Native method)
                  at https://secret.example.run(Data.java:7)
                  - locked <0x123> (a secret)
                "another secret" prio=5 tid=3 Runnable
                  at com.other.Work.run(Other.java:99)
            """.trimIndent()
            checkEqual(listOf("java:com.example.Work.waitForData:42", "java:android.os.Looper.loop:0"),
                NativeDiagnosticsRules.safeAnrFrames(trace.toByteArray()))
            checkEqual(emptyList<String>(), NativeDiagnosticsRules.safeAnrFrames("at com.example.Work.run(Data.java:2)".toByteArray()))
            checkEqual(emptyList<String>(), NativeDiagnosticsRules.safeAnrFrames(ByteArray(32_769) { 65 }))
            val many = "\"main\" tid=1 Runnable\n" + List(30) { "  at com.example.Work.run(Data.java:2)" }.joinToString("\n")
            checkEqual(16, NativeDiagnosticsRules.safeAnrFrames(many.toByteArray()).size)
        },
        "uncaught capture failures preserve previous handler and termination" to {
            val operations = mutableListOf<String>()
            val handler = NativePreservingUncaughtHandler(
                capture = { _, _ -> operations.add("capture"); error("private message") },
                previous = Thread.UncaughtExceptionHandler { _, _ -> operations.add("previous"); error("previous failed") },
                terminate = { operations.add("terminate") },
            )
            handler.uncaughtException(Thread.currentThread(), IllegalStateException("secret"))
            checkEqual(listOf("capture", "previous", "terminate"), operations)
        },
    )
    var failures = 0
    for ((name, test) in tests) {
        try { test(); println("PASS $name") }
        catch (error: Throwable) { failures++; println("FAIL $name: ${error.message}") }
    }
    check(failures == 0) { "$failures native diagnostics tests failed" }
}
