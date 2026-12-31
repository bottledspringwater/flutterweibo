import Foundation
import Flutter
import UIKit
import SwiftUI
import Translation
import UserNotifications
import BackgroundTasks
import workmanager_apple
import Photos
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let messageRefreshIdentifier = "com.flutterweibo.app.messageRefresh"
  private static let backgroundRefreshEnabledKey = "com.flutterweibo.app.backgroundRefreshEnabled"
  private var backgroundRefreshEnabled: Bool {
    get { UserDefaults.standard.bool(forKey: Self.backgroundRefreshEnabledKey) }
    set { UserDefaults.standard.set(newValue, forKey: Self.backgroundRefreshEnabledKey) }
  }

  func submitMessageRefresh() {
    guard backgroundRefreshEnabled else { return }
    BGTaskScheduler.shared.getPendingTaskRequests { requests in
      guard !requests.contains(where: { $0.identifier == Self.messageRefreshIdentifier }) else {
        return
      }
      let request = BGAppRefreshTaskRequest(identifier: Self.messageRefreshIdentifier)
      request.earliestBeginDate = Date(timeIntervalSinceNow: 900)
      do {
        try BGTaskScheduler.shared.submit(request)
      } catch {
        // Background refresh can be unavailable in system settings or on a simulator.
      }
    }
  }

  private let audioRecorder = AudioRecorder()
  private let mediaPlayback = MediaPlaybackController()
  private let imageVision = ImageVision()
  private let photoCompressor = PhotoCompressor()
  private let nativeHttp = NativeHttpBridge()
  private let cloudBackup = CloudBackup()
  private let livePhotoSaver = LivePhotoSaver()
  private lazy var chatFiles = ChatFiles(presenter: {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
  })

  override func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    return mediaPlayback.supportedInterfaceOrientations(for: window)
  }

  private func excludeApplicationSupportFromBackup(
      cacheSubdirs: [String] = []) throws -> URL {
    var support = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try support.setResourceValues(values)
    for name in cacheSubdirs {
      var cache = support.appendingPathComponent(name, isDirectory: true)
      try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
      try cache.setResourceValues(values)
    }
    return support
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    try? _ = excludeApplicationSupportFromBackup()
    if let url = launchOptions?[.url] as? URL {
      SystemEntryBridge.shared.open(url)
    }
    if let item = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
      SystemEntryBridge.shared.shortcut(item)
    }
    NativeDiagnostics.shared.start()
    UNUserNotificationCenter.current().delegate = self
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: Self.messageRefreshIdentifier,
      earliestBeginInSeconds: NSNumber(value: 900))
    WorkmanagerPlugin.registerLaunchHandlers()
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    return launchOptions?[.shortcutItem] == nil && launched
  }

  override func application(_ app: UIApplication, open url: URL,
                            options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    SystemEntryBridge.shared.open(url) || super.application(app, open: url, options: options)
  }

  override func application(_ application: UIApplication, continue userActivity: NSUserActivity,
                            restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
    SystemEntryBridge.shared.browse(userActivity) ||
      super.application(application, continue: userActivity, restorationHandler: restorationHandler)
  }

  override func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem,
                            completionHandler: @escaping (Bool) -> Void) {
    completionHandler(SystemEntryBridge.shared.shortcut(shortcutItem))
  }

  private var pluginsRegistered = false

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let finish = once(completionHandler)
    if pluginsRegistered {
      super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: finish)
    }
    finish([])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    NotificationTapBridge.shared.record(response)
    let complete = once { (_: Void) in completionHandler() }
    let finish = { complete(()) }
    if pluginsRegistered {
      super.userNotificationCenter(center, didReceive: response, withCompletionHandler: finish)
    }
    finish()
  }

  // A plugin may finish synchronously, after our fallback, or never.
  private func once<T>(_ handler: @escaping (T) -> Void) -> (T) -> Void {
    let lock = NSLock()
    var pending: ((T) -> Void)? = handler
    return { value in
      lock.lock()
      let callback = pending
      pending = nil
      lock.unlock()
      callback?(value)
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    pluginsRegistered = true
    SystemEntryBridge.shared.register(engineBridge.applicationRegistrar.messenger())
    NativeDiagnostics.shared.register(messenger: engineBridge.applicationRegistrar.messenger())
    chatFiles.register(messenger: engineBridge.applicationRegistrar.messenger())
    cloudBackup.register(messenger: engineBridge.applicationRegistrar.messenger())
    imageVision.register(messenger: engineBridge.applicationRegistrar.messenger())
    photoCompressor.register(messenger: engineBridge.applicationRegistrar.messenger())
    nativeHttp.register(messenger: engineBridge.applicationRegistrar.messenger())
    audioRecorder.register(messenger: engineBridge.applicationRegistrar.messenger())
    mediaPlayback.register(messenger: engineBridge.applicationRegistrar.messenger())
    let translation = FlutterMethodChannel(
      name: "weibo/translation",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    translation.setMethodCallHandler { call, result in
      guard call.method == "translate" else { result(FlutterMethodNotImplemented); return }
      guard #available(iOS 17.4, *),
            let text = call.arguments as? String, !text.isEmpty,
            let root = UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene })
              .filter({ $0.activationState == .foregroundActive })
              .flatMap({ $0.windows })
              .first(where: { $0.isKeyWindow })?.rootViewController,
            root.viewIfLoaded?.window != nil,
            root.presentedViewController == nil else {
        result(false)
        return
      }
      let host = UIHostingController(rootView: SystemTranslationPresentation(text: text))
      host.rootView.onDismiss = { [weak host] in host?.dismiss(animated: false) }
      host.modalPresentationStyle = .overFullScreen
      host.view.backgroundColor = .clear
      root.present(host, animated: false) { result(true) }
    }
    let notificationSettings = FlutterMethodChannel(
      name: "weibo/notification_settings",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    NotificationTapBridge.shared.attach(notificationSettings)
    notificationSettings.setMethodCallHandler { [weak self] call, result in
      if call.method == "setBackgroundRefreshEnabled" {
        let enabled = call.arguments as? Bool ?? false
        self?.backgroundRefreshEnabled = enabled
        if !enabled {
          BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.messageRefreshIdentifier)
        }
        result(nil)
        return
      }
      if call.method == "isScheduled" {
        BGTaskScheduler.shared.getPendingTaskRequests { requests in
          DispatchQueue.main.async {
            result(requests.contains { $0.identifier == AppDelegate.messageRefreshIdentifier })
          }
        }
        return
      }
      if call.method == "consumeLaunchTapPayload" {
        result(NotificationTapBridge.shared.consumeInitialPayload())
        return
      }
      guard call.method == "open" else { result(FlutterMethodNotImplemented); return }
      guard let url = URL(string: UIApplication.openSettingsURLString) else { result(nil); return }
      UIApplication.shared.open(url) { _ in result(nil) }
    }
    let offlineStorage = FlutterMethodChannel(
      name: "weibo/offline_storage",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    offlineStorage.setMethodCallHandler { [weak self] call, result in
      guard call.method == "excludeCacheFromBackup" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self else {
        result(FlutterError(code: "offline_storage", message: nil, details: nil))
        return
      }
      do {
        _ = try self.excludeApplicationSupportFromBackup(cacheSubdirs: ["reading-v1", "offline-v2"])
        result(nil)
      } catch {
        result(FlutterError(code: "offline_storage", message: nil, details: nil))
      }
    }
    let mediaSave = FlutterMethodChannel(
      name: "weibo/media_save",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    mediaSave.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "save_failed", message: nil, details: nil))
        return
      }
      if call.method == "releaseLivePhoto" {
        if let args = call.arguments as? [String: String], let directory = args["directory"] {
          self.livePhotoSaver.release(directory: directory)
        }
        result(nil)
        return
      }
      if call.method == "shareLivePhoto" {
        guard let args = call.arguments as? [String: Any],
              let imagePath = args["imagePath"] as? String,
              let videoPath = args["videoPath"] as? String,
              let image = Self.cachedMediaFile(imagePath, video: false),
              let video = Self.cachedMediaFile(videoPath, video: true) else {
          result(FlutterError(code: "invalid_media", message: nil, details: nil))
          return
        }
        self.livePhotoSaver.share(imagePath: image.path, videoPath: video.path,
                                   origin: args["origin"] as? [String: Double], result: result)
        return
      }
      if call.method == "saveLivePhoto" || call.method == "prepareLivePhoto" {
        guard let args = call.arguments as? [String: String],
              let imagePath = args["imagePath"], let videoPath = args["videoPath"],
              let image = Self.cachedMediaFile(imagePath, video: false),
              let video = Self.cachedMediaFile(videoPath, video: true),
              image != video,
              image.deletingLastPathComponent() == video.deletingLastPathComponent() else {
          result(FlutterError(code: "invalid_media", message: nil, details: nil))
          return
        }
        if call.method == "prepareLivePhoto" {
          self.livePhotoSaver.prepare(imagePath: image.path, videoPath: video.path, result: result)
        } else {
          self.livePhotoSaver.save(imagePath: image.path, videoPath: video.path, result: result)
        }
        return
      }
      guard call.method == "save" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: String],
            let path = args["path"], let mime = args["mime"],
            Self.mediaTypes.contains(mime),
            let source = Self.cachedMediaFile(path, video: mime.hasPrefix("video/")) else {
        result(FlutterError(code: "invalid_media", message: nil, details: nil))
        return
      }
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async {
            result(FlutterError(code: "photos_permission", message: nil, details: nil))
          }
          return
        }
        PHPhotoLibrary.shared().performChanges {
          let request = PHAssetCreationRequest.forAsset()
          let type: PHAssetResourceType = mime.hasPrefix("video/") ? .video : .photo
          request.addResource(with: type, fileURL: source, options: nil)
        } completionHandler: { success, _ in
          DispatchQueue.main.async {
            if success {
              result(nil)
            } else {
              result(FlutterError(code: "save_failed", message: nil, details: nil))
            }
          }
        }
      }
    }
    let deviceInfo = FlutterMethodChannel(
      name: "weibo/device_info",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    deviceInfo.setMethodCallHandler { call, result in
      switch call.method {
      case "timezone":
        let identifier = TimeZone.current.identifier
        let valid = identifier == "UTC" || identifier == "GMT"
          || TimeZone.knownTimeZoneIdentifiers.contains(identifier)
        result(valid ? identifier : "")
      case "longPressTimeoutMs":
        let ms = Int((UILongPressGestureRecognizer().minimumPressDuration * 1000.0).rounded())
        result(ms)
      case "displayCornerRadiusDp":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static let mediaTypes: Set<String> = [
    "image/jpeg", "image/png", "image/gif", "image/webp", "image/heic",
    "video/mp4", "video/quicktime",
  ]

  private static func cachedMediaFile(_ path: String, video: Bool) -> URL? {
    guard path.hasPrefix("/") else { return nil }
    let manager = FileManager.default
    let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
    let roots = [manager.temporaryDirectory] + manager.urls(for: .cachesDirectory, in: .userDomainMask)
    guard roots.contains(where: {
      file.path.hasPrefix($0.resolvingSymlinksInPath().standardizedFileURL.path + "/")
    }), let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
       values.isRegularFile == true, let size = values.fileSize,
       size > 0, size <= (video ? 256 : 64) * 1024 * 1024 else { return nil }
    return file
  }

}

// Builds both resources before Photos sees them. A successful result means Photos
// accepted an actual Live Photo pair; a still-only fallback is never reported.
private enum LivePhotoSaveError: Error {
  case invalidMedia, unsupported, preparation(String)
}

private final class LivePhotoSaver {
  private let queue = DispatchQueue(label: "weibo.live-photo.prepare", qos: .userInitiated)

  private struct PreparedPair {
    let image: URL
    let video: URL
    let photo: PHLivePhoto
  }

  private var prepared: [String: PreparedPair] = [:]

  func release(directory: String) {
    let path = URL(fileURLWithPath: directory).resolvingSymlinksInPath().standardizedFileURL.path
    prepared.removeValue(forKey: path)
  }

  // Preparation resolves the Photos object before returning to Dart. The final
  // account/cancellation check therefore immediately precedes presentation.
  func share(imagePath: String, videoPath: String, origin: [String: Double]?,
             result: @escaping FlutterResult) {
    let image = URL(fileURLWithPath: imagePath)
    let video = URL(fileURLWithPath: videoPath)
    let directory = image.deletingLastPathComponent().path
    guard let pair = prepared[directory], pair.image == image, pair.video == video else {
      result(FlutterError(code: "live_photo_failed", message: nil, details: nil))
      return
    }
    var parent = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
    while let presented = parent?.presentedViewController { parent = presented }
    guard let parent = parent, parent.viewIfLoaded?.window != nil else {
      result(FlutterError(code: "share_unavailable", message: nil, details: nil))
      return
    }
    // PHLivePhoto is a display/reading object, not a public item-provider writer.
    // Export the two validated resources together, retaining their shared asset
    // identity. Passing the display object can silently flatten it to UIImage.
    prepared.removeValue(forKey: directory)
    let resources = [pair.image, pair.video]
    let controller = UIActivityViewController(activityItems: resources, applicationActivities: nil)
    controller.completionWithItemsHandler = { _, _, _, error in
      if error != nil { result(FlutterError(code: "share_failed", message: nil, details: nil)) }
      else { result(nil) }
    }
    if let popover = controller.popoverPresentationController {
      popover.sourceView = parent.view
      if let origin = origin, let x = origin["x"], let y = origin["y"],
         let width = origin["width"], let height = origin["height"], width > 0, height > 0 {
        popover.sourceRect = parent.view.convert(CGRect(x: x, y: y, width: width, height: height), from: nil)
      } else {
        popover.sourceRect = CGRect(x: parent.view.bounds.midX, y: parent.view.bounds.midY, width: 1, height: 1)
        popover.permittedArrowDirections = []
      }
    }
    parent.present(controller, animated: true)
  }

  func prepare(imagePath: String, videoPath: String, result: @escaping FlutterResult) {
    // Keep outputs under Dart's temporary lease so all paths survive through
    // activity completion and are cleaned together on cancellation or failure.
    let directory = URL(fileURLWithPath: imagePath).deletingLastPathComponent()
    queue.async {
      let identifier = UUID().uuidString
      let imageURL = directory.appendingPathComponent("paired-\(identifier).jpg")
      let videoURL = directory.appendingPathComponent("paired-\(identifier).mov")
      func failure() {
        try? FileManager.default.removeItem(at: imageURL)
        try? FileManager.default.removeItem(at: videoURL)
        DispatchQueue.main.async { result(FlutterError(code: "live_photo_failed", message: nil, details: nil)) }
      }
      do {
        try self.prepareImage(URL(fileURLWithPath: imagePath), output: imageURL, identifier: identifier)
        try self.prepareVideo(URL(fileURLWithPath: videoPath), output: videoURL, identifier: identifier) { error in
          if error != nil {
            failure()
            return
          }
          self.decodePair(image: imageURL, video: videoURL) { livePhoto in
            guard let livePhoto = livePhoto else {
              failure()
              return
            }
            self.prepared[directory.path] = PreparedPair(image: imageURL, video: videoURL, photo: livePhoto)
            result(["kind": "livePhoto", "imagePath": imageURL.path, "videoPath": videoURL.path])
          }
        }
      } catch {
        failure()
      }
    }
  }

  private func decodePair(image: URL, video: URL, completion: @escaping (PHLivePhoto?) -> Void) {
    DispatchQueue.main.async {
      var finished = false
      let request = PHLivePhoto.request(withResourceFileURLs: [image, video], placeholderImage: nil,
                                        targetSize: .zero, contentMode: .aspectFit) { photo, info in
        if (info[PHLivePhotoInfoIsDegradedKey] as? Bool) == true { return }
        DispatchQueue.main.async {
          guard !finished else { return }
          finished = true
          completion(photo)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
        guard !finished else { return }
        finished = true
        PHLivePhoto.cancelRequest(withRequestID: request)
        completion(nil)
      }
    }
  }

  func save(imagePath: String, videoPath: String, result: @escaping FlutterResult) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async {
          result(FlutterError(code: "photos_permission", message: nil, details: nil))
        }
        return
      }
      self.queue.async {
        let directory = FileManager.default.temporaryDirectory
          .appendingPathComponent("weibo-live-\(UUID().uuidString)", isDirectory: true)
        do {
          try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
          let imageURL = directory.appendingPathComponent("photo.jpg")
          let videoURL = directory.appendingPathComponent("paired.mov")
          let identifier = UUID().uuidString
          try self.prepareImage(URL(fileURLWithPath: imagePath), output: imageURL, identifier: identifier)
          try self.prepareVideo(URL(fileURLWithPath: videoPath), output: videoURL, identifier: identifier) { error in
            if let error = error {
              self.complete(result, directory: directory, error: error)
              return
            }
            // Photos' own decoder checks identity and the timed metadata track
            // before the two resources are committed atomically to the library.
            self.decodePair(image: imageURL, video: videoURL) { livePhoto in
              guard livePhoto != nil else {
                self.complete(result, directory: directory,
                              error: LivePhotoSaveError.preparation("Photos could not decode the Live Photo pair"))
                return
              }
              PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: imageURL, options: nil)
                request.addResource(with: .pairedVideo, fileURL: videoURL, options: nil)
              } completionHandler: { success, error in
                self.complete(result, directory: directory,
                              error: success ? nil : (error ?? LivePhotoSaveError.preparation("Photos rejected the pair")))
              }
            }
          }
        } catch {
          self.complete(result, directory: directory, error: error)
        }
      }
    }
  }

  private func complete(_ result: @escaping FlutterResult, directory: URL, error: Error?) {
    try? FileManager.default.removeItem(at: directory)
    DispatchQueue.main.async {
      if let error = error {
        let code: String
        switch error {
        case LivePhotoSaveError.invalidMedia: code = "invalid_media"
        case LivePhotoSaveError.unsupported: code = "live_photo_unsupported"
        default: code = "live_photo_failed"
        }
        result(FlutterError(code: code, message: nil, details: nil))
      } else {
        result("livePhoto")
      }
    }
  }

  private func prepareImage(_ sourceURL: URL, output: URL, identifier: String) throws {
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          CGImageSourceGetCount(source) >= 1 else { throw LivePhotoSaveError.invalidMedia }
    guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
      else { throw LivePhotoSaveError.unsupported }
    var properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
    var maker = properties[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any] ?? [:]
    maker["17"] = identifier
    properties[kCGImagePropertyMakerAppleDictionary as String] = maker
    let sourceType = CGImageSourceGetType(source) as String?
    if sourceType == UTType.jpeg.identifier {
      CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
    } else {
      guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw LivePhotoSaveError.invalidMedia
      }
      properties[kCGImageDestinationLossyCompressionQuality as String] = 0.95
      CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
    }
    guard CGImageDestinationFinalize(destination) else {
      throw LivePhotoSaveError.preparation("Unable to encode the paired still image")
    }
  }

  private func prepareVideo(_ sourceURL: URL, output: URL, identifier: String,
                            completion: @escaping (Error?) -> Void) throws {
    func fallbackToTranscode() {
      try? FileManager.default.removeItem(at: output)
      do {
        try self.writePairedVideo(sourceURL, output: output, identifier: identifier,
                                  transcode: true, completion: completion)
      } catch {
        completion(error)
      }
    }
    do {
      try writePairedVideo(sourceURL, output: output, identifier: identifier, transcode: false) { error in
        if error != nil {
          fallbackToTranscode()
        } else {
          completion(nil)
        }
      }
    } catch {
      fallbackToTranscode()
    }
  }

  private func writePairedVideo(_ sourceURL: URL, output: URL, identifier: String,
                                transcode: Bool,
                                completion: @escaping (Error?) -> Void) throws {
    let asset = AVURLAsset(url: sourceURL)
    guard let videoTrack = asset.tracks(withMediaType: .video).first,
          asset.duration.isNumeric, CMTimeGetSeconds(asset.duration) > 0 else {
      throw LivePhotoSaveError.invalidMedia
    }
    let reader = try AVAssetReader(asset: asset)
    let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
    let identity = AVMutableMetadataItem()
    identity.identifier = .quickTimeMetadataContentIdentifier
    identity.value = identifier as NSString
    identity.dataType = kCMMetadataBaseDataType_UTF8 as String
    writer.metadata = [identity]
    var transfers: [(AVAssetReaderTrackOutput, AVAssetWriterInput)] = []
    for track in [videoTrack] + asset.tracks(withMediaType: .audio).prefix(1) {
      let source: AVAssetReaderTrackOutput
      let destination: AVAssetWriterInput
      if transcode {
        if track.mediaType == .video {
          source = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
          ])
          let natural = track.naturalSize
          let width = max(16, Int(round(abs(natural.width))) & ~1)
          let height = max(16, Int(round(abs(natural.height))) & ~1)
          destination = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
          ])
          destination.transform = track.preferredTransform
        } else {
          source = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM
          ])
          var channels = 2
          if let desc = track.formatDescriptions.first {
            let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc as! CMAudioFormatDescription)
            if let ch = asbd?.pointee.mChannelsPerFrame, ch == 1 || ch == 2 {
              channels = Int(ch)
            }
          }
          destination = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: 128000,
          ])
        }
      } else {
        source = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        let format = track.formatDescriptions.first.map { $0 as! CMFormatDescription }
        destination = AVAssetWriterInput(mediaType: track.mediaType, outputSettings: nil, sourceFormatHint: format)
        if track.mediaType == .video { destination.transform = track.preferredTransform }
      }
      source.alwaysCopiesSampleData = false
      if !reader.canAdd(source) || !writer.canAdd(destination) {
        if track.mediaType == .audio && transcode {
          // Drop an incompatible audio track rather than rejecting the Live Photo.
          continue
        }
        throw LivePhotoSaveError.unsupported
      }
      reader.add(source)
      writer.add(destination)
      transfers.append((source, destination))
    }
    let metadataKey = "mdta/com.apple.quicktime.still-image-time"
    var format: CMMetadataFormatDescription?
    let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
      allocator: kCFAllocatorDefault, metadataType: kCMMetadataFormatType_Boxed,
      metadataSpecifications: [[
        kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: metadataKey,
        kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String
      ]] as CFArray, formatDescriptionOut: &format)
    guard status == noErr, let format = format else { throw LivePhotoSaveError.unsupported }
    let metadataInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
    guard writer.canAdd(metadataInput) else { throw LivePhotoSaveError.unsupported }
    writer.add(metadataInput)
    let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)
    guard writer.startWriting() else { throw writer.error ?? LivePhotoSaveError.unsupported }
    writer.startSession(atSourceTime: .zero)
    guard reader.startReading() else {
      writer.cancelWriting()
      throw reader.error ?? LivePhotoSaveError.unsupported
    }
    let marker = AVMutableMetadataItem()
    marker.keySpace = .quickTimeMetadata
    marker.key = "com.apple.quicktime.still-image-time" as NSString
    marker.value = NSNumber(value: Int8(0))
    marker.dataType = kCMMetadataBaseDataType_SInt8 as String
    let markerTime = CMTimeMultiplyByFloat64(asset.duration, multiplier: 0.5)
    guard adaptor.append(AVTimedMetadataGroup(items: [marker], timeRange: CMTimeRange(
      start: markerTime, duration: CMTime(value: 1, timescale: 600)))) else {
      reader.cancelReading()
      writer.cancelWriting()
      throw writer.error ?? LivePhotoSaveError.preparation("Unable to write the still-image-time track")
    }
    metadataInput.markAsFinished()
    // Serialize the track pumps so an error can cancel both streams exactly
    // once, including the stream waiting for writer backpressure to clear.
    var finishedTracks = 0
    var completed = false
    func fail(_ error: Error) {
      guard !completed else { return }
      completed = true
      reader.cancelReading()
      writer.cancelWriting()
      completion(error)
    }
    queue.asyncAfter(deadline: .now() + 120) {
      if !completed { fail(LivePhotoSaveError.preparation("Live Photo preparation timed out")) }
    }
    for (source, destination) in transfers {
      var finished = false
      destination.requestMediaDataWhenReady(on: queue) {
        guard !completed else { return }
        while destination.isReadyForMoreMediaData && !finished {
          if let sample = source.copyNextSampleBuffer() {
            guard destination.append(sample) else {
              fail(writer.error ?? LivePhotoSaveError.preparation("Unable to copy video samples"))
              return
            }
          } else {
            finished = true
            destination.markAsFinished()
            finishedTracks += 1
            if reader.status == .failed {
              fail(reader.error ?? LivePhotoSaveError.unsupported)
              return
            }
            if finishedTracks == transfers.count {
              writer.finishWriting {
                self.queue.async {
                  guard !completed else { return }
                  completed = true
                  completion(writer.status == .completed ? nil : (writer.error ?? LivePhotoSaveError.unsupported))
                }
              }
            }
          }
        }
      }
    }
  }
}

@available(iOS 17.4, *)
private struct SystemTranslationPresentation: View {
  let text: String
  var onDismiss: () -> Void = {}
  @State private var presented = false

  var body: some View {
    Color.clear
      .frame(width: 1, height: 1)
      .translationPresentation(isPresented: $presented, text: text)
      .onAppear { presented = true }
      .onChange(of: presented) { _, showing in
        if !showing { onDismiss() }
      }
  }
}
