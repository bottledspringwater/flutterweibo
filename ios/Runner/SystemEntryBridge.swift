import Flutter
import UIKit
import UserNotifications

final class SystemEntryBridge {
  static let shared = SystemEntryBridge()
  private var channel: FlutterMethodChannel?
  private var pending = [[String: String]]()
  private var ready = false

  func register(_ messenger: FlutterBinaryMessenger) {
    ready = false
    let channel = FlutterMethodChannel(name: "weibo/system_entry", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "consumeInitialEntries" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.ready = true
      let entries = self.pending
      self.pending.removeAll()
      result(entries)
    }
  }

  private func send(_ entry: [String: String]) {
    if ready {
      channel?.invokeMethod("onSystemEntry", arguments: entry)
    } else {
      pending.append(entry)
    }
  }

  @discardableResult
  func open(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else { return false }
    if scheme == "flutterweibo", url.host == "shortcut" {
      return sendShortcut(String(url.path.dropFirst()))
    }
    guard scheme == "flutterweibo" || (["http", "https"].contains(scheme) &&
      ["weibo.com", "www.weibo.com", "m.weibo.cn", "share.api.weibo.cn", "mapp.api.weibo.cn", "card.weibo.com"]
        .contains(url.host?.lowercased() ?? "")) else { return false }
    send(["type": "url", "url": url.absoluteString])
    return true
  }

  @discardableResult
  func browse(_ activity: NSUserActivity) -> Bool {
    guard activity.activityType == NSUserActivityTypeBrowsingWeb,
          let url = activity.webpageURL else { return false }
    return open(url)
  }

  @discardableResult
  func shortcut(_ item: UIApplicationShortcutItem) -> Bool {
    sendShortcut(item.type)
  }

  private func sendShortcut(_ id: String) -> Bool {
    guard ["compose", "search", "messages", "saved"].contains(id) else { return false }
    send(["type": "shortcut", "id": id])
    return true
  }
}

final class NotificationTapBridge {
  static let shared = NotificationTapBridge()
  private var channel: FlutterMethodChannel?
  private var pendingPayload: String?
  private var lastResponseKey: String?
  private var dartReady = false

  func attach(_ channel: FlutterMethodChannel) {
    dartReady = false
    self.channel = channel
  }

  func consumeInitialPayload() -> String? {
    dartReady = true
    defer { pendingPayload = nil }
    return pendingPayload
  }

  @discardableResult
  func record(_ response: UNNotificationResponse) -> Bool {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
          let payload = response.notification.request.content.userInfo["payload"] as? String,
          !payload.isEmpty else { return false }
    let key = "\(response.notification.request.identifier)|\(response.notification.date.timeIntervalSince1970)|\(payload)"
    if !Thread.isMainThread {
      DispatchQueue.main.async { self.deliver(payload, key: key) }
    } else {
      deliver(payload, key: key)
    }
    return true
  }

  private func deliver(_ payload: String, key: String) {
    guard lastResponseKey != key else { return }
    lastResponseKey = key
    if dartReady {
      pendingPayload = nil
      channel?.invokeMethod("onNotificationTap", arguments: payload)
    } else {
      pendingPayload = payload
    }
  }
}
