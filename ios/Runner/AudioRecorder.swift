import AVFoundation
import Flutter
import UIKit

final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
  private struct Recording {
    let session: String
    let device: AVAudioRecorder
    let file: URL
  }
  private var recording: Recording?
  private var permission: (session: String, result: FlutterResult)?
  private var permissionInFlight = false
  private var previousAudioSettings: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
  private var observers: [NSObjectProtocol] = []

  override init() {
    super.init()
    // Block observers on the main queue: AVAudioSession notifications are
    // posted on CoreAudio threads, while all recorder state is main-thread only.
    let center = NotificationCenter.default
    observers.append(center.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.interrupt()
    })
    observers.append(center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] notification in
      self?.audioInterrupted(notification)
    })
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    NotificationCenter.default.removeObserver(self)
    if let active = recording {
      active.device.stop()
      try? FileManager.default.removeItem(at: active.file)
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "weibo/audio_recorder", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, reply in
        guard let self = self else {
          reply(Self.error("recording_interrupted"))
          return
        }
        self.handle(call, reply: reply)
      }
  }

  private func handle(_ call: FlutterMethodCall, reply: @escaping FlutterResult) {
    guard ["start", "status", "stop", "cancel"].contains(call.method) else {
      reply(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: String], let session = args["session"],
          session.utf8.count == 8,
          session.range(of: "^[a-f0-9]{8}$", options: .regularExpression) != nil else {
      reply(Self.error("recording_failed"))
      return
    }
    switch call.method {
    case "start": requestStart(session, reply: reply)
    case "cancel":
      cancel(session)
      reply(nil)
    case "status", "stop":
      guard let active = recording, active.session == session else {
        reply(Self.error("recording_interrupted"))
        return
      }
      let elapsed = Int(active.device.currentTime * 1000)
      if call.method == "status" {
        active.device.updateMeters()
        let decibels = Double(active.device.peakPower(forChannel: 0))
        reply(["elapsedMs": elapsed, "peak": min(1, max(0, pow(10, decibels / 20)))])
      } else {
        recording = nil
        active.device.stop()
        deactivate()
        let size = (try? active.file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if elapsed < 350 || size == 0 {
          try? FileManager.default.removeItem(at: active.file)
          reply(Self.error("recording_too_short"))
        } else {
          reply(["path": active.file.path, "elapsedMs": elapsed])
        }
      }
    default: reply(FlutterMethodNotImplemented)
    }
  }

  private func requestStart(_ session: String, reply: @escaping FlutterResult) {
    guard recording == nil, !permissionInFlight else { reply(Self.error("recording_busy")); return }
    permission = (session, reply)
    permissionInFlight = true
    let complete: (Bool) -> Void = { [weak self] allowed in
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.permissionInFlight = false
        guard let pending = self.permission, pending.session == session else { return }
        self.permission = nil
        if allowed && UIApplication.shared.applicationState != .background {
          self.start(session, reply: pending.result)
        } else {
          pending.result(Self.error("microphone_permission"))
        }
      }
    }
    if #available(iOS 17.0, *) {
      AVAudioApplication.requestRecordPermission(completionHandler: complete)
    } else {
      AVAudioSession.sharedInstance().requestRecordPermission(complete)
    }
  }

  private func start(_ session: String, reply: FlutterResult) {
    let audio = AVAudioSession.sharedInstance()
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("weibo-voice-\(UUID().uuidString).m4a")
    do {
      previousAudioSettings = (audio.category, audio.mode, audio.categoryOptions)
      try audio.setCategory(.record, mode: .default)
      try audio.setActive(true)
      let device = try AVAudioRecorder(url: file, settings: [
        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
        AVNumberOfChannelsKey: 1,
        AVSampleRateKey: 22050,
        AVEncoderBitRateKey: 32000
      ])
      device.isMeteringEnabled = true
      device.delegate = self
      guard device.prepareToRecord(), device.record(forDuration: 600) else {
        throw CocoaError(.fileWriteUnknown)
      }
      recording = Recording(session: session, device: device, file: file)
      reply(nil)
    } catch {
      try? FileManager.default.removeItem(at: file)
      deactivate()
      reply(Self.error("recording_failed"))
    }
  }

  private func cancel(_ session: String) {
    if let pending = permission, pending.session == session {
      permission = nil
      pending.result(Self.error("recording_interrupted"))
    }
    guard let active = recording, active.session == session else { return }
    recording = nil
    active.device.stop()
    try? FileManager.default.removeItem(at: active.file)
    deactivate()
  }

  private func deactivate() {
    let audio = AVAudioSession.sharedInstance()
    try? audio.setActive(false, options: .notifyOthersOnDeactivation)
    if let (category, mode, options) = previousAudioSettings {
      try? audio.setCategory(category, mode: mode, options: options)
      previousAudioSettings = nil
    }
  }

  private func interrupt() {
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.interrupt() }
      return
    }
    // Resolve a pending permission request too; its completion will find no
    // pending entry and only clear `permissionInFlight`.
    if let pending = permission {
      permission = nil
      pending.result(Self.error("recording_interrupted"))
    }
    if let active = recording { cancel(active.session) }
  }

  private func audioInterrupted(_ notification: Notification) {
    if notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ==
        AVAudioSession.InterruptionType.began.rawValue { interrupt() }
  }

  func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if let active = self.recording, active.device === recorder { self.cancel(active.session) }
    }
  }

  func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if let active = self.recording, active.device === recorder { self.cancel(active.session) }
    }
  }

  private static func error(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}
