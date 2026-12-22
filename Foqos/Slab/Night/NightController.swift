import DeviceActivity
import Foundation
import OSLog
import WidgetKit

/// Applies Night events from the app and from the Device Activity monitor: updates the shared
/// state, then makes the shields match it.
enum NightController {
  static let activityName = DeviceActivityName("SlabNight")
  static let widgetKind = "SlabNightWidget"

  private static let logger = Logger(subsystem: "com.davidcerrone.slab", category: "Night")

  @discardableResult
  static func handle(_ event: NightEvent, detail: String? = nil, now: Date = Date()) -> NightStatus
  {
    var didChange = false
    let data = NightStore.update { data in
      let previous = data.status
      data.status = NightMachine.reduce(
        previous, event: event, window: data.config.activeWindow(at: now), now: now)
      didChange = data.status.state != previous.state

      if didChange {
        data.addLog("\(previous.state.title) → \(data.status.state.title)", detail: detail, at: now)
      }
      // Inside the lock, so the app and the monitor can't apply shields out of order.
      if data.status.state == .blocking {
        NightBlocker.activate(data.config)
        if previous.state != .blocking { data.addLog("Block on", at: now) }
      } else {
        NightBlocker.deactivate()
        if previous.state == .blocking { data.addLog("Block off", at: now) }
      }
    }

    guard let data else {
      // Without readable state, still never leave shields on past the end of the hours.
      if event == .hoursEnded { NightBlocker.deactivate() }
      return NightStatus()
    }
    if didChange {
      logger.info("Night is now \(data.status.state.rawValue, privacy: .public)")
      WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }
    return data.status
  }

  static func hoursDidStart() {
    handle(.clock, detail: "Night hours started")
  }

  static func hoursDidEnd(now: Date = Date()) {
    // iOS also calls this when a schedule is replaced partway through the night. Only a real end
    // counts. The margin covers a callback that arrives slightly early.
    let config = NightStore.load().config
    let isStillNight = config.activeWindow(at: now.addingTimeInterval(120)) != nil
    handle(isStillNight ? .clock : .hoursEnded, detail: "Night hours ended", now: now)
  }

  /// Registers the hours with iOS so the monitor extension runs without the app.
  static func applySchedule(for config: NightConfig) throws {
    let center = DeviceActivityCenter()
    center.stopMonitoring([activityName])
    guard config.isEnabled, config.isReady else { return }

    let schedule = config.schedule
    try center.startMonitoring(
      activityName,
      during: DeviceActivitySchedule(
        intervalStart: components(schedule.startMinuteOfDay),
        intervalEnd: components(schedule.endMinuteOfDay),
        repeats: true
      ))
  }

  static var isScheduleRegistered: Bool {
    DeviceActivityCenter().activities.contains(activityName)
  }

  private static func components(_ minuteOfDay: Int) -> DateComponents {
    DateComponents(hour: minuteOfDay / 60, minute: minuteOfDay % 60)
  }
}
