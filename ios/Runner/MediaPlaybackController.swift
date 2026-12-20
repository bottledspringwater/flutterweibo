import AVFoundation
import AVKit
import CoreMotion
import Flutter
import MediaPlayer
import UIKit

/// Native iOS controller for:
/// - True OS media volume via AVAudioSession + offscreen MPVolumeView slider
/// - True hardware screen brightness via UIScreen.main.brightness (with restore)
/// - System Picture-in-Picture (out-of-app floating window) via AVPictureInPictureController
/// - Background audio session + Lock Screen / Control Center Now Playing & Remote Commands
final class MediaPlaybackController: NSObject, AVPictureInPictureControllerDelegate {
  private static let channelName = "weibo/media_control"

  private var channel: FlutterMethodChannel?
  private var volumeView: MPVolumeView?
  private var keepScreenOn = false
  private var savedBrightness: CGFloat?
  private var remoteCommandsRegistered = false
  private var backgroundPlaybackAllowed = false
  private var mixWithOthers = false
  private var audioSessionActive = false
  private var lastIsPlaying = false
  private var lastIsLive = false
  private var lastSpeed: Float = 1.0
  private var interruptedWhilePlaying = false
  private var observersRegistered = false

  private let motionManager = CMMotionManager()
  private var orientationSensorActive = false
  private var orientationSensorPausedForBackground = false
  private var candidateOrientation: String?
  private var candidateStableTicks = 0
  private var lastEmittedOrientation: String?
  private var currentOrientationMode = "default"
  private var immersiveFullscreen = false

  private final class DetachedPlayerLayer {
    weak var layer: AVPlayerLayer?
    weak var player: AVPlayer?
    init(layer: AVPlayerLayer, player: AVPlayer) {
      self.layer = layer
      self.player = player
    }
  }

  private var detachedLayers: [DetachedPlayerLayer] = []
  private var autoPipEnabled = false
  private var isPipActive: Bool {
    pipController?.isPictureInPictureActive == true ||
      pipAutoStartPending ||
      pipStarting ||
      autoPipController?.isPictureInPictureActive == true
  }

  deinit {
    motionManager.stopAccelerometerUpdates()
    pipStartTimeoutWork?.cancel()
    if keepScreenOn {
      DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = false }
    }
    NotificationCenter.default.removeObserver(self)
  }

  // Native iOS PiP host state
  private var pipHostView: UIView?
  private var pipPlayer: AVPlayer?
  private var pipPlayerLayer: AVPlayerLayer?
  private var pipController: AVPictureInPictureController?
  private var pipPossibleObservation: NSKeyValueObservation?
  private var pipAutoStartPending = false
  private var pipStarting = false
  private var pipDidStart = false
  private var pipDesiredMuted = false
  private var pipDesiredPlaying = true
  private var pipDesiredSpeed: Float = 1.0
  private var pipDesiredLive = false
  private var pipStartTimeoutWork: DispatchWorkItem?
  private var pipStartCompletion: ((Bool) -> Void)?

  // Automatic background-exit PiP host reusing Flutter's AVPlayer
  private var autoPipHostView: UIView?
  private weak var autoPipPlayer: AVPlayer?
  private var autoPipPlayerLayer: AVPlayerLayer?
  private var autoPipController: AVPictureInPictureController?

  func register(messenger: FlutterBinaryMessenger) {
    // Avoid activating the exclusive default while reading the system volume.
    let session = AVAudioSession.sharedInstance()
    if session.category == .soloAmbient {
      try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    }
    let ch = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel = ch
    registerLifecycleAndAudioObservers()
    ch.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func registerLifecycleAndAudioObservers() {
    guard !observersRegistered else { return }
    observersRegistered = true
    let center = NotificationCenter.default
    center.addObserver(
      self,
      selector: #selector(handleDidEnterBackground),
      name: UIApplication.didEnterBackgroundNotification,
      object: nil
    )
    center.addObserver(
      self,
      selector: #selector(handleWillEnterForeground),
      name: UIApplication.willEnterForegroundNotification,
      object: nil
    )
    center.addObserver(
      self,
      selector: #selector(handleAudioInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: nil
    )
    center.addObserver(
      self,
      selector: #selector(handleAudioRouteChange(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )
  }

  @objc private func handleDidEnterBackground() {
    if orientationSensorActive {
      orientationSensorPausedForBackground = true
      motionManager.stopAccelerometerUpdates()
      candidateOrientation = nil
      candidateStableTicks = 0
    }
    // Do not gate on `autoPipEnabled`: auto-PiP may never attach (e.g. texture
    // backed players), and `isPipActive` already covers an attached PiP.
    guard backgroundPlaybackAllowed && !mixWithOthers && !isPipActive else { return }
    configureAudioSession(active: true, forceActive: true)
    detachFlutterPlayerLayersForBackground()
  }

  @objc private func handleWillEnterForeground() {
    if orientationSensorActive && orientationSensorPausedForBackground {
      orientationSensorPausedForBackground = false
      startAccelerometerUpdatesIfNeeded()
    }
    restoreDetachedPlayerLayers()
  }

  private func detachFlutterPlayerLayersForBackground() {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var roots: [CALayer] = []
    for scene in scenes {
      for window in scene.windows {
        roots.append(window.layer)
        if let rootLayer = window.rootViewController?.viewIfLoaded?.layer,
           !roots.contains(where: { $0 === rootLayer }) {
          roots.append(rootLayer)
        }
      }
    }
    var visited = Set<ObjectIdentifier>()
    func collect(_ layer: CALayer, depth: Int) {
      guard depth <= 6 else { return }
      let oid = ObjectIdentifier(layer)
      guard visited.insert(oid).inserted else { return }
      if let avLayer = layer as? AVPlayerLayer,
         avLayer !== pipPlayerLayer,
         avLayer.superlayer !== pipHostView?.layer,
         avLayer !== autoPipPlayerLayer,
         avLayer.superlayer !== autoPipHostView?.layer,
         let player = avLayer.player {
        if !detachedLayers.contains(where: { $0.layer === avLayer }) {
          detachedLayers.append(DetachedPlayerLayer(layer: avLayer, player: player))
        }
        avLayer.player = nil
        if lastIsPlaying && player.rate == 0 {
          if lastIsLive {
            player.play()
          } else {
            player.playImmediately(atRate: max(0.5, lastSpeed))
          }
        }
      }
      if let sublayers = layer.sublayers {
        for sub in sublayers {
          collect(sub, depth: depth + 1)
        }
      }
    }
    for root in roots {
      collect(root, depth: 0)
    }
  }

  private func restoreDetachedPlayerLayers() {
    guard !detachedLayers.isEmpty else { return }
    for entry in detachedLayers {
      if let layer = entry.layer, let player = entry.player, layer.player == nil {
        layer.player = player
      }
    }
    detachedLayers.removeAll()
  }

  @objc private func handleAudioInterruption(_ notification: Notification) {
    // AVAudioSession posts on a CoreAudio thread; all controller state is main-only.
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.handleAudioInterruption(notification) }
      return
    }
    guard let info = notification.userInfo,
          let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
    switch type {
    case .began:
      audioSessionActive = false
      interruptedWhilePlaying = lastIsPlaying
      if lastIsPlaying {
        sendRemoteCommand("pause")
      }
    case .ended:
      let rawOptions = (info[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0
      let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
      let shouldResume = options.contains(.shouldResume) && interruptedWhilePlaying
      interruptedWhilePlaying = false
      if shouldResume && backgroundPlaybackAllowed && !mixWithOthers {
        configureAudioSession(active: true, forceActive: true)
        sendRemoteCommand("play")
      }
    @unknown default:
      break
    }
  }

  @objc private func handleAudioRouteChange(_ notification: Notification) {
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.handleAudioRouteChange(notification) }
      return
    }
    guard let info = notification.userInfo,
          let rawReason = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }
    if reason == .oldDeviceUnavailable && lastIsPlaying {
      sendRemoteCommand("pause")
    }
  }

  private func setOrientationSensorActive(_ active: Bool) {
    guard active != orientationSensorActive else { return }
    orientationSensorActive = active
    orientationSensorPausedForBackground = active && UIApplication.shared.applicationState == .background
    candidateOrientation = nil
    candidateStableTicks = 0
    lastEmittedOrientation = nil
    if active {
      startAccelerometerUpdatesIfNeeded()
    } else {
      motionManager.stopAccelerometerUpdates()
    }
  }

  private func startAccelerometerUpdatesIfNeeded() {
    guard orientationSensorActive, !orientationSensorPausedForBackground,
          motionManager.isAccelerometerAvailable, !motionManager.isAccelerometerActive else { return }
    motionManager.accelerometerUpdateInterval = 0.12
    motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
      guard let self = self, self.orientationSensorActive, !self.orientationSensorPausedForBackground,
            let a = data?.acceleration, abs(a.z) <= 0.80 else { return }
      let detected: String
      if a.y < -0.58 && abs(a.y) > abs(a.x) * 1.25 {
        detected = "portrait"
      } else if a.x < -0.58 && abs(a.x) > abs(a.y) * 1.25 {
        detected = "landscape"
      } else if a.x > 0.58 && abs(a.x) > abs(a.y) * 1.25 {
        detected = "landscapeReverse"
      } else {
        return
      }

      if detected == self.candidateOrientation {
        self.candidateStableTicks += 1
      } else {
        self.candidateOrientation = detected
        self.candidateStableTicks = 1
      }
      guard self.candidateStableTicks >= 2, detected != self.lastEmittedOrientation else { return }
      self.lastEmittedOrientation = detected
      self.channel?.invokeMethod("onPhysicalOrientationChanged", arguments: ["orientation": detected])
    }
  }

  private var videoOrientationMask: UIInterfaceOrientationMask? {
    switch currentOrientationMode {
    case "portrait": return .portrait
    case "landscape": return .landscapeRight // Earpiece on the left.
    case "landscapeReverse": return .landscapeLeft // Earpiece on the right.
    default: return nil
    }
  }

  func supportedInterfaceOrientations(for window: UIWindow?) -> UIInterfaceOrientationMask {
    videoOrientationMask ?? (UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
  }

  private func setVideoFullscreenOrientation(mode: String, immersive: Bool) {
    currentOrientationMode = mode
    immersiveFullscreen = immersive
    if #available(iOS 16.0, *) {
      for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows {
          window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        var mask = videoOrientationMask
        if mask == nil, UIDevice.current.userInterfaceIdiom == .phone,
           scene.effectiveGeometry.interfaceOrientation.isLandscape {
          mask = .portrait
        }
        if let mask = mask {
          scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
      }
    } else {
      UIViewController.attemptRotationToDeviceOrientation()
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startOrientationSensor", "stopOrientationSensor":
      let active = call.method == "startOrientationSensor"
      DispatchQueue.main.async { [weak self] in
        self?.setOrientationSensorActive(active)
        result(nil)
      }

    case "setVideoFullscreenOrientation":
      let args = call.arguments as? [String: Any]
      let mode = args?["mode"] as? String ?? "default"
      let immersive = args?["immersive"] as? Bool ?? false
      DispatchQueue.main.async { [weak self] in
        self?.setVideoFullscreenOrientation(mode: mode, immersive: immersive)
        result(nil)
      }

    case "getSystemVolume":
      let session = AVAudioSession.sharedInstance()
      result(Double(session.outputVolume))

    case "setSystemVolume":
      guard let target = (call.arguments as? NSNumber)?.floatValue else {
        result(false)
        return
      }
      let clamped = max(0.0, min(1.0, target))
      DispatchQueue.main.async { [weak self] in
        result(self?.applySystemVolume(clamped) ?? false)
      }

    case "getScreenBrightness":
      DispatchQueue.main.async {
        let current = Double(UIScreen.main.brightness)
        result(max(0.01, min(1.0, current)))
      }

    case "setScreenBrightness":
      guard let target = (call.arguments as? NSNumber)?.doubleValue else {
        result(false)
        return
      }
      let clamped = CGFloat(max(0.01, min(1.0, target)))
      DispatchQueue.main.async { [weak self] in
        guard let self = self else {
          result(false)
          return
        }
        if self.savedBrightness == nil {
          self.savedBrightness = UIScreen.main.brightness
        }
        UIScreen.main.brightness = clamped
        result(true)
      }

    case "restoreScreenBrightness":
      DispatchQueue.main.async { [weak self] in
        if let original = self?.savedBrightness {
          UIScreen.main.brightness = original
          self?.savedBrightness = nil
        }
        result(nil)
      }

    case "setBackgroundPlaybackEnabled":
      let enabled = (call.arguments as? Bool) ?? false
      backgroundPlaybackAllowed = enabled
      configureAudioSession(active: enabled && !mixWithOthers)
      result(nil)

    case "setAudioMixWithOthers":
      DispatchQueue.main.async {
        let requestedMix = (call.arguments as? Bool) ?? false
        let hasAudiblePlayer = requestedMix && self.flutterPlayers().contains(where: {
          $0.volume > 0.001 && !$0.isMuted
        })
        let mix = requestedMix && !hasAudiblePlayer
        let wasExclusive = !self.mixWithOthers
        self.mixWithOthers = mix
        self.applyMuteToActiveFlutterPlayers(requestedMix)
        if mix && wasExclusive && !self.isPipActive {
          try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
          self.audioSessionActive = false
        }
        self.configureAudioSession(active: !mix && (
          self.backgroundPlaybackAllowed || self.autoPipEnabled || self.isPipActive))
        result(nil)
      }

    case "updateNowPlaying":
      if let args = call.arguments as? [String: Any] {
        let title = (args["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "FlutterWeibo"
        let subtitle = (args["subtitle"] as? String) ?? ""
        let isPlaying = (args["isPlaying"] as? Bool) ?? false
        let positionMs = (args["positionMs"] as? NSNumber)?.doubleValue ?? 0
        let durationMs = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
        let speed = (args["speed"] as? NSNumber)?.doubleValue ?? 1.0
        let bgAllowed = (args["backgroundAllowed"] as? Bool) ?? false
        let isLive = (args["isLive"] as? Bool) ?? false
        let wasPlaying = lastIsPlaying
        let wasLive = lastIsLive
        backgroundPlaybackAllowed = bgAllowed
        lastIsPlaying = isPlaying
        lastIsLive = isLive
        lastSpeed = Float(speed)
        if bgAllowed {
          configureAudioSession(active: !mixWithOthers)
          registerRemoteCommandsIfNeeded()
        }
        if autoPipEnabled && (isPlaying != wasPlaying || isLive != wasLive || autoPipController == nil) {
          DispatchQueue.main.async { [weak self] in
            self?.syncAutoPipController()
          }
        }
        if remoteCommandsRegistered {
          let center = MPRemoteCommandCenter.shared()
          center.skipForwardCommand.isEnabled = !isLive
          center.skipBackwardCommand.isEnabled = !isLive
        }
        updateNowPlayingInfo(
          title: title,
          subtitle: subtitle,
          isPlaying: isPlaying,
          positionSec: positionMs / 1000.0,
          durationSec: durationMs / 1000.0,
          speed: speed,
          isLive: isLive
        )
      }
      result(nil)

    case "setKeepScreenOn":
      let enabled = (call.arguments as? Bool) ?? false
      DispatchQueue.main.async { [weak self] in
        self?.applyKeepScreenOn(enabled)
      }
      result(nil)

    case "clearNowPlaying":
      lastIsPlaying = false
      lastIsLive = false
      autoPipEnabled = false
      audioSessionActive = false
      interruptedWhilePlaying = false
      restoreDetachedPlayerLayers()
      DispatchQueue.main.async { [weak self] in
        if self?.autoPipController?.isPictureInPictureActive != true {
          self?.cleanupAutoPip()
        }
      }
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      unregisterRemoteCommands()
      if !isPipActive {
        // Let audio paused by our exclusive session (music, podcasts) resume.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      }
      result(nil)

    case "setAutoPip":
      let args = call.arguments as? [String: Any]
      let enabled = (args?["enabled"] as? Bool) ?? false
      if let isLive = args?["isLive"] as? Bool {
        lastIsLive = isLive
      }
      if let isPlaying = args?["isPlaying"] as? Bool {
        lastIsPlaying = isPlaying
      }
      autoPipEnabled = enabled
      DispatchQueue.main.async { [weak self] in
        self?.syncAutoPipController()
      }
      result(nil)

    case "enterPictureInPicture":
      guard let args = call.arguments as? [String: Any] else {
        result(false)
        return
      }
      DispatchQueue.main.async { [weak self] in
        self?.startSystemPip(args: args, result: result)
      }

    case "exitPictureInPicture":
      DispatchQueue.main.async { [weak self] in
        self?.pipController?.stopPictureInPicture()
        self?.autoPipController?.stopPictureInPicture()
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func applyKeepScreenOn(_ enabled: Bool) {
    keepScreenOn = enabled
    if UIApplication.shared.isIdleTimerDisabled != enabled {
      UIApplication.shared.isIdleTimerDisabled = enabled
    }
  }

  private func activeKeyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
      ?? UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first
  }

  private func ensureVolumeSlider() -> UISlider? {
    if volumeView == nil {
      let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
      view.alpha = 0.01
      view.isUserInteractionEnabled = false
      volumeView = view
    }
    if let view = volumeView, view.superview == nil, let window = activeKeyWindow() {
      window.addSubview(view)
    }
    return volumeView?.subviews.compactMap { $0 as? UISlider }.first
  }

  private func applySystemVolume(_ value: Float) -> Bool {
    guard let slider = ensureVolumeSlider() else { return false }
    slider.value = value
    slider.sendActions(for: .touchUpInside)
    return true
  }

  private func configureAudioSession(
    active: Bool,
    forceActive: Bool = false,
    forPip: Bool = false
  ) {
    let session = AVAudioSession.sharedInstance()
    let desiredCategory: AVAudioSession.Category
    let desiredMode: AVAudioSession.Mode
    let desiredOptions: AVAudioSession.CategoryOptions
    if mixWithOthers && !forPip && !isPipActive {
      // Arming automatic PiP must not take audio focus during inline playback.
      desiredCategory = .ambient
      desiredMode = .default
      desiredOptions = [.mixWithOthers]
    } else {
      desiredCategory = .playback
      desiredMode = .moviePlayback
      desiredOptions = mixWithOthers ? [.mixWithOthers] : []
    }
    do {
      if session.category != desiredCategory ||
          session.mode != desiredMode ||
          session.categoryOptions != desiredOptions {
        try session.setCategory(desiredCategory, mode: desiredMode, options: desiredOptions)
      }
      // Always (re)activate when requested: other owners of the shared session
      // (e.g. AudioRecorder.deactivate()) can deactivate it behind our back, so
      // a cached `audioSessionActive` flag is not trustworthy.
      if active && (!mixWithOthers || forPip || isPipActive) {
        try session.setActive(true)
        audioSessionActive = true
      }
    } catch {
      // Best-effort audio session configuration.
    }
  }

  private func applyMuteToActiveFlutterPlayers(_ muted: Bool) {
    for player in flutterPlayers() where !muted || player.volume <= 0.001 {
      player.isMuted = muted
    }
  }

  private func findActiveFlutterPlayer() -> AVPlayer? {
    let players = flutterPlayers()
    return players.first(where: { $0.rate > 0.01 }) ?? players.first
  }

  private func flutterPlayers() -> [AVPlayer] {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var roots: [CALayer] = []
    for scene in scenes {
      for window in scene.windows {
        roots.append(window.layer)
        if let rootLayer = window.rootViewController?.viewIfLoaded?.layer,
           !roots.contains(where: { $0 === rootLayer }) {
          roots.append(rootLayer)
        }
      }
    }
    var visited = Set<ObjectIdentifier>()
    var players: [AVPlayer] = []
    func walk(_ layer: CALayer, depth: Int) {
      guard depth <= 6, visited.insert(ObjectIdentifier(layer)).inserted else { return }
      if let avLayer = layer as? AVPlayerLayer,
         avLayer !== pipPlayerLayer,
         avLayer.superlayer !== pipHostView?.layer,
         avLayer !== autoPipPlayerLayer,
         avLayer.superlayer !== autoPipHostView?.layer,
         let player = avLayer.player,
         player.currentItem != nil {
        players.append(player)
      }
      for sub in layer.sublayers ?? [] {
        walk(sub, depth: depth + 1)
      }
    }
    for root in roots {
      walk(root, depth: 0)
    }
    return players
  }

  private func cleanupAutoPip() {
    autoPipPlayer?.preventsDisplaySleepDuringVideoPlayback = false
    autoPipPlayerLayer?.player = nil
    autoPipPlayerLayer?.removeFromSuperlayer()
    autoPipPlayerLayer = nil
    autoPipHostView?.removeFromSuperview()
    autoPipHostView = nil
    autoPipController?.delegate = nil
    autoPipController = nil
    autoPipPlayer = nil
  }

  private func syncAutoPipController() {
    guard autoPipEnabled,
          lastIsPlaying,
          AVPictureInPictureController.isPictureInPictureSupported() else {
      if autoPipController?.isPictureInPictureActive != true {
        cleanupAutoPip()
        if mixWithOthers && !isPipActive && !autoPipEnabled {
          configureAudioSession(active: false)
        }
      }
      return
    }
    if !mixWithOthers {
      configureAudioSession(active: true, forPip: true)
    }
    guard let activePlayer = findActiveFlutterPlayer() else {
      if autoPipController?.isPictureInPictureActive != true {
        cleanupAutoPip()
      }
      return
    }
    if autoPipPlayer !== activePlayer || autoPipController == nil {
      if autoPipController?.isPictureInPictureActive == true {
        return
      }
      guard let window = activeKeyWindow() else { return }
      cleanupAutoPip()
      let host = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))
      host.alpha = 0.01
      host.isUserInteractionEnabled = false
      let layer = AVPlayerLayer(player: activePlayer)
      layer.frame = host.bounds
      layer.videoGravity = .resizeAspect
      host.layer.addSublayer(layer)
      window.insertSubview(host, at: 0)
      guard let controller = AVPictureInPictureController(playerLayer: layer) else {
        layer.player = nil
        layer.removeFromSuperlayer()
        host.removeFromSuperview()
        return
      }
      controller.delegate = self
      autoPipHostView = host
      autoPipPlayer = activePlayer
      autoPipPlayerLayer = layer
      autoPipController = controller
    }
    if #available(iOS 14.2, *) {
      autoPipController?.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled && lastIsPlaying
    }
  }

  private func sendRemoteCommand(_ action: String, extra: [String: Any] = [:]) {
    var payload: [String: Any] = ["action": action]
    for (k, v) in extra {
      payload[k] = v
    }
    DispatchQueue.main.async { [weak self] in
      self?.channel?.invokeMethod("onRemoteCommand", arguments: payload)
    }
  }

  private func registerRemoteCommandsIfNeeded() {
    guard !remoteCommandsRegistered else { return }
    remoteCommandsRegistered = true
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.playCommand.addTarget { [weak self] _ in
      self?.sendRemoteCommand("play")
      return .success
    }
    center.pauseCommand.isEnabled = true
    center.pauseCommand.addTarget { [weak self] _ in
      self?.sendRemoteCommand("pause")
      return .success
    }
    center.togglePlayPauseCommand.isEnabled = true
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.sendRemoteCommand("togglePlayPause")
      return .success
    }
    center.skipForwardCommand.isEnabled = !lastIsLive
    center.skipForwardCommand.preferredIntervals = [10]
    center.skipForwardCommand.addTarget { [weak self] _ in
      self?.sendRemoteCommand("seekForward")
      return .success
    }
    center.skipBackwardCommand.isEnabled = !lastIsLive
    center.skipBackwardCommand.preferredIntervals = [10]
    center.skipBackwardCommand.addTarget { [weak self] _ in
      self?.sendRemoteCommand("seekBackward")
      return .success
    }
    center.stopCommand.isEnabled = true
    center.stopCommand.addTarget { [weak self] _ in
      self?.sendRemoteCommand("stop")
      return .success
    }
  }

  private func unregisterRemoteCommands() {
    guard remoteCommandsRegistered else { return }
    remoteCommandsRegistered = false
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.removeTarget(nil)
    center.playCommand.isEnabled = false
    center.pauseCommand.removeTarget(nil)
    center.pauseCommand.isEnabled = false
    center.togglePlayPauseCommand.removeTarget(nil)
    center.togglePlayPauseCommand.isEnabled = false
    center.skipForwardCommand.removeTarget(nil)
    center.skipForwardCommand.isEnabled = false
    center.skipBackwardCommand.removeTarget(nil)
    center.skipBackwardCommand.isEnabled = false
    center.stopCommand.removeTarget(nil)
    center.stopCommand.isEnabled = false
  }

  private func updateNowPlayingInfo(
    title: String,
    subtitle: String,
    isPlaying: Bool,
    positionSec: Double,
    durationSec: Double,
    speed: Double,
    isLive: Bool
  ) {
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: isLive ? 0.0 : max(0, positionSec),
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? (isLive ? 1.0 : speed) : 0.0,
      MPNowPlayingInfoPropertyIsLiveStream: isLive,
    ]
    if !subtitle.isEmpty {
      info[MPMediaItemPropertyArtist] = subtitle
    }
    if !isLive && durationSec > 0 {
      info[MPMediaItemPropertyPlaybackDuration] = durationSec
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func startSystemPip(args: [String: Any], result: @escaping FlutterResult) {
    guard AVPictureInPictureController.isPictureInPictureSupported(),
          let window = activeKeyWindow() else {
      result(false)
      return
    }

    let asset: AVURLAsset
    if let filePath = args["filePath"] as? String, !filePath.isEmpty {
      asset = AVURLAsset(url: URL(fileURLWithPath: filePath))
    } else if let streamUrl = args["streamUrl"] as? String, let url = URL(string: streamUrl) {
      let headers = (args["headers"] as? [String: String]) ?? ["Referer": "https://m.weibo.cn/"]
      asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    } else {
      result(false)
      return
    }

    cleanupPip(notifyFlutter: false)
    configureAudioSession(active: true, forPip: true)

    let positionMs = (args["positionMs"] as? NSNumber)?.doubleValue ?? 0
    let speed = (args["speed"] as? NSNumber)?.floatValue ?? 1.0
    let muted = (args["muted"] as? Bool) ?? false
    let isPlaying = (args["isPlaying"] as? Bool) ?? true
    let isLive = (args["isLive"] as? Bool) ?? false

    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    player.preventsDisplaySleepDuringVideoPlayback = true
    // Keep muted and paused until `isPictureInPicturePossible` / handoff so we
    // never produce audible dual playback alongside Flutter's inline player.
    player.isMuted = true
    if !isLive && positionMs > 0 {
      let time = CMTime(seconds: positionMs / 1000.0, preferredTimescale: 600)
      player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    let host = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))
    host.alpha = 0.01
    host.isUserInteractionEnabled = false
    let layer = AVPlayerLayer(player: player)
    layer.frame = host.bounds
    layer.videoGravity = .resizeAspect
    host.layer.addSublayer(layer)
    window.insertSubview(host, at: 0)

    guard let controller = AVPictureInPictureController(playerLayer: layer) else {
      layer.player = nil
      layer.removeFromSuperlayer()
      host.removeFromSuperview()
      if mixWithOthers && !isPipActive && !autoPipEnabled {
        configureAudioSession(active: false)
      }
      result(false)
      return
    }
    controller.delegate = self

    pipHostView = host
    pipPlayer = player
    pipPlayerLayer = layer
    pipController = controller
    pipAutoStartPending = true
    pipStarting = false
    pipDidStart = false
    pipDesiredMuted = muted
    pipDesiredPlaying = isPlaying
    pipDesiredSpeed = speed
    pipDesiredLive = isLive

    var completed = false
    let finish: (Bool) -> Void = { [weak self] ok in
      guard !completed else { return }
      completed = true
      self?.pipStartCompletion = nil
      result(ok)
    }
    // Retained on self so didStart / failedToStart / cleanupPip resolves the
    // Dart future exactly once.
    pipStartCompletion = finish

    let timeout = DispatchWorkItem { [weak self] in
      guard let self = self, self.pipAutoStartPending, !self.pipDidStart else { return }
      self.cleanupPip(notifyFlutter: false)
    }
    pipStartTimeoutWork = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: timeout)

    let triggerStart: () -> Void = { [weak self] in
      guard let self = self,
            self.pipAutoStartPending,
            let ctrl = self.pipController,
            let activePlayer = self.pipPlayer else { return }
      self.pipAutoStartPending = false
      self.pipStarting = true
      self.pipPossibleObservation?.invalidate()
      self.pipPossibleObservation = nil
      self.pipStartTimeoutWork?.cancel()
      let startTimeout = DispatchWorkItem { [weak self] in
        guard let self = self, self.pipStarting, !self.pipDidStart else { return }
        self.cleanupPip(notifyFlutter: false)
      }
      self.pipStartTimeoutWork = startTimeout
      DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: startTimeout)
      if self.pipDesiredPlaying {
        activePlayer.isMuted = true
        if self.pipDesiredLive {
          activePlayer.play()
        } else {
          activePlayer.playImmediately(atRate: max(0.5, self.pipDesiredSpeed))
        }
      }
      ctrl.startPictureInPicture()
    }

    if controller.isPictureInPicturePossible {
      triggerStart()
    } else {
      pipPossibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) {
        [weak self] ctrl, change in
        guard let self = self, self.pipAutoStartPending, change.newValue == true else { return }
        DispatchQueue.main.async {
          guard self.pipAutoStartPending, ctrl === self.pipController else { return }
          triggerStart()
        }
      }
    }
  }

  private func cleanupPip(notifyFlutter: Bool) {
    pipStartTimeoutWork?.cancel()
    pipStartTimeoutWork = nil
    pipAutoStartPending = false
    pipStarting = false
    pipDidStart = false
    pipPossibleObservation?.invalidate()
    pipPossibleObservation = nil

    let posMs = Int(((pipPlayer?.currentTime().seconds).flatMap { $0.isFinite ? $0 : nil } ?? 0) * 1000)
    let playing = (pipPlayer?.rate ?? 0) > 0.01

    pipPlayer?.pause()
    pipPlayerLayer?.player = nil
    pipPlayer = nil
    pipPlayerLayer?.removeFromSuperlayer()
    pipPlayerLayer = nil
    pipHostView?.removeFromSuperview()
    pipHostView = nil
    pipController?.delegate = nil
    pipController = nil

    if let pending = pipStartCompletion {
      pipStartCompletion = nil
      pending(false)
    }

    if mixWithOthers && !isPipActive && !autoPipEnabled {
      configureAudioSession(active: false)
    }

    if notifyFlutter {
      channel?.invokeMethod("onPipChanged", arguments: false)
      sendRemoteCommand("pipRestored", extra: [
        "positionMs": posMs,
        "isPlaying": playing,
      ])
    }
  }

  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if pictureInPictureController === self.autoPipController {
        self.autoPipPlayer?.preventsDisplaySleepDuringVideoPlayback = true
      }
    }
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if pictureInPictureController === self.autoPipController {
        self.autoPipPlayer?.preventsDisplaySleepDuringVideoPlayback = true
        self.channel?.invokeMethod("onPipChanged", arguments: true)
        return
      }
      guard pictureInPictureController === self.pipController else { return }
      self.pipAutoStartPending = false
      self.pipStarting = false
      self.pipDidStart = true
      self.pipStartTimeoutWork?.cancel()
      self.pipStartTimeoutWork = nil
      self.pipPlayer?.isMuted = self.pipDesiredMuted
      if self.pipDesiredPlaying, let player = self.pipPlayer, player.rate == 0 {
        if self.pipDesiredLive {
          player.play()
        } else {
          player.playImmediately(atRate: max(0.5, self.pipDesiredSpeed))
        }
      }
      if let completion = self.pipStartCompletion {
        self.pipStartCompletion = nil
        completion(true)
      }
      self.channel?.invokeMethod("onPipChanged", arguments: true)
    }
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if pictureInPictureController === self.autoPipController {
        self.autoPipPlayer?.preventsDisplaySleepDuringVideoPlayback = false
        self.channel?.invokeMethod("onPipChanged", arguments: false)
        if !self.autoPipEnabled {
          self.cleanupAutoPip()
        }
        if self.mixWithOthers && !self.isPipActive && !self.autoPipEnabled {
          self.configureAudioSession(active: false)
        }
        return
      }
      guard pictureInPictureController === self.pipController else { return }
      self.cleanupPip(notifyFlutter: true)
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if pictureInPictureController === self.autoPipController {
        self.autoPipPlayer?.preventsDisplaySleepDuringVideoPlayback = false
        self.channel?.invokeMethod("onPipChanged", arguments: false)
        return
      }
      guard pictureInPictureController === self.pipController else { return }
      let hadStarted = self.pipDidStart
      self.cleanupPip(notifyFlutter: hadStarted)
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
  ) {
    completionHandler(true)
  }
}
