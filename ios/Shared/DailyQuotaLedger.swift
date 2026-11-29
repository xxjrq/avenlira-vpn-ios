import Foundation
import Darwin

final class DailyQuotaLedger {
  private var values: [String: Any] = [:]
  private let lock = NSRecursiveLock()
  private let calendar: Calendar
  private let now: () -> Date
  private let uptime: () -> TimeInterval
  private let lockURL: URL
  private let stateURL: URL
  private var transactionDepth = 0
  private var lockDescriptor: Int32 = -1

  private enum Key {
    static let initialized = "quota.initialized"
    static let day = "quota.day"
    static let used = "quota.usedMs"
    static let limit = "quota.limitMs"
    static let checkpointWall = "quota.checkpointWall"
    static let checkpointUptime = "quota.checkpointUptime"
    static let connectedSince = "quota.connectedSince"
    static let membershipExpiry = "quota.membershipExpiry"
    static let membershipWall = "quota.membershipWall"
    static let membershipUptime = "quota.membershipUptime"
    static let legacyImported = "quota.legacyImported"
  }

  init(defaults: UserDefaults, lockURL: URL, calendar: Calendar = .current, now: @escaping () -> Date = Date.init, uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
    _ = defaults
    self.lockURL = lockURL
    self.stateURL = lockURL.deletingPathExtension().appendingPathExtension("json")
    self.calendar = calendar
    self.now = now
    self.uptime = uptime
  }

  func setLimit(_ limitMs: Int64) { transaction { values[Key.limit] = max(0, limitMs); initializeIfNeeded() } }

  func importSnapshot(day: String?, usedMs: Int64) {
    transaction {
      guard !(values[Key.legacyImported] as? Bool ?? false) else { return }
      initializeIfNeeded()
      let today = dayKey(now())
      if let day, day == today {
        let existing = values[Key.used] as? Int64 ?? 0
        values[Key.used] = max(existing, max(0, usedMs))
      }
      values[Key.legacyImported] = true
      checkpoint()
    }
  }

  func syncMembershipExpiry(_ expiryMs: Int64?) {
    transaction {
      initializeIfNeeded()
      values[Key.membershipExpiry] = expiryMs
      values[Key.membershipWall] = now().timeIntervalSince1970
      values[Key.membershipUptime] = uptime()
    }
  }

  func snapshot(connected: Bool) -> [String: Any] {
    transaction { _ = advanceUnlocked(connected: connected); return snapshotValues() }
  }

  func beginConnection() {
    transaction {
      initializeIfNeeded()
      values[Key.connectedSince] = Int64(0)
      checkpoint()
    }
  }

  func persistedSnapshot() -> [String: Any] {
    transaction { initializeIfNeeded(); return snapshotValues() }
  }

  @discardableResult func advance(connected: Bool) -> Bool {
    transaction { advanceUnlocked(connected: connected) }
  }

  private func advanceUnlocked(connected: Bool) -> Bool {
    initializeIfNeeded()
    let date = now()
    let today = dayKey(date)
    let priorDay = values[Key.day] as? String
    var used = values[Key.used] as? Int64 ?? 0
    let priorWall = (values[Key.checkpointWall] as? NSNumber)?.doubleValue ?? 0
    let priorUptime = (values[Key.checkpointUptime] as? NSNumber)?.doubleValue ?? 0
    let wasConnected = ((values[Key.connectedSince] as? NSNumber)?.doubleValue ?? 0) > 0
    let currentUptime = uptime()
    let delta = priorUptime > 0 && currentUptime >= priorUptime ? (currentUptime - priorUptime) * 1000 : 0
    let expiry = values[Key.membershipExpiry] as? Int64
    let memberExpiryUptime: TimeInterval? = {
      guard let expiry else { return nil }
      let syncWall = (values[Key.membershipWall] as? NSNumber)?.doubleValue ?? 0
      let syncUptime = (values[Key.membershipUptime] as? NSNumber)?.doubleValue ?? 0
      guard syncWall > 0, syncUptime > 0 else { return nil }
      if currentUptime < syncUptime {
        values[Key.membershipWall] = date.timeIntervalSince1970
        values[Key.membershipUptime] = currentUptime
        return currentUptime + max(0, Double(expiry) / 1000 - date.timeIntervalSince1970)
      }
      let ttl = max(0, Double(expiry) / 1000 - syncWall)
      return syncUptime + ttl
    }()
    let activeMembership = memberExpiryUptime.map { currentUptime < $0 } ?? false
    let eligibleDelta: Double
    if !wasConnected || activeMembership { eligibleDelta = 0 }
    else if let memberExpiryUptime, priorUptime < memberExpiryUptime { eligibleDelta = max(0, currentUptime - memberExpiryUptime) * 1000 }
      else { eligibleDelta = delta }
    let midnight = calendar.startOfDay(for: date).timeIntervalSince1970
    let boundaryUptime = priorUptime + max(0, midnight - priorWall)
    let quotaDelta = priorDay == today ? eligibleDelta : max(0, currentUptime - max(boundaryUptime, memberExpiryUptime ?? priorUptime)) * 1000
    if priorDay == today {
      used = safeAdd(used, Int64(eligibleDelta))
    } else {
      used = 0
      if priorDay != nil, wasConnected, quotaDelta > 0, priorWall > 0 { used = Int64(quotaDelta) }
    }
    values[Key.day] = today
    values[Key.used] = used
    values[Key.checkpointUptime] = currentUptime
    values[Key.checkpointWall] = date.timeIntervalSince1970
    let connectedSince = (values[Key.connectedSince] as? NSNumber)?.doubleValue ?? 0
    values[Key.connectedSince] = connected ? (wasConnected ? connectedSince : date.timeIntervalSince1970) : 0
    return !activeMembership && values[Key.limit] != nil && used >= (values[Key.limit] as? Int64 ?? 0)
  }

  private func initializeIfNeeded() {
    guard !(values[Key.initialized] as? Bool ?? false) else { return }
    values[Key.initialized] = true
    if values[Key.limit] == nil { values[Key.limit] = Int64(8 * 60 * 60 * 1000) }
    values[Key.day] = dayKey(now())
    values[Key.used] = Int64(0)
    checkpoint()
  }

  private func checkpoint() { values[Key.checkpointWall] = now().timeIntervalSince1970; values[Key.checkpointUptime] = uptime() }

  private func transaction<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    let outermost = transactionDepth == 0
    transactionDepth += 1
    defer { transactionDepth -= 1 }
    if outermost {
      try? FileManager.default.createDirectory(at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      lockDescriptor = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
      guard lockDescriptor >= 0, flock(lockDescriptor, LOCK_EX) == 0 else {
        if lockDescriptor >= 0 { close(lockDescriptor); lockDescriptor = -1 }
        fputs("Daily quota ledger lock unavailable; transaction was not persisted.\n", stderr)
        let previous = values
        let result = body()
        values = previous
        return result
      }
      if let data = try? Data(contentsOf: stateURL),
         let object = try? JSONSerialization.jsonObject(with: data),
         let dictionary = object as? [String: Any] {
        values = dictionary
      } else {
        values = [:]
      }
    }
    defer {
      if outermost {
        if let data = try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys]) {
          do { try data.write(to: stateURL, options: .atomic) }
          catch { fputs("Daily quota ledger write failed: \(error)\n", stderr) }
        }
        _ = flock(lockDescriptor, LOCK_UN)
        close(lockDescriptor)
        lockDescriptor = -1
      }
    }
    return body()
  }
  private func dayKey(_ date: Date) -> String { let c = calendar.dateComponents([.year, .month, .day], from: date); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
  private func safeAdd(_ a: Int64, _ b: Int64) -> Int64 { b > 0 && a > Int64.max - b ? Int64.max : a + b }
  private func snapshotValues() -> [String: Any] {
    ["quotaDay": values[Key.day] as? String ?? dayKey(now()), "quotaUsedMs": values[Key.used] as? Int64 ?? 0,
     "quotaLimitMs": values[Key.limit] as? Int64 ?? 8 * 60 * 60 * 1000,
     "connectedSince": Int64(((values[Key.connectedSince] as? NSNumber)?.doubleValue ?? 0) * 1000)]
  }
}
