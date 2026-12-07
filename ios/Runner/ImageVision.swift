import Flutter
import Foundation
import Vision

final class ImageVision {
  private let worker = DispatchQueue(label: "weibo.image-vision", qos: .userInitiated)

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "weibo/image_vision", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, reply in
        guard call.method == "scanBarcodes" || call.method == "recognizeText" else {
          reply(FlutterMethodNotImplemented)
          return
        }
        guard let self = self else {
          reply(FlutterError(code: "vision_unavailable", message: nil, details: nil))
          return
        }
        self.worker.async {
          let result: Any
          do {
            let image = try Self.cachedImage(call.arguments)
            let handler = VNImageRequestHandler(url: image, options: [:])
            if call.method == "scanBarcodes" {
              let request = VNDetectBarcodesRequest()
              try handler.perform([request])
              result = Array((request.results ?? []).compactMap(\.payloadStringValue).prefix(20))
            } else {
              let request = VNRecognizeTextRequest()
              request.recognitionLevel = .accurate
              let supported = try request.supportedRecognitionLanguages()
              let desired = ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]
                .filter { supported.contains($0) }
              if !desired.isEmpty { request.recognitionLanguages = desired }
              request.usesLanguageCorrection = true
              try handler.perform([request])
              result = String((request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n").prefix(60000))
            }
          } catch {
            result = FlutterError(code: "vision_failed", message: nil, details: nil)
          }
          DispatchQueue.main.async { reply(result) }
        }
      }
  }

  private static func cachedImage(_ raw: Any?) throws -> URL {
    let manager = FileManager.default
    guard let args = raw as? [String: Any], let path = args["path"] as? String,
          path.hasPrefix("/"), !path.contains("\0") else { throw CocoaError(.fileReadNoPermission) }
    let file = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    let roots = [manager.temporaryDirectory] + manager.urls(for: .cachesDirectory, in: .userDomainMask)
    guard roots.contains(where: {
      let root = $0.standardizedFileURL.resolvingSymlinksInPath().path
      return file.path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }) else { throw CocoaError(.fileReadNoPermission) }
    let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, let size = values.fileSize,
          size > 0, size <= 64 * 1024 * 1024 else { throw CocoaError(.fileReadCorruptFile) }
    return file
  }
}
