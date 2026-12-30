import Foundation

enum ChimeScheduleCalculator {
  static let minIntervalMinutes = 1
  static let maxIntervalMinutes = 180
  private static let minutesPerDay = 24 * 60

  static func nextFireDate(
    from now: Date,
    intervalMinutes: Int,
    calendar: Calendar = .current
  ) -> Date {
    let safeInterval = max(minIntervalMinutes, min(maxIntervalMinutes, intervalMinutes))
    let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
    let hour = components.hour ?? 0
    let minute = components.minute ?? 0
    let minutesSinceMidnight = hour * 60 + minute
    let nextSlotMinutes = ((minutesSinceMidnight / safeInterval) + 1) * safeInterval

    var startOfDayComponents = DateComponents()
    startOfDayComponents.year = components.year
    startOfDayComponents.month = components.month
    startOfDayComponents.day = components.day
    startOfDayComponents.hour = 0
    startOfDayComponents.minute = 0
    startOfDayComponents.second = 0

    let startOfDay = calendar.date(from: startOfDayComponents) ?? now

    if nextSlotMinutes >= minutesPerDay {
      return calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? now.addingTimeInterval(60)
    }

    var targetComponents = startOfDayComponents
    targetComponents.hour = nextSlotMinutes / 60
    targetComponents.minute = nextSlotMinutes % 60
    targetComponents.second = 0
    return calendar.date(from: targetComponents) ?? startOfDay.addingTimeInterval(TimeInterval(nextSlotMinutes * 60))
  }

  static func isInQuietHours(
    target: Date,
    enabled: Bool,
    startMinute: Int,
    endMinute: Int,
    calendar: Calendar = .current
  ) -> Bool {
    guard enabled, startMinute != endMinute else { return false }
    let components = calendar.dateComponents([.hour, .minute], from: target)
    let currentMinute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
    if startMinute < endMinute {
      return currentMinute >= startMinute && currentMinute < endMinute
    } else {
      return currentMinute >= startMinute || currentMinute < endMinute
    }
  }

  static func formatAnnouncementJa(
    for target: Date,
    calendar: Calendar = .current
  ) -> String {
    let components = calendar.dateComponents([.hour, .minute], from: target)
    let hour = components.hour ?? 0
    let minute = components.minute ?? 0
    if minute == 0 {
      return "\(hour)時ちょうどです"
    }
    return "\(hour)時\(minute)分です"
  }

  static func epochMs(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1000.0).rounded())
  }

  static func date(fromEpochMs ms: Int64) -> Date {
    Date(timeIntervalSince1970: Double(ms) / 1000.0)
  }
}
