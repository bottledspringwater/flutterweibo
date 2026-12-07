import Flutter
import Foundation

final class CloudBackup {
  private let queue = DispatchQueue(label: "weibo.cloud-backup", qos: .userInitiated)
  private let manager = FileManager.default
  private static let limit = 2 * 1024 * 1024

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "weibo/cloud_backup", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, reply in
        guard let self = self else {
          reply(FlutterError(code: "cloud_unavailable", message: nil, details: nil))
          return
        }
        self.queue.async {
          let value = self.handle(call)
          DispatchQueue.main.async { reply(value) }
        }
      }
  }

  private var root: URL? {
    guard manager.ubiquityIdentityToken != nil else { return nil }
    return manager.url(forUbiquityContainerIdentifier: nil)?
      .appendingPathComponent("Documents", isDirectory: true)
      .appendingPathComponent("Backups", isDirectory: true)
  }

  private enum Failure: Error {
    case invalid, downloading
  }

  private func handle(_ call: FlutterMethodCall) -> Any? {
    if call.method == "checkAvailability" { return root != nil }
    guard ["list", "save", "load", "delete"].contains(call.method) else {
      return FlutterMethodNotImplemented
    }
    guard let root = root else {
      return FlutterError(code: "cloud_unavailable", message: nil, details: nil)
    }
    do {
      try manager.createDirectory(at: root, withIntermediateDirectories: true)
      if call.method == "list" { return try list(root) }
      let args = call.arguments as? [String: Any]
      guard let id = args?["id"] as? String, Self.isValidID(id) else {
        throw Failure.invalid
      }
      let file = root.appendingPathComponent(id).appendingPathExtension("json")
      switch call.method {
      case "save":
        guard let text = args?["json"] as? String, !text.isEmpty,
              text.utf8.count <= Self.limit else { throw Failure.invalid }
        try coordinate(file, writing: true) { url in
          guard !self.manager.fileExists(atPath: url.path) else { throw Failure.invalid }
          try Data(text.utf8).write(to: url, options: .atomic)
        }
        return ["id": id, "createdAt": Self.milliseconds(Date())]
      case "load":
        let status = try? file.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
          .ubiquitousItemDownloadingStatus
        if status == .notDownloaded {
          try manager.startDownloadingUbiquitousItem(at: file)
          throw Failure.downloading
        }
        return try coordinate(file, writing: false) { url in
          let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
          guard values.isRegularFile == true, values.isSymbolicLink != true,
                let size = values.fileSize, size > 0, size <= Self.limit else { throw Failure.invalid }
          let input = try FileHandle(forReadingFrom: url)
          defer { try? input.close() }
          guard let data = try input.read(upToCount: Self.limit + 1),
                data.count <= Self.limit,
                let text = String(data: data, encoding: .utf8) else { throw Failure.invalid }
          return text
        }
      case "delete":
        try coordinate(file, writing: true, deleting: true) { try self.manager.removeItem(at: $0) }
        return nil
      default:
        return FlutterMethodNotImplemented
      }
    } catch Failure.downloading {
      return FlutterError(code: "cloud_downloading", message: nil, details: nil)
    } catch Failure.invalid {
      return FlutterError(code: "invalid_backup", message: nil, details: nil)
    } catch {
      return FlutterError(code: "cloud_operation_failed", message: nil, details: nil)
    }
  }

  private func list(_ root: URL) throws -> [[String: Any]] {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd'T'HHmmssSSS'Z'"
    let listing = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [])
    // Some files that are still in iCloud appear as hidden *.icloud placeholders.
    let ids = Set(listing.compactMap { url -> String? in
      var name = url.lastPathComponent
      if name.hasPrefix("."), name.hasSuffix(".icloud") {
        name = String(name.dropFirst().dropLast(7))
      }
      guard name.hasSuffix(".json") else { return nil }
      let id = String(name.dropLast(5))
      return Self.isValidID(id) ? id : nil
    })
    return ids.sorted(by: >).compactMap { id in
      guard let created = formatter.date(from: String(id.prefix(19))) else { return nil }
      return ["id": id, "createdAt": Self.milliseconds(created)]
    }
  }

  private func coordinate<T>(_ file: URL, writing: Bool, deleting: Bool = false,
                             _ body: (URL) throws -> T) throws -> T {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    var error: NSError?
    var outcome: Result<T, Error>?
    let access: (URL) -> Void = { url in outcome = Result { try body(url) } }
    if writing {
      coordinator.coordinate(writingItemAt: file, options: deleting ? .forDeleting : [],
                             error: &error, byAccessor: access)
    } else {
      coordinator.coordinate(readingItemAt: file, options: .withoutChanges,
                             error: &error, byAccessor: access)
    }
    if let error = error { throw error }
    guard let outcome = outcome else { throw Failure.invalid }
    return try outcome.get()
  }

  private static func isValidID(_ id: String) -> Bool {
    id.utf8.count == 28 &&
      id.range(of: "^[0-9]{8}T[0-9]{9}Z-[a-f0-9]{8}$", options: .regularExpression) != nil
  }

  private static func milliseconds(_ date: Date) -> Int64 {
    Int64(date.timeIntervalSince1970 * 1000)
  }
}
