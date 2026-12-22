import FamilyControls
import Foundation
import OSLog

/// A paired Slab Night device. Its beacon region is UUID + major + this unit's minor.
struct NightUnit: Codable, Equatable, Sendable {
  let beaconUUID: UUID
  let major: UInt16
  let minor: UInt16
  let pairedAt: Date

  var name: String { SlabContract.deviceName(minor: minor) }
}

struct NightConfig: Codable, Equatable {
  var isEnabled = false
  var schedule = NightSchedule()
  var selection = FamilyActivitySelection()
  var domains: [String] = []
  var enableStrictMode = true
  var allowPuckToEndNight = false
  var unit: NightUnit?
  var calibration: NightCalibration?

  var hasBlockedContent: Bool {
    !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty
      || !selection.webDomainTokens.isEmpty || !domains.isEmpty
  }

  var isReady: Bool {
    unit != nil && calibration != nil && hasBlockedContent && schedule.isValid
  }

  /// The Night window containing `date`, or nil when Night is off or it's outside the hours.
  func activeWindow(at date: Date) -> DateInterval? {
    guard isEnabled, isReady else { return nil }
    return schedule.window(containing: date)
  }
}

struct NightLogEntry: Codable, Equatable, Identifiable {
  var id = UUID()
  let date: Date
  let title: String
  var detail: String?
}

struct NightData: Codable, Equatable {
  static let maximumLogEntries = 500

  var config = NightConfig()
  var status = NightStatus()
  /// Oldest first.
  var log: [NightLogEntry] = []

  mutating func addLog(_ title: String, detail: String? = nil, at date: Date = Date()) {
    log.append(NightLogEntry(date: date, title: title, detail: detail))
    if log.count > Self.maximumLogEntries {
      log.removeFirst(log.count - Self.maximumLogEntries)
    }
  }
}

/// Night state in the App Group container. The app and the Device Activity monitor both write it,
/// so every read-modify-write holds a file lock.
enum NightStore {
  static let appGroup = "group.com.davidcerrone.slab"

  private static let logger = Logger(subsystem: "com.davidcerrone.slab", category: "NightStore")

  private enum StoreError: Error {
    case missingContainer
    case lockFailed(Int32)
  }

  static func load() -> NightData {
    do {
      return try withLock { try read(from: $0) }
    } catch {
      logger.error("Could not read Night data: \(error.localizedDescription)")
      return NightData()
    }
  }

  /// Returns nil, changing nothing, if the stored data can't be read. That happens before the first
  /// unlock after a restart, and writing then would replace the user's setup with defaults.
  @discardableResult
  static func update(_ change: (inout NightData) -> Void) -> NightData? {
    do {
      return try withLock { url in
        var data = try read(from: url)
        let previous = data
        change(&data)
        if data != previous {
          try JSONEncoder().encode(data).write(
            to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        return data
      }
    } catch {
      logger.error("Could not update Night data: \(error.localizedDescription)")
      return nil
    }
  }

  private static func read(from url: URL) throws -> NightData {
    guard FileManager.default.fileExists(atPath: url.path) else { return NightData() }
    return try JSONDecoder().decode(NightData.self, from: Data(contentsOf: url))
  }

  private static func withLock<T>(_ body: (URL) throws -> T) throws -> T {
    guard
      let folder = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: appGroup)
    else { throw StoreError.missingContainer }

    let descriptor = open(
      folder.appendingPathComponent("slab-night.lock").path, O_CREAT | O_RDWR, 0o600)
    guard descriptor >= 0 else { throw StoreError.lockFailed(errno) }
    defer { close(descriptor) }
    guard flock(descriptor, LOCK_EX) == 0 else { throw StoreError.lockFailed(errno) }
    defer { flock(descriptor, LOCK_UN) }

    return try body(folder.appendingPathComponent("slab-night.json"))
  }
}
