import Foundation

/// Night hours, repeated every day. An end at or before the start means the window crosses midnight.
struct NightSchedule: Codable, Equatable, Sendable {
  /// DeviceActivity rejects shorter intervals.
  static let minimumMinutes = 15

  var startMinuteOfDay = 22 * 60
  var endMinuteOfDay = 7 * 60

  var durationInMinutes: Int {
    let difference = endMinuteOfDay - startMinuteOfDay
    return difference > 0 ? difference : difference + 24 * 60
  }

  var isValid: Bool {
    startMinuteOfDay != endMinuteOfDay && durationInMinutes >= Self.minimumMinutes
      && durationInMinutes <= 24 * 60 - Self.minimumMinutes
  }

  /// The Night window containing `date`: start inclusive, end exclusive.
  func window(containing date: Date, calendar: Calendar = .current) -> DateInterval? {
    guard isValid else { return nil }
    let today = calendar.startOfDay(for: date)
    for dayOffset in [-1, 0] {
      guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today),
        let endDay = calendar.date(
          byAdding: .day, value: endMinuteOfDay > startMinuteOfDay ? 0 : 1, to: day),
        let start = Self.time(startMinuteOfDay, on: day, calendar: calendar),
        let end = Self.time(endMinuteOfDay, on: endDay, calendar: calendar)
      else { continue }
      if start <= date, date < end { return DateInterval(start: start, end: end) }
    }
    return nil
  }

  private static func time(_ minuteOfDay: Int, on day: Date, calendar: Calendar) -> Date? {
    calendar.date(
      bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: day)
  }
}
