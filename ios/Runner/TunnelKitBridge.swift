import Flutter
import NetworkExtension
import TunnelKitManager
import TunnelKitOpenVPN

private let tunnelBundleIdentifier = "com.avenlira.network.vpn.PacketTunnel"
private let appGroupIdentifier = "group.com.avenlira.network.vpn"

private func makeQuotaLedger() -> DailyQuotaLedger? {
  guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier),
        let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return nil }
  return DailyQuotaLedger(defaults: defaults, lockURL: container.appendingPathComponent("daily-quota.lock"))
}

final class TunnelKitBridge: NSObject, FlutterStreamHandler {
  private let vpn = NetworkExtensionVPN()
  private var eventSink: FlutterEventSink?
  private var statusObserver: NSObjectProtocol?
  private var operationGeneration = 0
  private var pendingStartResult: FlutterResult?
  private var operationTask: Task<Void, Never>?
  private let quota = makeQuotaLedger()

  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "TunnelKitBridge") else { return }
    let instance = TunnelKitBridge()
    let methods = FlutterMethodChannel(name: "vpn/tunnelkit", binaryMessenger: registrar.messenger())
    let events = FlutterEventChannel(name: "vpn/tunnelkit/events", binaryMessenger: registrar.messenger())
    methods.setMethodCallHandler(instance.handle)
    events.setStreamHandler(instance)
  }

  @MainActor
  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      guard let args = call.arguments as? [String: Any],
            let contents = args["config"] as? String, !contents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        result(FlutterError(code: "invalid_config", message: "A complete OpenVPN profile is required.", details: nil))
        return
      }
      let username = args["username"] as? String
      let password = args["password"] as? String
      operationGeneration += 1
      let generation = operationGeneration
      completePendingStart(with: FlutterError(code: "start_replaced", message: "A newer VPN operation replaced this start request.", details: nil))
      pendingStartResult = result
      let previousOperation = operationTask
      operationTask = Task { @MainActor in
        await previousOperation?.value
        guard generation == self.operationGeneration else { return }
        do {
          let parsed = try OpenVPN.ConfigurationParser.parsed(fromContents: contents)
          var configuration = OpenVPN.ProviderConfiguration("Avenlira VPN", appGroup: appGroupIdentifier, configuration: parsed.configuration)
          configuration.username = username
          var extra = NetworkExtensionExtra()
          if let username = username, !username.isEmpty, let password = password, !password.isEmpty {
            let keychainGroup = Bundle.main.object(forInfoDictionaryKey: "KeychainAccessGroup") as? String ?? appGroupIdentifier
            let keychain = Keychain(group: keychainGroup)
            extra.passwordReference = try keychain.set(
              password: password, for: username, context: tunnelBundleIdentifier)
          }
          guard generation == self.operationGeneration else { return }
          try await vpn.reconnect(tunnelBundleIdentifier, configuration: configuration, extra: extra, after: .seconds(0))
          guard generation == self.operationGeneration else { return }
          self.completePendingStart(with: ["stage": "connecting"])
        } catch {
          guard generation == self.operationGeneration else { return }
          self.emit(stage: "error", message: error.localizedDescription)
          self.completePendingStart(with: FlutterError(code: "tunnelkit_start_failed", message: error.localizedDescription, details: nil))
        }
      }
    case "stop":
      operationGeneration += 1
      let generation = operationGeneration
      completePendingStart(with: FlutterError(code: "start_cancelled", message: "VPN start was cancelled by stop.", details: nil))
      let previousOperation = operationTask
      operationTask = Task { @MainActor in
        await vpn.disconnect()
        await previousOperation?.value
        guard generation == self.operationGeneration else {
          result(await self.currentStatus())
          return
        }
        // A reconnect already entering NetworkExtension can finish after the first disconnect.
        await vpn.disconnect()
        result(await currentStatus())
      }
    case "status":
      Task { @MainActor in
        var status: [String: Any] = await currentStatus()
        if let quota { status.merge(quota.persistedSnapshot()) { _, new in new } }
        result(status)
      }
    case "importQuotaSnapshot":
      let args = call.arguments as? [String: Any] ?? [:]
      guard let quota else {
        result(FlutterError(code: "app_group_unavailable", message: "The VPN App Group is not available.", details: nil))
        return
      }
      quota.importSnapshot(day: args["quotaDay"] as? String, usedMs: (args["quotaUsedMs"] as? NSNumber)?.int64Value ?? 0)
      Task { @MainActor in
        var status: [String: Any] = await currentStatus()
        status.merge(quota.persistedSnapshot()) { _, new in new }
        result(status)
      }
    case "setDailyLimit":
      guard let args = call.arguments as? [String: Any], let limit = (args["limitMs"] as? NSNumber)?.int64Value, limit >= 0 else {
        result(FlutterError(code: "invalid_daily_limit", message: "Daily limit must be non-negative.", details: nil))
        return
      }
      guard let quota else {
        result(FlutterError(code: "app_group_unavailable", message: "The VPN App Group is not available.", details: nil))
        return
      }
      quota.setLimit(limit)
      Task { @MainActor in
        var status: [String: Any] = await currentStatus()
        status.merge(quota.persistedSnapshot()) { _, new in new }
        result(status)
      }
    case "syncMembershipExpiry":
      let args = call.arguments as? [String: Any] ?? [:]
      let expiry = (args["expiresAtMs"] as? NSNumber)?.int64Value
      if let expiry, expiry <= 0 {
        result(FlutterError(code: "invalid_membership_expiry", message: "Membership expiry must be positive.", details: nil))
        return
      }
      guard let quota else {
        result(FlutterError(code: "app_group_unavailable", message: "The VPN App Group is not available.", details: nil))
        return
      }
      quota.syncMembershipExpiry(expiry)
      Task { @MainActor in
        var status: [String: Any] = await currentStatus()
        status.merge(quota.persistedSnapshot()) { _, new in new }
        result(status)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  @MainActor
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    statusObserver = NotificationCenter.default.addObserver(
      forName: VPNNotification.didChangeStatus, object: nil, queue: .main
    ) { [weak self] notification in
      guard notification.vpnBundleIdentifier == tunnelBundleIdentifier else { return }
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.emitStatus(await self.currentStatus())
      }
    }
    Task { @MainActor in emitStatus(await currentStatus()) }
    return nil
  }

  @MainActor
  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let statusObserver { NotificationCenter.default.removeObserver(statusObserver) }
    statusObserver = nil
    eventSink = nil
    return nil
  }

  private func currentStatus() async -> [String: Any] {
    let managers = (try? await NETunnelProviderManager.loadAllFromPreferences()) ?? []
    let manager = managers.first {
      ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == tunnelBundleIdentifier
    }
    return ["stage": Self.stage(for: manager?.connection.status ?? .invalid)]
  }

  private func emitStatus(_ status: [String: Any]) {
    Task { @MainActor in
      var payload: [String: Any] = status
      if let quota { payload.merge(quota.persistedSnapshot()) { _, new in new } }
      eventSink?(payload)
    }
  }

  @MainActor
  private func completePendingStart(with value: Any) {
    guard let callback = pendingStartResult else { return }
    pendingStartResult = nil
    callback(value)
  }

  private func emit(stage: String, message: String? = nil) {
    var payload: [String: Any] = ["stage": stage]
    if let message { payload["message"] = message }
    if let quota { payload.merge(quota.persistedSnapshot()) { _, new in new } }
    eventSink?(payload)
  }

  private static func stage(for status: NEVPNStatus) -> String {
    switch status {
    case .connecting, .reasserting: return "connecting"
    case .connected: return "connected"
    case .disconnecting: return "disconnecting"
    case .disconnected: return "disconnected"
    case .invalid: return "invalid"
    @unknown default: return "invalid"
    }
  }
}
