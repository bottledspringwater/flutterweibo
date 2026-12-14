import Foundation

// Run: swiftc -module-cache-path /tmp/weibo-swift-module-cache ios/Runner/NativeDiagnosticsCore.swift ios/NativeDiagnosticsTests/main.swift -o /tmp/weibo-ios-native-tests && /tmp/weibo-ios-native-tests
let now: Int64 = 1_800_000_000_000
var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ name: String) {
  if !condition() { failures += 1; print("FAIL: \(name)") }
}
func event(_ id: String = "a1", at: Int64 = now) -> [String: Any] {
  ["id": id, "atMs": at, "kind": "crash", "source": "metricKit", "platform": "ios", "evidence": "system", "timeBasis": "windowEnd", "windowStartMs": at - 10_000]
}
let uuid = "550E8400-E29B-41D4-A716-446655440000"
var dirty = event()
dirty["frames"] = ["image:\(uuid):40", "/Users/name/private.jpg", "https://secret", "image:bad:1"]
dirty["message"] = "cookie=secret"
dirty["version"] = "1.4.2"
dirty["build"] = "84"
let cleaned = NativeDiagnosticCodec.validate(dirty, nowMs: now)
check((cleaned?["frames"] as? [String]) == ["image:\(uuid):40"], "restore keeps only safe UUID offsets")
check(cleaned?["message"] == nil, "restore discards unknown sensitive fields")
check((cleaned?["version"] as? String) == "1.4.2", "restore retains historical diagnostic version")
var malformed = event(); malformed["atMs"] = true
check(NativeDiagnosticCodec.validate(malformed, nowMs: now) == nil, "boolean is not an incident timestamp")
malformed = event(); malformed["source"] = "watchdog"
check(NativeDiagnosticCodec.validate(malformed, nowMs: now) == nil, "suspected watchdog cannot become confirmed system evidence")
check(NativeDiagnosticCodec.validate(event(at: now - 31 * 86_400_000), nowMs: now) == nil, "expired incident is discarded")
let stack: [String: Any] = ["callStacks": [["threadAttributed": true, "callStackRootFrames": [["binaryUUID": uuid, "binaryName": "/private/path", "offsetIntoBinaryTextSegment": 40, "address": 1234, "subFrames": [["binaryUUID": uuid, "offsetIntoBinaryTextSegment": 81]]]]]]]
let stackData = try JSONSerialization.data(withJSONObject: stack)
let mapped = NativeMetricMapper.event(kind: "crash", windowStartMs: now - 10_000, windowEndMs: now, applicationVersion: nil, build: "73", osVersion: "18.2", framesJSON: stackData, durationMs: nil, signal: 11, exceptionCode: 2, index: 0)
check((mapped?["version"] as? String) == "unknown", "missing old marketing version never borrows installed version")
check((mapped?["build"] as? String) == "73", "MetricKit uses original diagnostic build")
check((mapped?["versionSource"] as? String) == "diagnostic", "MetricKit metadata has diagnostic provenance")
check((mapped?["timeBasis"] as? String) == "windowEnd", "MetricKit timestamp is explicitly the report window end")
check((mapped?["frames"] as? [String]) == ["image:\(uuid):40", "image:\(uuid):81"], "MetricKit frame tree strips paths and addresses")
let mappedAgain = NativeMetricMapper.event(kind: "crash", windowStartMs: now - 10_000, windowEndMs: now, applicationVersion: nil, build: "73", osVersion: "18.2", framesJSON: stackData, durationMs: nil, signal: 11, exceptionCode: 2, index: 0)
check((mapped?["id"] as? String) == (mappedAgain?["id"] as? String), "redelivered payload has stable ID")
let historical = NativeMetricMapper.event(kind: "mainThreadStall", windowStartMs: now - 20_000, windowEndMs: now, applicationVersion: "2.3.1", build: "42", osVersion: "17.6", framesJSON: stackData, durationMs: 5_432, signal: nil, exceptionCode: nil, index: 0)
check((historical?["version"] as? String) == "2.3.1", "MetricKit uses original marketing version when provided")
check((historical?["evidence"] as? String) == "system", "MetricKit hang remains confirmed OS evidence")
check((historical?["durationMs"] as? Int64) == 5_432, "hang duration survives normalization")
var unsafe = event()
unsafe["version"] = "URL:https://secret"; unsafe["build"] = "release-token"
unsafe["durationMs"] = 86_400_001; unsafe["signal"] = true
let sanitized = NativeDiagnosticCodec.validate(unsafe, nowMs: now)
check(sanitized?["version"] as? String == "unknown" && sanitized?["build"] as? String == "unknown", "metadata cannot smuggle arbitrary strings")
check(sanitized?["durationMs"] == nil && sanitized?["signal"] == nil, "out-of-range and boolean numeric metadata is omitted")
unsafe["frames"] = Array(repeating: "image:\(uuid):40", count: 25)
check((NativeDiagnosticCodec.validate(unsafe, nowMs: now)?["frames"] as? [String])?.count == 16, "each incident retains at most sixteen safe frames")
check(NativeDiagnosticCodec.version("1.2.3.4.5") == "unknown", "version normalization matches shared four-component schema")
check(NativeDiagnosticCodec.version("1234567890123", build: true) == "unknown", "build normalization matches shared twelve-digit schema")
check(NativeDiagnosticCodec.version("12345678901.2") == "unknown", "version component is bounded to ten digits")
let directory = FileManager.default.temporaryDirectory.appendingPathComponent("weibo-native-fixtures-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: directory) }
let file = directory.appendingPathComponent("events.json")
let store = NativeDiagnosticStore(fileURL: file)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
try JSONSerialization.data(withJSONObject: ["schema": 2, "events": [event()]]).write(to: file)
check(store.load(nowMs: now).isEmpty, "unknown archive schemas are rejected")
try Data("broken cache".utf8).write(to: file)
check(store.load(nowMs: now).isEmpty, "corrupt cache cannot block collection")
var many = (0..<40).map { event(String($0, radix: 16), at: now - Int64($0)) }
many.append(event("a1", at: now - 31 * 86_400_000)); many.append(event("0"))
let stored = store.save(many, nowMs: now)
check(stored.count == 32, "storage evicts old incidents and deduplicates")
check((stored.first?["id"] as? String) == "0", "storage retains newest incident first")
check(store.load(nowMs: now).count == 32, "stored bounded evidence survives a relaunch")
#if os(iOS)
check((try? directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true, "native and merged diagnostic directory is excluded from backup")
#endif
check(((try? Data(contentsOf: file).count) ?? Int.max) <= 131_072, "archive remains below byte budget")
try Data(repeating: 65, count: 131_073).write(to: file)
check(store.load(nowMs: now).isEmpty, "oversized cache is rejected before decoding")
var watchdog = NativeStallState()
watchdog.setForeground(true, uptime: 100)
watchdog.beginMainProbe(uptime: 100)
watchdog.heartbeat(uptime: 100)
for time in 101...104 { _ = watchdog.tick(uptime: Double(time), debuggerAttached: false) }
check(watchdog.tick(uptime: 104.9, debuggerAttached: false).isEmpty, "stall threshold is at least five seconds")
let stalls = watchdog.tick(uptime: 105, debuggerAttached: false)
check(stalls.map { $0.kind }.sorted() == ["dartStall", "mainThreadStall"], "foreground native and Dart stalls are suspected after threshold")
check(watchdog.tick(uptime: 106, debuggerAttached: false).isEmpty, "one record per ongoing stall")
watchdog.setForeground(false, uptime: 106)
check(watchdog.tick(uptime: 500, debuggerAttached: false).isEmpty, "backgrounding cancels pending evidence")
watchdog.setForeground(true, uptime: 600)
check(watchdog.tick(uptime: 601, debuggerAttached: false).isEmpty, "foreground resumes with fresh clocks")
check(watchdog.tick(uptime: 700, debuggerAttached: true).isEmpty, "known debugger pause never produces evidence")
watchdog.mainAcknowledged(uptime: 700); watchdog.heartbeat(uptime: 700)
watchdog.beginMainProbe(uptime: 700)
for time in 701...704 { _ = watchdog.tick(uptime: Double(time), debuggerAttached: false) }
check(watchdog.tick(uptime: 705, debuggerAttached: false).count == 2, "recovery re-arms each stall detector")
watchdog.mainAcknowledged(uptime: 705); watchdog.heartbeat(uptime: 705)
check(watchdog.tick(uptime: 800, debuggerAttached: false).isEmpty, "whole-process scheduling pause resets clocks without evidence")
var delayedProbe = NativeStallState()
delayedProbe.setForeground(true, uptime: 100)
delayedProbe.mainAcknowledged(uptime: 100)
delayedProbe.beginMainProbe(uptime: 101)
for time in 102...105 {
  check(delayedProbe.tick(uptime: Double(time), debuggerAttached: false).isEmpty,
    "main stall waits five full seconds after the pending probe, not the prior acknowledgement")
}
check(delayedProbe.tick(uptime: 106, debuggerAttached: false).map { $0.kind } == ["mainThreadStall"],
  "main stall starts at the unacknowledged probe timestamp")
if failures > 0 { print("\(failures) fixture failures"); exit(1) }
print("iOS native diagnostics fixtures passed")
