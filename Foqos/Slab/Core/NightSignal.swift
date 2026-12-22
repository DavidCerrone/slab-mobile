import Foundation

struct NightCalibration: Codable, Equatable, Sendable {
  static let exitGap = 6
  /// Below this difference the beacon can't tell the bed from the doorway.
  static let minimumSeparation = 6

  let bedMedian: Int
  let doorwayMedian: Int
  let date: Date

  var enterCutoff: Int {
    // Halfway between the two, but always a little under the bed reading so bed counts as inside.
    let midpoint = Int((Double(bedMedian + doorwayMedian) / 2).rounded())
    return min(midpoint, bedMedian - 3)
  }

  var exitCutoff: Int { enterCutoff - Self.exitGap }

  var isDoorwayTooStrong: Bool { bedMedian - doorwayMedian < Self.minimumSeparation }

  init?(bed: [Int], doorway: [Int], date: Date) {
    guard bed.count >= NightSignal.minimumSamples, doorway.count >= NightSignal.minimumSamples,
      let bedMedian = NightSignal.median(bed), let doorwayMedian = NightSignal.median(doorway)
    else { return nil }
    self.bedMedian = bedMedian
    self.doorwayMedian = doorwayMedian
    self.date = date
  }
}

enum NightSignal {
  static let checkDuration: TimeInterval = 15
  static let leaveDuration: TimeInterval = 60
  static let calibrationDuration: TimeInterval = 20
  /// Ranging reports about once a second. Fewer readings than this is not a usable check.
  static let minimumSamples = 5

  /// Core Location reports 0 when it has no reading.
  static func isUsable(_ rssi: Int) -> Bool { rssi < 0 }

  static func median(_ values: [Int]) -> Int? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let middle = sorted.count / 2
    guard sorted.count.isMultiple(of: 2) else { return sorted[middle] }
    return Int((Double(sorted[middle - 1] + sorted[middle]) / 2).rounded())
  }

  static func isInRoom(samples: [Int], enterCutoff: Int) -> Bool {
    guard samples.count >= minimumSamples, let median = median(samples) else { return false }
    return median >= enterCutoff
  }
}

/// Spots the phone leaving while the app is open: the smoothed signal has to stay under the exit
/// cutoff for 60 s. A gap in readings restarts the clock, because silence isn't a weak signal.
struct NightLeaveDetector: Sendable {
  private static let smoothingWindow: TimeInterval = 5
  private static let maximumGap: TimeInterval = 10

  private var samples: [(date: Date, rssi: Int)] = []
  private var belowSince: Date?

  mutating func add(rssi: Int, at date: Date, exitCutoff: Int) -> Bool {
    if let last = samples.last, date.timeIntervalSince(last.date) > Self.maximumGap { reset() }
    samples.append((date, rssi))
    samples.removeAll { date.timeIntervalSince($0.date) > Self.smoothingWindow }

    guard let median = NightSignal.median(samples.map(\.rssi)), median < exitCutoff else {
      belowSince = nil
      return false
    }
    let since = belowSince ?? date
    belowSince = since
    return date.timeIntervalSince(since) >= NightSignal.leaveDuration
  }

  mutating func reset() {
    samples = []
    belowSince = nil
  }
}
