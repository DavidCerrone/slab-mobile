import Foundation

enum NightState: String, Codable, Sendable {
  /// Outside Night hours. Shields off.
  case idle
  /// Night hours, room not confirmed. Shields off.
  case armed
  /// Measuring the signal for 15 s. Shields off.
  case checking
  /// Room confirmed. Shields on.
  case blocking
}

enum NightEvent: String, Codable, Sendable {
  /// No outside event: only bring the state in line with the clock.
  case clock
  case checkStarted
  case checkPassed
  case checkFailed
  /// iOS reported that the phone left the beacon's range.
  case regionExit
  /// The open app saw the signal stay under the exit cutoff.
  case leftRoom
  case hoursEnded
  /// An emergency unlock or a permitted puck tap. Night stays off until the next window.
  case endedEarly
}

struct NightStatus: Codable, Equatable, Sendable {
  var state: NightState = .idle
  var since: Date = .distantPast
  /// Set by an early end so the same night cannot block again.
  var suppressedUntil: Date?
}

enum NightMachine {
  /// A check runs for 15 s. If the app was killed partway, don't stay in `checking` forever.
  static let staleCheckInterval: TimeInterval = 60

  /// `window` is the enabled Night window containing `now`, or nil outside Night hours.
  /// The clock is applied before every event, so a late or missing DeviceActivity callback can't
  /// start a block outside Night hours or leave one running past them.
  static func reduce(
    _ status: NightStatus, event: NightEvent, window: DateInterval?, now: Date
  ) -> NightStatus {
    var status = synchronize(status, window: window, now: now)
    let next: NightState

    switch (event, status.state) {
    case (.hoursEnded, _):
      next = .idle
    case (.endedEarly, _):
      status.suppressedUntil = window?.end
      next = .idle
    case (.checkStarted, .armed):
      next = .checking
    case (.checkPassed, .checking):
      next = .blocking
    case (.checkFailed, .checking):
      next = .armed
    case (.regionExit, .checking), (.regionExit, .blocking), (.leftRoom, .blocking):
      next = .armed
    default:
      next = status.state
    }
    return move(status, to: next, now: now)
  }

  private static func synchronize(
    _ status: NightStatus, window: DateInterval?, now: Date
  ) -> NightStatus {
    var status = status
    if let suppressedUntil = status.suppressedUntil, suppressedUntil <= now {
      status.suppressedUntil = nil
    }
    let isActive = window != nil && status.suppressedUntil == nil
    if !isActive { return move(status, to: .idle, now: now) }
    if status.state == .idle { return move(status, to: .armed, now: now) }
    if status.state == .checking, abs(now.timeIntervalSince(status.since)) > staleCheckInterval {
      return move(status, to: .armed, now: now)
    }
    return status
  }

  private static func move(_ status: NightStatus, to state: NightState, now: Date) -> NightStatus {
    guard status.state != state else { return status }
    var status = status
    status.state = state
    status.since = now
    return status
  }
}

extension NightState {
  var title: String {
    switch self {
    case .idle: "Idle"
    case .armed: "Armed"
    case .checking: "Checking"
    case .blocking: "Blocking"
    }
  }
}
