import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let response = connectionOptions.notificationResponse {
      NotificationTapBridge.shared.record(response)
    }
    let entries = SystemEntryBridge.shared
    if let item = connectionOptions.shortcutItem { entries.shortcut(item) }
    for context in connectionOptions.urlContexts { entries.open(context.url) }
    for activity in connectionOptions.userActivities { entries.browse(activity) }
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    let other = contexts.filter { !SystemEntryBridge.shared.open($0.url) }
    if !other.isEmpty { super.scene(scene, openURLContexts: other) }
  }

  override func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    if !SystemEntryBridge.shared.browse(userActivity) {
      super.scene(scene, continue: userActivity)
    }
  }

  override func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                            completionHandler: @escaping (Bool) -> Void) {
    completionHandler(SystemEntryBridge.shared.shortcut(shortcutItem))
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    super.sceneDidEnterBackground(scene)
    (UIApplication.shared.delegate as? AppDelegate)?.submitMessageRefresh()
  }
}
