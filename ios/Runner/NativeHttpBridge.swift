import Flutter
import Foundation

/// `weibo/native_http`: runs Dart-built requests on Apple's URLSession, which
/// negotiates HTTP/2 (and HTTP/3) with the same TLS stack as Safari/WKWebView.
///
/// The session is ephemeral and cookie-less: the Dart `WebSession` sends the
/// `Cookie` header explicitly and receives every raw `Set-Cookie` back.
final class NativeHttpBridge: NSObject, URLSessionDataDelegate {
  private static let maxBodyBytes = 64 * 1024 * 1024

  private final class Pending {
    let id: String
    let followRedirects: Bool
    let maxRedirects: Int
    var redirects = 0
    var body = Data()
    var result: FlutterResult?

    init(id: String, followRedirects: Bool, maxRedirects: Int, result: @escaping FlutterResult) {
      self.id = id
      self.followRedirects = followRedirects
      self.maxRedirects = maxRedirects
      self.result = result
    }
  }

  private let queue = OperationQueue()
  private lazy var session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    configuration.httpCookieAcceptPolicy = .never
    configuration.httpCookieStorage = nil
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.timeoutIntervalForResource = 300
    return URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
  }()

  private let lock = NSLock()
  private var pending: [Int: Pending] = [:]
  private var tasksById: [String: URLSessionTask] = [:]

  override init() {
    super.init()
    queue.maxConcurrentOperationCount = 1
    queue.name = "weibo.native_http"
  }

  func register(messenger: FlutterBinaryMessenger) {
    // The messenger owns the handler by channel name. Re-registering replaces
    // only this engine's handler without retaining messengers from old scenes.
    let channel = FlutterMethodChannel(name: "weibo/native_http", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "request": self.start(call.arguments as? [String: Any] ?? [:], result: result)
      case "abort":
        let args = call.arguments as? [String: Any]
        if let id = args?["requestId"].map({ "\($0)" }) { self.abort(id: id) }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Requests

  private static let engineOwnedHeaders: Set<String> = [
    "host", "content-length", "connection", "transfer-encoding",
    "accept-encoding", "keep-alive", "te", "upgrade",
  ]

  private func start(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let rawUrl = args["url"] as? String, let url = URL(string: rawUrl),
      let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
    else {
      result(FlutterError(code: "bad_arguments", message: "Unsupported URL", details: nil))
      return
    }
    let id = args["requestId"].map { "\($0)" } ?? UUID().uuidString
    var request = URLRequest(url: url)
    request.httpMethod = (args["method"] as? String)?.uppercased() ?? "GET"
    request.httpShouldHandleCookies = false
    let timeoutMs = (args["timeoutMs"] as? NSNumber)?.doubleValue ?? 120_000
    request.timeoutInterval = min(max(timeoutMs / 1000, 1), 300)
    for (name, value) in Self.headerPairs(args["headers"]) {
      if Self.engineOwnedHeaders.contains(name.lowercased()) { continue }
      request.addValue(value, forHTTPHeaderField: name)
    }
    if let body = args["body"] as? FlutterStandardTypedData {
      request.httpBody = body.data
    } else if let path = args["bodyFilePath"] as? String {
      guard let stream = InputStream(fileAtPath: path),
        let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber
      else {
        result(FlutterError(code: "bad_arguments", message: "Body file is unavailable", details: nil))
        return
      }
      request.httpBodyStream = stream
      request.setValue(size.stringValue, forHTTPHeaderField: "Content-Length")
    }
    let entry = Pending(
      id: id,
      followRedirects: args["followRedirects"] as? Bool ?? true,
      maxRedirects: (args["maxRedirects"] as? NSNumber)?.intValue ?? 5,
      result: result)
    let task = session.dataTask(with: request)
    lock.lock()
    pending[task.taskIdentifier] = entry
    tasksById[id] = task
    lock.unlock()
    task.resume()
  }

  private static func headerPairs(_ raw: Any?) -> [(String, String)] {
    var pairs: [(String, String)] = []
    if let list = raw as? [Any] {
      for item in list {
        guard let pair = item as? [Any], pair.count >= 2,
          let name = pair[0] as? String, let value = pair[1] as? String, !name.isEmpty
        else { continue }
        pairs.append((name, value))
      }
    } else if let map = raw as? [String: Any] {
      for (name, values) in map {
        if let list = values as? [Any] {
          for value in list { if let value = value as? String { pairs.append((name, value)) } }
        } else if let value = values as? String {
          pairs.append((name, value))
        }
      }
    }
    return pairs
  }

  private func abort(id: String) {
    lock.lock()
    let task = tasksById[id]
    lock.unlock()
    guard let task else { return }
    finish(task, error: ("cancelled", "Request has been aborted"))
    task.cancel()
  }

  private func take(_ task: URLSessionTask) -> Pending? {
    lock.lock()
    defer { lock.unlock() }
    guard let entry = pending.removeValue(forKey: task.taskIdentifier) else { return nil }
    tasksById.removeValue(forKey: entry.id)
    return entry
  }

  private func entry(for task: URLSessionTask) -> Pending? {
    lock.lock()
    defer { lock.unlock() }
    return pending[task.taskIdentifier]
  }

  private func finish(_ task: URLSessionTask, error: (String, String)) {
    guard let entry = take(task), let result = entry.result else { return }
    entry.result = nil
    DispatchQueue.main.async {
      result(FlutterError(code: error.0, message: error.1, details: nil))
    }
  }

  private func finish(_ task: URLSessionTask, response: HTTPURLResponse, body: Data) {
    guard let entry = take(task), let result = entry.result else { return }
    entry.result = nil
    let reply: [String: Any] = [
      "statusCode": response.statusCode,
      "reasonPhrase": HTTPURLResponse.localizedString(forStatusCode: response.statusCode),
      "protocol": protocols[task.taskIdentifier] ?? "",
      "headers": Self.headerList(response),
      "body": FlutterStandardTypedData(bytes: body),
      "url": response.url?.absoluteString ?? "",
    ]
    DispatchQueue.main.async { result(reply) }
  }

  /// ALPN per task from URLSessionTaskMetrics; touched only on the delegate queue.
  private var protocols: [Int: String] = [:]

  /// `allHeaderFields` folds repeated `Set-Cookie` lines into one value
  /// joined by ", ". Split it back on commas that start a new `name=` pair,
  /// leaving `Expires=Wed, 21 Oct …` dates intact.
  static func splitSetCookie(_ value: String) -> [String] {
    var parts: [String] = []
    var current = ""
    let chars = Array(value)
    var index = 0
    while index < chars.count {
      let char = chars[index]
      if char == "," {
        var lookahead = index + 1
        while lookahead < chars.count && chars[lookahead] == " " { lookahead += 1 }
        var token = ""
        var cursor = lookahead
        while cursor < chars.count && !";,= ".contains(chars[cursor]) {
          token.append(chars[cursor])
          cursor += 1
        }
        if !token.isEmpty && cursor < chars.count && chars[cursor] == "=" {
          let trimmed = current.trimmingCharacters(in: .whitespaces)
          if !trimmed.isEmpty { parts.append(trimmed) }
          current = ""
          index = lookahead
          continue
        }
      }
      current.append(char)
      index += 1
    }
    let trimmed = current.trimmingCharacters(in: .whitespaces)
    if !trimmed.isEmpty { parts.append(trimmed) }
    return parts
  }

  private static func headerList(_ response: HTTPURLResponse) -> [[String]] {
    var list: [[String]] = []
    for (key, value) in response.allHeaderFields {
      guard let name = key as? String else { continue }
      let text = "\(value)"
      if name.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
        for cookie in splitSetCookie(text) { list.append([name, cookie]) }
      } else {
        list.append([name, text])
      }
    }
    return list
  }

  private static func errorCode(_ error: Error) -> String {
    let nsError = error as NSError
    guard nsError.domain == NSURLErrorDomain else { return "protocol" }
    switch nsError.code {
    case NSURLErrorTimedOut: return "timeout"
    case NSURLErrorCancelled: return "cancelled"
    case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
      NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
      NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
      NSURLErrorClientCertificateRequired:
      return "tls"
    case NSURLErrorBadServerResponse, NSURLErrorCannotParseResponse,
      NSURLErrorCannotDecodeContentData, NSURLErrorCannotDecodeRawData,
      NSURLErrorHTTPTooManyRedirects:
      return "protocol"
    default: return "network"
    }
  }

  // MARK: - URLSession delegate (serial delegate queue)

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard let entry = entry(for: task) else {
      completionHandler(nil)
      return
    }
    if entry.followRedirects && entry.redirects < entry.maxRedirects {
      entry.redirects += 1
      completionHandler(request)
    } else {
      // Returning nil delivers this 3xx (Location + Set-Cookie) as the final response.
      completionHandler(nil)
    }
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data
  ) {
    guard let entry = entry(for: dataTask) else { return }
    if entry.body.count + data.count > Self.maxBodyBytes {
      finish(dataTask, error: ("protocol", "Response body is too large"))
      dataTask.cancel()
      return
    }
    entry.body.append(data)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics
  ) {
    if let proto = metrics.transactionMetrics.last?.networkProtocolName {
      protocols[task.taskIdentifier] = proto
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    defer { protocols.removeValue(forKey: task.taskIdentifier) }
    if let error {
      finish(task, error: (Self.errorCode(error), error.localizedDescription))
      return
    }
    guard let response = task.response as? HTTPURLResponse else {
      finish(task, error: ("protocol", "Not an HTTP response"))
      return
    }
    let body = entry(for: task)?.body ?? Data()
    finish(task, response: response, body: body)
  }
}
