import TunnelKitOpenVPNAppExtension
import Foundation
import NetworkExtension

private let appGroupIdentifier = "group.com.avenlira.network.vpn"

private func makeQuotaLedger() -> DailyQuotaLedger? {
  guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier),
        let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return nil }
  return DailyQuotaLedger(defaults: defaults, lockURL: container.appendingPathComponent("daily-quota.lock"))
}

final class PacketTunnelProvider: OpenVPNTunnelProvider {
  private let quota = makeQuotaLedger()
  private var quotaTimer: DispatchSourceTimer?
  private let quotaQueue = DispatchQueue(label: "vpn.daily-quota")

  override func startTunnel(options: [String: NSObject]? = nil, completionHandler: @escaping (Error?) -> Void) {
    guard let quota else {
      completionHandler(NSError(domain: "AvenliraQuota", code: 1, userInfo: [NSLocalizedDescriptionKey: "The VPN App Group is not available."]))
      return
    }
    quota.beginConnection()
    super.startTunnel(options: options) { [weak self] error in
      if error == nil, let self {
        _ = quota.snapshot(connected: true)
        self.startQuotaTimer()
      }
      completionHandler(error)
    }
  }

  override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
    quotaQueue.sync {
      quotaTimer?.cancel()
      quotaTimer = nil
      _ = quota?.snapshot(connected: false)
    }
    super.stopTunnel(with: reason, completionHandler: completionHandler)
  }

  private func startQuotaTimer() {
    quotaQueue.sync {
      quotaTimer?.cancel()
      let timer = DispatchSource.makeTimerSource(queue: quotaQueue)
      timer.schedule(deadline: .now(), repeating: .seconds(1))
      timer.setEventHandler { [weak self] in
        guard let self else { return }
        if self.quota?.advance(connected: true) == true {
          self.cancelTunnelWithError(nil)
        }
      }
      quotaTimer = timer
      timer.resume()
    }
  }
}
