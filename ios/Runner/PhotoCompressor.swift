import CoreGraphics
import Flutter
import Foundation
import ImageIO
import UniformTypeIdentifiers

final class PhotoCompressor {
  private let worker = DispatchQueue(label: "weibo.photo-compress", qos: .userInitiated)

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "weibo/photo_compress", binaryMessenger: messenger)
      .setMethodCallHandler { [worker = self.worker] call, reply in
        guard call.method == "compressVisualLossless" else {
          reply(FlutterMethodNotImplemented)
          return
        }
        worker.async {
          let result: Any
          do {
            result = try Self.compress(call.arguments)
          } catch {
            result = FlutterError(code: "photo_compression_failed", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { reply(result) }
        }
      }
  }

  private static func canonicalURL(_ url: URL, manager: FileManager) throws -> URL {
    if manager.fileExists(atPath: url.path) {
      return url.resolvingSymlinksInPath()
    }
    // Resolve the existing ancestors of destinations that have yet to be created.
    guard url.path != "/",
          (try? manager.destinationOfSymbolicLink(atPath: url.path)) == nil else {
      throw CocoaError(.fileWriteNoPermission)
    }
    return try canonicalURL(url.deletingLastPathComponent(), manager: manager)
      .appendingPathComponent(url.lastPathComponent)
  }

  private static func checkedURL(_ value: Any?, manager: FileManager) throws -> URL {
    guard let path = value as? String, path.hasPrefix("/"), !path.contains("\0") else {
      throw CocoaError(.fileReadNoPermission)
    }
    let url = try canonicalURL(URL(fileURLWithPath: path).standardizedFileURL, manager: manager)
    let roots = [manager.temporaryDirectory]
      + manager.urls(for: .cachesDirectory, in: .userDomainMask)
      + manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      + manager.urls(for: .documentDirectory, in: .userDomainMask)
    guard roots.contains(where: {
      let root = (try? canonicalURL($0.standardizedFileURL, manager: manager))?.path
      return root.map { url.path.hasPrefix($0 + "/") } ?? false
    }) else { throw CocoaError(.fileReadNoPermission) }
    return url
  }

  private static func compress(_ raw: Any?) throws -> [String: Any] {
    guard let args = raw as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
    let manager = FileManager.default
    let source = try checkedURL(args["path"], manager: manager)
    let output = try checkedURL(args["outputPath"], manager: manager)
    let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, (values.fileSize ?? 0) > 0, source.path != output.path else {
      throw CocoaError(.fileReadCorruptFile)
    }
    if manager.fileExists(atPath: output.path),
       try output.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile != true {
      throw CocoaError(.fileWriteNoPermission)
    }
    try manager.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    let maxLongEdge = args["maxLongEdge"] as? Int ?? 2560
    let longImageShortEdge = args["longImageShortEdge"] as? Int ?? 1440
    let longImageMaxEdge = args["longImageMaxEdge"] as? Int ?? 8192
    let targetBytes = args["targetBytes"] as? Int ?? 4718592
    guard min(maxLongEdge, longImageShortEdge, longImageMaxEdge, targetBytes) > 0,
          let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int,
          let height = props[kCGImagePropertyPixelHeight] as? Int,
          width > 0, height > 0 else { throw CocoaError(.fileReadCorruptFile) }

    // These bounds are independent of the axis flipped by EXIF orientation.
    let short = Double(min(width, height))
    let long = Double(max(width, height))
    let scale = long / short >= 2.5
      ? min(1, Double(longImageShortEdge) / short, Double(longImageMaxEdge) / long)
      : min(1, Double(maxLongEdge) / long)
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: max(1, Int((long * scale).rounded(.down))),
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard var image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary)
    else { throw CocoaError(.fileReadCorruptFile) }
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast:
      break
    default:
      image = try renderOpaque(image, width: image.width, height: image.height)
    }

    var encoded = Data()
    for pass in 0...2 {
      for quality in [0.90, 0.84, 0.78, 0.70] {
        encoded = try encodeJPEG(image, quality: quality)
        if encoded.count < targetBytes { break }
      }
      if encoded.count < targetBytes || pass == 2 { break }
      let w = max(1, Int((Double(image.width) * 0.8).rounded()))
      let h = max(1, Int((Double(image.height) * 0.8).rounded()))
      if w == image.width && h == image.height { break }
      image = try renderOpaque(image, width: w, height: h)
    }
    try encoded.write(to: output, options: .atomic)
    return [
      "path": output.path, "bytes": encoded.count,
      "width": image.width, "height": image.height, "format": "jpg",
    ]
  }

  private static func renderOpaque(_ image: CGImage, width: Int, height: Int) throws -> CGImage {
    let colorSpace = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
      ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(bounds)
    context.interpolationQuality = .high
    context.draw(image, in: bounds)
    guard let result = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return result
  }

  private static func encodeJPEG(_ image: CGImage, quality: Double) throws -> Data {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
      data, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, image, [
      kCGImageDestinationLossyCompressionQuality: quality
    ] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
  }
}
