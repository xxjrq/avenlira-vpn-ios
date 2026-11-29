import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    TunnelKitBridge.register(with: engineBridge.pluginRegistry)
    NotificationSettingsBridge.register(with: engineBridge.pluginRegistry)
  }
}

private enum NotificationSettingsBridge {
  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "NotificationSettingsBridge") else { return }
    let channel = FlutterMethodChannel(
      name: "vpn/notification_settings",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "areNotificationsEnabled":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          var enabled = settings.authorizationStatus == .authorized ||
            settings.authorizationStatus == .provisional
          if #available(iOS 14.0, *) {
            enabled = enabled || settings.authorizationStatus == .ephemeral
          }
          DispatchQueue.main.async { result(enabled) }
        }
      case "openSettings":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          guard settings.authorizationStatus == .notDetermined else {
            openApplicationSettings(result: result)
            return
          }
          UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, error in
            DispatchQueue.main.async {
              if let error {
                result(FlutterError(code: "authorization_failed", message: error.localizedDescription, details: nil))
              } else {
                result(nil)
              }
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func openApplicationSettings(result: @escaping FlutterResult) {
    guard let settingsUrl = URL(string: UIApplication.openSettingsURLString) else {
      result(FlutterError(code: "settings_unavailable", message: nil, details: nil))
      return
    }
    DispatchQueue.main.async {
      UIApplication.shared.open(settingsUrl) { opened in
        if opened {
          result(nil)
        } else {
          result(FlutterError(code: "settings_unavailable", message: nil, details: nil))
        }
      }
    }
  }
}
