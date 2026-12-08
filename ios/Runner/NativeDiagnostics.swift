import Foundation
import Flutter
import UIKit
import MetricKit
import Darwin

/// Local evidence only. MetricKit is the OS crash/hang source; watchdog records
/// are explicitly suspected. No signal interception or full-crash-capture claim.
final class NativeDiagnostics: NSObject, MXMetricManagerSubscriber {
  static let shared = NativeDiagnostics()
  private let queue = DispatchQueue(label: "weibo.native-diagnostics", qos: .utility)
  private let lifecycleLock = NSLock()
  private var foreground = false
  private var generation: UInt64 = 0
  private var started = false
  private var observers: [NSObjectProtocol] = []
  private var channel: FlutterMethodChannel?
  // Everything below is confined to queue.
  private var store: NativeDiagnosticStore?
  private var events: [[String: Any]] = []
  private var timer: DispatchSourceTimer?
  private var state = NativeStallState()
  private var pendingMainAck = false

  func start() {
    guard !started else { return }
    started = true
    queue.async {
      if let support = try? FileManager.default.url(for: .applicationSupportDirectory,
          in: .userDomainMask, appropriateFor: nil, create: true) {
        let file = support.appendingPathComponent("native-diagnostics", isDirectory: true)
          .appendingPathComponent("events.json")
        let store = NativeDiagnosticStore(fileURL: file)
        self.store = store
        // Rewriting marks the directory excluded from backup even without events,
        // and sanitizes restored content before any platform-channel response.
        self.events = store.save(store.load(nowMs: Self.nowMs), nowMs: Self.nowMs)
      }
    }
    // The subscriber API remains available on iOS 15. Its replacement requires
    // newer OS versions. Never serialize an entire payload into our local store.
    queue.asyncAfter(deadline: .now() + 0.6) { [weak self] in
      guard let self = self else { return }
      MXMetricManager.shared.add(self)
      // Previously delivered reports may outlive the diagnosed process. The
      // same mapper/identity is used for cached and newly delivered reports.
      self.didReceive(MXMetricManager.shared.pastDiagnosticPayloads)
    }
    let center = NotificationCenter.default
    for name in [UIApplication.didBecomeActiveNotification, UIScene.didActivateNotification] {
      observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        self?.updateForeground(true)
      })
    }
    for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                 UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification] {
      observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notice in
        if let scene = notice.object as? UIScene {
          // Another active window keeps collection foreground, but the scene
          // issuing willDeactivate must be excluded before UIKit changes state.
          let anotherActive = UIApplication.shared.connectedScenes.contains {
            $0 !== scene && $0.activationState == .foregroundActive
          }
          self?.updateForeground(anotherActive)
        } else { self?.updateForeground(false) }
      })
    }
    updateForeground(UIApplication.shared.applicationState == .active)
  }

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "weibo/native_diagnostics", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "heartbeat":
        guard call.arguments == nil else {
          result(FlutterError(code: "invalid_arguments", message: nil, details: nil)); return
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        let lifecycle = self.lifecycle
        self.queue.async {
          guard lifecycle.active, self.lifecycle.active,
                lifecycle.generation == self.lifecycle.generation else { return }
          self.state.heartbeat(uptime: uptime)
        }
        result(nil)
      case "snapshot":
        self.queue.async {
          self.events = self.store?.save(self.events, nowMs: Self.nowMs)
            ?? NativeDiagnosticCodec.bounded(self.events, nowMs: Self.nowMs)
          let snapshot: [String: Any] = ["schema": 1, "events": self.events,
            "capabilities": ["metricKit", "mainThreadWatchdog", "dartHeartbeat"]]
          DispatchQueue.main.async { result(snapshot) }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private var lifecycle: (active: Bool, generation: UInt64) {
    lifecycleLock.lock(); defer { lifecycleLock.unlock() }
    return (foreground, generation)
  }

  private func updateForeground(_ active: Bool) {
    lifecycleLock.lock()
    guard foreground != active else { lifecycleLock.unlock(); return }
    foreground = active
    generation &+= 1
    let generation = self.generation
    lifecycleLock.unlock()
    // Set the lock-protected gate immediately, before utility-queue work. A
    // backgrounded scene cannot emit late evidence while a payload is mapped.
    queue.async {
      self.timer?.setEventHandler {}; self.timer?.cancel(); self.timer = nil
      self.pendingMainAck = false
      self.state.setForeground(active, uptime: ProcessInfo.processInfo.systemUptime)
      guard active, self.lifecycle.active, self.lifecycle.generation == generation else { return }
      let timer = DispatchSource.makeTimerSource(queue: self.queue)
      timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
      timer.setEventHandler { [weak self] in self?.tick(generation: generation) }
      self.timer = timer
      timer.resume()
    }
  }

  private func tick(generation: UInt64) {
    let lifecycle = self.lifecycle
    guard lifecycle.active, lifecycle.generation == generation else { return }
    let uptime = ProcessInfo.processInfo.systemUptime
    let stalls = state.tick(uptime: uptime, debuggerAttached: Self.debuggerAttached)
    for stall in stalls {
      // Re-check lifecycle after the state decision; suspension never counts.
      guard self.lifecycle.active, self.lifecycle.generation == generation else { break }
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
      let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
      let os = ProcessInfo.processInfo.operatingSystemVersion
      #if DEBUG
      let buildMode = "debug"
      #else
      let buildMode = "unknown"
      #endif
      append(["id": UUID().uuidString.lowercased(), "atMs": Self.nowMs,
        "kind": stall.kind, "source": "watchdog", "platform": "ios", "evidence": "suspected",
        "timeBasis": "exact", "durationMs": stall.durationMs,
        "version": NativeDiagnosticCodec.version(version),
        "build": NativeDiagnosticCodec.version(build, build: true),
        "osVersion": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
        "versionSource": "process", "buildMode": buildMode])
    }
    // A stuck main queue gets at most one pending check, rather than a new
    // callback per second. Its acknowledgement re-arms the next incident.
    guard !pendingMainAck else { return }
    pendingMainAck = true
    state.beginMainProbe(uptime: uptime)
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      let uptime = ProcessInfo.processInfo.systemUptime
      self.queue.async {
        guard self.lifecycle.active, self.lifecycle.generation == generation else { return }
        self.pendingMainAck = false
        self.state.mainAcknowledged(uptime: uptime)
      }
    }
  }

  private func append(_ event: [String: Any]) {
    events = store?.save([event] + events, nowMs: Self.nowMs)
      ?? NativeDiagnosticCodec.bounded([event] + events, nowMs: Self.nowMs)
  }

  // MetricKit calls its subscriber off the main thread. Defer processing to the
  // same bounded utility queue used by storage and the foreground watchdog.
  func didReceive(_ payloads: [MXDiagnosticPayload]) {
    queue.async {
      var collected: [[String: Any]] = []
      payloadLoop: for payload in payloads.prefix(32) {
        guard let start = Self.epochMs(payload.timeStampBegin),
              let end = Self.epochMs(payload.timeStampEnd),
              start <= end, end >= Self.nowMs - NativeDiagnosticCodec.retentionMs,
              end <= Self.nowMs + 300_000 else { continue }
        for (index, diagnostic) in (payload.crashDiagnostics ?? []).prefix(32).enumerated() {
          if let event = self.record(diagnostic, kind: "crash", start: start, end: end,
            frames: diagnostic.callStackTree.jsonRepresentation(), durationMs: nil,
            signal: NativeDiagnosticCodec.integer(diagnostic.signal),
            exceptionCode: NativeDiagnosticCodec.integer(diagnostic.exceptionCode), index: index) {
            collected.append(event)
          }
          if collected.count == 32 { break payloadLoop }
        }
        for (index, diagnostic) in (payload.hangDiagnostics ?? []).prefix(32).enumerated() {
          let milliseconds = diagnostic.hangDuration.converted(to: .milliseconds).value
          let duration = milliseconds.isFinite && milliseconds >= 0 && milliseconds <= 86_400_000
            ? Int64(milliseconds) : nil
          if let event = self.record(diagnostic, kind: "mainThreadStall", start: start, end: end,
            frames: diagnostic.callStackTree.jsonRepresentation(), durationMs: duration,
            signal: nil, exceptionCode: nil, index: index) {
            collected.append(event)
          }
          if collected.count == 32 { break payloadLoop }
        }
      }
      // One atomic write per callback, at most 32 new records. The native
      // watchdog and snapshot bridge do not sit behind per-incident writes.
      self.events = self.store?.save(collected + self.events, nowMs: Self.nowMs)
        ?? NativeDiagnosticCodec.bounded(collected + self.events, nowMs: Self.nowMs)
    }
  }

  private func record(_ diagnostic: MXDiagnostic, kind: String, start: Int64, end: Int64,
                      frames: Data, durationMs: Int64?, signal: Int64?, exceptionCode: Int64?, index: Int) -> [String: Any]? {
    // applicationVersion/metaData belong to the diagnosed process, even when
    // the report arrives after an upgrade. Missing values stay unknown.
    return NativeMetricMapper.event(kind: kind, windowStartMs: start, windowEndMs: end,
      applicationVersion: diagnostic.applicationVersion, build: diagnostic.metaData.applicationBuildVersion,
      osVersion: diagnostic.metaData.osVersion, framesJSON: frames, durationMs: durationMs,
      signal: signal, exceptionCode: exceptionCode, index: index)
  }

  private static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
  private static func epochMs(_ date: Date) -> Int64? {
    let value = date.timeIntervalSince1970 * 1000
    guard value.isFinite, value >= 0, value <= Double(NativeDiagnosticCodec.safeInteger) else { return nil }
    return Int64(value)
  }
  private static var debuggerAttached: Bool {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    let result = name.withUnsafeMutableBufferPointer { pointer in
      sysctl(pointer.baseAddress, u_int(pointer.count), &info, &size, nil, 0)
    }
    return result == 0 && (info.kp_proc.p_flag & P_TRACED) != 0
  }
}
