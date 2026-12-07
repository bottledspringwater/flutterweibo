import Foundation
import CoreFoundation

// Foundation-only boundaries are shared with the command-line fixture harness.
// The runtime never stores MetricKit payloads, exception text, paths or addresses.
enum NativeDiagnosticCodec {
  static let maximumBytes = 128 * 1024
  static let retentionMs: Int64 = 30 * 86_400_000
  static let safeInteger: Int64 = 9_007_199_254_740_991

  static func integer(_ value: Any?) -> Int64? {
    guard let number = value as? NSNumber,
          CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
    let value = number.doubleValue
    guard value.isFinite, value.rounded() == value,
          abs(value) <= Double(safeInteger) else { return nil }
    return Int64(value)
  }

  static func matches(_ value: String, _ pattern: String) -> Bool {
    value.range(of: pattern, options: .regularExpression) != nil
  }

  static func version(_ value: String?, build: Bool = false) -> String {
    guard let value = value, value.utf8.count <= 48,
          matches(value, build ? "^[0-9]{1,12}$" : "^[0-9]{1,10}(?:\\.[0-9]{1,10}){0,3}$") else { return "unknown" }
    return value
  }

  static func validate(_ input: [String: Any], nowMs: Int64) -> [String: Any]? {
    guard let id = input["id"] as? String, matches(id, "^[a-fA-F0-9-]{1,80}$"),
          let at = integer(input["atMs"]), at > 0,
          at >= nowMs - retentionMs, at <= nowMs + 300_000,
          input["platform"] as? String == "ios",
          let kind = input["kind"] as? String,
          let source = input["source"] as? String,
          let evidence = input["evidence"] as? String else { return nil }
    if source == "metricKit" {
      guard ["crash", "mainThreadStall"].contains(kind), evidence == "system",
            input["timeBasis"] as? String == "windowEnd",
            let start = integer(input["windowStartMs"]), start >= 0, start <= at else { return nil }
    } else if source == "watchdog" {
      guard ["mainThreadStall", "dartStall"].contains(kind), evidence == "suspected" else { return nil }
    } else { return nil }
    var result: [String: Any] = [
      "id": id.lowercased(), "atMs": at, "kind": kind, "source": source,
      "platform": "ios", "evidence": evidence,
      "version": version(input["version"] as? String),
      "build": version(input["build"] as? String, build: true),
      "osVersion": version(input["osVersion"] as? String),
      "buildMode": "unknown", "versionSource": "unknown"
    ]
    if let mode = input["buildMode"] as? String,
       ["debug", "profile", "release", "unknown"].contains(mode) { result["buildMode"] = mode }
    if let provenance = input["versionSource"] as? String,
       ["process", "diagnostic", "unknown"].contains(provenance) { result["versionSource"] = provenance }
    if source == "metricKit" {
      result["timeBasis"] = "windowEnd"
      result["windowStartMs"] = integer(input["windowStartMs"])
    } else { result["timeBasis"] = "exact" }
    for key in ["durationMs", "reason", "signal", "exceptionCode"] {
      if let value = integer(input[key]),
         (key == "durationMs" ? (0...86_400_000).contains(value) : abs(value) <= safeInteger) {
        result[key] = value
      }
    }
    if let frames = input["frames"] as? [Any] {
      result["frames"] = Array(frames.prefix(64).compactMap { value -> String? in
        guard let frame = value as? String, frame.utf8.count <= 220,
              matches(frame, "^image:[A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12}:[0-9]{1,16}$"),
              let offset = Int64(frame.split(separator: ":").last ?? ""), offset <= safeInteger else { return nil }
        return frame
      }.prefix(16))
    }
    return result
  }

  static func bounded(_ events: [[String: Any]], nowMs: Int64) -> [[String: Any]] {
    var ids = Set<String>()
    return Array(events.prefix(256).compactMap { validate($0, nowMs: nowMs) }
      .sorted {
        let lhs = integer($0["atMs"]) ?? 0, rhs = integer($1["atMs"]) ?? 0
        return lhs == rhs ? ($0["id"] as? String ?? "") < ($1["id"] as? String ?? "") : lhs > rhs
      }.filter { ids.insert($0["id"] as? String ?? "").inserted }.prefix(32))
  }
}

enum NativeMetricMapper {
  // These non-cryptographic hashes identify a local sanitized incident, not a user.
  // Deterministic identity allows cached/redelivered OS payloads to deduplicate.
  static func identifier(_ identity: String) -> String {
    var first: UInt64 = 14_695_981_039_346_656_037
    var second: UInt64 = 10_995_116_282_11
    for byte in identity.utf8 {
      first = (first ^ UInt64(byte)) &* 1_099_511_628_211
      second = (second ^ UInt64(byte)) &* 1_099_511_628_211
    }
    return String(format: "%016llx%016llx", first, second)
  }

  static func safeFrames(_ data: Data) -> [String] {
    guard data.count <= 1_048_576,
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let stacks = json["callStacks"] as? [[String: Any]] else { return [] }
    var pending: [[String: Any]] = []
    // Attributed threads are most useful; names and all other thread data are ignored.
    let ordered = stacks.prefix(64).sorted {
      ($0["threadAttributed"] as? Bool == true ? 0 : 1) < ($1["threadAttributed"] as? Bool == true ? 0 : 1)
    }
    for stack in ordered.reversed() {
      if let roots = stack["callStackRootFrames"] as? [[String: Any]] {
        pending.append(contentsOf: roots.prefix(64).reversed())
      }
    }
    var frames: [String] = [], visited = 0
    while let frame = pending.popLast(), visited < 512, frames.count < 16 {
      visited += 1
      if let rawUUID = frame["binaryUUID"] as? String, rawUUID.utf8.count == 36,
         let uuid = UUID(uuidString: rawUUID),
         let offset = NativeDiagnosticCodec.integer(frame["offsetIntoBinaryTextSegment"]), offset >= 0 {
        frames.append("image:\(uuid.uuidString):\(offset)")
      }
      if let children = frame["subFrames"] as? [[String: Any]] {
        pending.append(contentsOf: children.prefix(64).reversed())
      }
    }
    return frames
  }

  static func event(kind: String, windowStartMs: Int64, windowEndMs: Int64,
                    applicationVersion: String?, build: String?, osVersion: String?,
                    framesJSON: Data, durationMs: Int64?, signal: Int64?,
                    exceptionCode: Int64?, index: Int) -> [String: Any]? {
    guard ["crash", "mainThreadStall"].contains(kind),
          windowStartMs >= 0, windowEndMs >= windowStartMs else { return nil }
    var event: [String: Any] = [
      "atMs": windowEndMs, "windowStartMs": windowStartMs, "timeBasis": "windowEnd",
      "kind": kind, "platform": "ios", "source": "metricKit", "evidence": "system",
      "version": NativeDiagnosticCodec.version(applicationVersion),
      "build": NativeDiagnosticCodec.version(build, build: true),
      "osVersion": NativeDiagnosticCodec.version(osVersion),
      "versionSource": "diagnostic", "buildMode": "unknown", "frames": safeFrames(framesJSON)
    ]
    if let durationMs = durationMs, (0...86_400_000).contains(durationMs) { event["durationMs"] = durationMs }
    if let signal = signal, signal != Int64.min, abs(signal) <= NativeDiagnosticCodec.safeInteger { event["signal"] = signal }
    if let exceptionCode = exceptionCode, exceptionCode != Int64.min,
       abs(exceptionCode) <= NativeDiagnosticCodec.safeInteger { event["exceptionCode"] = exceptionCode }
    guard let identity = try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys]),
          let text = String(data: identity, encoding: .utf8) else { return nil }
    event["id"] = identifier("\(index):\(text)")
    return event
  }
}

// Used only on the collector's serial utility queue. Reads, schema validation and
// atomic writes are bounded and fail closed; callers retain valid in-memory data.
final class NativeDiagnosticStore {
  private let fileURL: URL
  init(fileURL: URL) { self.fileURL = fileURL }

  func load(nowMs: Int64) -> [[String: Any]] {
    guard let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size <= NativeDiagnosticCodec.maximumBytes,
          let data = try? Data(contentsOf: fileURL), data.count <= NativeDiagnosticCodec.maximumBytes,
          let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          NativeDiagnosticCodec.integer(envelope["schema"]) == 1,
          let events = envelope["events"] as? [[String: Any]] else { return [] }
    return NativeDiagnosticCodec.bounded(events, nowMs: nowMs)
  }

  @discardableResult
  func save(_ events: [[String: Any]], nowMs: Int64) -> [[String: Any]] {
    var events = NativeDiagnosticCodec.bounded(events, nowMs: nowMs)
    var data: Data?
    repeat {
      data = try? JSONSerialization.data(withJSONObject: ["schema": 1, "events": events], options: [.sortedKeys])
      if let data = data, data.count <= NativeDiagnosticCodec.maximumBytes { break }
      if !events.isEmpty { events.removeLast() }
    } while !events.isEmpty
    guard let bytes = data, bytes.count <= NativeDiagnosticCodec.maximumBytes else { return events }
    do {
      var directory = fileURL.deletingLastPathComponent()
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var values = URLResourceValues(); values.isExcludedFromBackup = true
      try directory.setResourceValues(values)
      try bytes.write(to: fileURL, options: .atomic)
      var output = fileURL
      try output.setResourceValues(values)
    } catch { /* Local collection/export stays usable if storage is unavailable. */ }
    return events
  }
}

struct NativeStallState {
  struct Stall { let kind: String; let durationMs: Int64 }
  private(set) var foreground = false
  private var mainProbeAt: TimeInterval?
  private var dartAck: TimeInterval?
  private var previousTick: TimeInterval = 0
  private var mainReported = false
  private var dartReported = false

  mutating func setForeground(_ value: Bool, uptime: TimeInterval) {
    foreground = value
    mainProbeAt = nil
    previousTick = uptime
    dartAck = nil
    mainReported = false
    dartReported = false
  }
  mutating func heartbeat(uptime: TimeInterval) {
    guard foreground else { return }
    dartAck = uptime; dartReported = false
  }
  mutating func mainAcknowledged(uptime: TimeInterval) {
    guard foreground else { return }
    mainProbeAt = nil; mainReported = false
  }
  mutating func beginMainProbe(uptime: TimeInterval) {
    guard foreground, mainProbeAt == nil else { return }
    mainProbeAt = uptime
  }
  mutating func tick(uptime: TimeInterval, debuggerAttached: Bool) -> [Stall] {
    guard foreground else { return [] }
    // A delayed utility timer means the whole process was paused or starved;
    // it cannot establish a foreground main-thread stall.
    let schedulingGap = uptime - previousTick
    previousTick = uptime
    if debuggerAttached || schedulingGap > 2.5 || schedulingGap < 0 {
      if mainProbeAt != nil { mainProbeAt = uptime }
      if dartAck != nil { dartAck = uptime }
      mainReported = false; dartReported = false
      return []
    }
    var result: [Stall] = []
    if let started = mainProbeAt, !mainReported, uptime - started >= 5 {
      mainReported = true
      result.append(Stall(kind: "mainThreadStall", durationMs: milliseconds(uptime - started)))
    }
    if let dartAck = dartAck, !dartReported, uptime - dartAck >= 5 {
      dartReported = true
      result.append(Stall(kind: "dartStall", durationMs: milliseconds(uptime - dartAck)))
    }
    return result
  }
  private func milliseconds(_ seconds: TimeInterval) -> Int64 {
    Int64(min(86_400_000, max(0, seconds * 1000)))
  }
}
