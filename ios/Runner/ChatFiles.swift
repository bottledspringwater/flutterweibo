import Flutter
import Foundation
import UIKit
import UniformTypeIdentifiers

/// Retain one instance for the engine lifetime. All document provider I/O runs
/// off the main thread and only OS-selected URLs are imported.
final class ChatFiles: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let presenter: () -> UIViewController?
  private let worker = DispatchQueue(label: "weibo.chat-files", qos: .userInitiated)
  private var channel: FlutterMethodChannel?
  private var pending: FlutterResult?
  private var exporting = false
  private var importLimit = ChatFiles.maximumBytes
  private var picker: UIDocumentPickerViewController?
  private var exportDirectory: URL?
  private static let maximumBytes = 100 * 1024 * 1024

  init(presenter: @escaping () -> UIViewController?) {
    self.presenter = presenter
    super.init()
  }

  func register(messenger: FlutterBinaryMessenger) {
    channel?.setMethodCallHandler(nil)
    let channel = FlutterMethodChannel(name: "weibo/chat_files", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "document_unavailable", message: nil, details: nil))
        return
      }
      self.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "pick" || call.method == "export" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard pending == nil else {
      result(FlutterError(code: "document_busy", message: nil, details: nil))
      return
    }
    guard let parent = currentPresenter(), parent.viewIfLoaded?.window != nil else {
      result(FlutterError(code: "document_unavailable", message: nil, details: nil))
      return
    }
    if call.method == "pick" {
      pending = result
      exporting = false
      let jsonOnly = (call.arguments as? [String: String])?["type"] == "json"
      importLimit = jsonOnly ? 2 * 1024 * 1024 : Self.maximumBytes
      let types: [UTType] = jsonOnly ? [.json] : [.item]
      show(UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false), on: parent)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String,
          let name = args["name"] as? String else {
      result(FlutterError(code: "invalid_document", message: nil, details: nil))
      return
    }
    pending = result
    exporting = true
    worker.async {
      var directory: URL?
      do {
        let source = try Self.ownedSource(path)
        let created = try Self.makeDirectory()
        directory = created
        let snapshot = created.appendingPathComponent(Self.safeName(name))
        try Self.copyBounded(source, to: snapshot)
        DispatchQueue.main.async {
          self.exportDirectory = created
          guard let presenter = self.currentPresenter(), presenter.viewIfLoaded?.window != nil else {
            self.finish(FlutterError(code: "document_unavailable", message: nil, details: nil))
            return
          }
          self.show(UIDocumentPickerViewController(forExporting: [snapshot], asCopy: true), on: presenter)
        }
      } catch {
        if let directory = directory { try? FileManager.default.removeItem(at: directory) }
        DispatchQueue.main.async { self.finish(Self.flutterError(error)) }
      }
    }
  }

  private func currentPresenter() -> UIViewController? {
    var current = presenter()
    while let presented = current?.presentedViewController, !presented.isBeingDismissed {
      current = presented
    }
    return current
  }

  private func show(_ picker: UIDocumentPickerViewController, on parent: UIViewController) {
    self.picker = picker
    picker.allowsMultipleSelection = false
    picker.delegate = self
    picker.presentationController?.delegate = self
    parent.present(picker, animated: true)
    picker.presentationController?.delegate = self
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard picker === controller else { return }
    finish(exporting ? false : nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard picker === presentationController.presentedViewController else { return }
    finish(exporting ? false : nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard picker === controller else { return }
    picker = nil
    guard let selected = urls.first else {
      finish(exporting ? false : nil)
      return
    }
    // The export delegate fires after the provider has copied the document.
    if exporting {
      finish(true)
      return
    }
    worker.async {
      var directory: URL?
      let scoped = selected.startAccessingSecurityScopedResource()
      defer { if scoped { selected.stopAccessingSecurityScopedResource() } }
      do {
        let created = try Self.makeDirectory()
        directory = created
        let name = Self.safeName(selected.lastPathComponent)
        let output = created.appendingPathComponent(name)
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: selected, options: [], error: &coordinationError) { readable in
          do { try Self.copyBounded(readable, to: output, limit: self.importLimit) }
          catch { copyError = error }
        }
        if let error = coordinationError { throw error }
        if let error = copyError { throw error }
        DispatchQueue.main.async { self.finish(["path": output.path, "name": name]) }
      } catch {
        if let directory = directory { try? FileManager.default.removeItem(at: directory) }
        DispatchQueue.main.async { self.finish(Self.flutterError(error)) }
      }
    }
  }

  private func finish(_ value: Any?) {
    let result = pending
    pending = nil
    picker = nil
    if let directory = exportDirectory {
      try? FileManager.default.removeItem(at: directory)
      exportDirectory = nil
    }
    result?(value)
  }

  private enum DocumentError: Error { case invalid, tooLarge, copyFailed }

  private static func flutterError(_ error: Error) -> FlutterError {
    let code: String
    switch error {
    case DocumentError.tooLarge: code = "document_too_large"
    case DocumentError.invalid: code = "invalid_document"
    default: code = "document_copy_failed"
    }
    return FlutterError(code: code, message: nil, details: nil)
  }

  private static func safeName(_ raw: String) -> String {
    let leaf = raw.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/").last ?? ""
    let filtered = leaf.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
    let name = String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty || name == "." || name == ".." ? "attachment" : name
  }

  private static func makeDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("weibo-chat-files", isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private static func ownedSource(_ path: String) throws -> URL {
    guard path.hasPrefix("/"), !path.contains("\0") else { throw DocumentError.invalid }
    let source = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    let manager = FileManager.default
    let roots = [manager.temporaryDirectory]
      + manager.urls(for: .documentDirectory, in: .userDomainMask)
      + manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      + manager.urls(for: .cachesDirectory, in: .userDomainMask)
    guard roots.contains(where: {
      let root = $0.standardizedFileURL.resolvingSymlinksInPath().path
      return source.path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }) else { throw DocumentError.invalid }
    let attributes = try manager.attributesOfItem(atPath: source.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular else { throw DocumentError.invalid }
    return source
  }

  private static func copyBounded(_ source: URL, to destination: URL, limit: Int = maximumBytes) throws {
    let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular else { throw DocumentError.invalid }
    let declared = (attributes[.size] as? NSNumber)?.intValue ?? 0
    guard declared > 0 else { throw DocumentError.invalid }
    guard declared <= limit else { throw DocumentError.tooLarge }
    guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
      throw DocumentError.copyFailed
    }
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    let output = try FileHandle(forWritingTo: destination)
    defer { try? output.close() }
    var total = 0
    while let data = try input.read(upToCount: 64 * 1024), !data.isEmpty {
      total += data.count
      guard total <= limit else { throw DocumentError.tooLarge }
      try output.write(contentsOf: data)
    }
    guard total > 0 else { throw DocumentError.invalid }
    try output.synchronize()
  }
}
