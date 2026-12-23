import Foundation

/// Pure calendar-day math for Personal Goals, shared by the main list's
/// "Last progress: X days ago" label and the activity heatmap. Every date
/// here is a server-issued "YYYY-MM-DD" calendar-day string, never a raw
/// `Date`/`TimeZone` value - parsing and diffing through UTC-midnight
/// `DateComponents` (mirroring the backend's own `daysBetween`) sidesteps
/// DST and local-timezone drift entirely, since there's no "time of day"
/// involved anywhere in these calculations.
enum PersonalGoalDateMath {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// nil for a malformed date string rather than a crash or a silently
    /// wrong value - callers treat that the same as "unknown".
    static func dateComponents(from dateString: String) -> DateComponents? {
        let parts = dateString.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        return DateComponents(year: year, month: month, day: day)
    }

    static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard let fromComponents = dateComponents(from: from), let toComponents = dateComponents(from: to),
              let fromDate = utcCalendar.date(from: fromComponents),
              let toDate = utcCalendar.date(from: toComponents)
        else { return nil }
        return utcCalendar.dateComponents([.day], from: fromDate, to: toDate).day
    }

    /// "Last progress: Yesterday" / "Last progress: 3 days ago" - nil when
    /// there's nothing to show (checked in today already, or never checked
    /// in at all), since those cases use a different indicator in the UI.
    static func lastProgressLabel(lastCheckInDate: String?, checkedInToday: Bool, today: String) -> String? {
        guard !checkedInToday, let lastCheckInDate, let days = daysBetween(lastCheckInDate, today), days > 0 else {
            return nil
        }
        if days == 1 { return "Last progress: Yesterday" }
        return "Last progress: \(days) days ago"
    }

    // MARK: - Month grid (activity heatmap)

    /// One cell in a month's heatmap grid - nil `day`/`dateString` pads the
    /// grid out to a full week before the 1st and after the last day.
    struct HeatmapDay {
        let day: Int?
        let dateString: String?
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        guard let date = utcCalendar.date(from: DateComponents(year: year, month: month)),
              let range = utcCalendar.range(of: .day, in: .month, for: date)
        else { return 30 }
        return range.count
    }

    /// 1 = Sunday ... 7 = Saturday, matching `Calendar`'s own `.weekday`.
    static func weekdayOfFirst(year: Int, month: Int) -> Int {
        guard let date = utcCalendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return 1 }
        return utcCalendar.component(.weekday, from: date)
    }

    static func monthGrid(year: Int, month: Int) -> [HeatmapDay] {
        let leadingBlanks = weekdayOfFirst(year: year, month: month) - 1
        let totalDays = daysInMonth(year: year, month: month)

        var cells = Array(repeating: HeatmapDay(day: nil, dateString: nil), count: leadingBlanks)
        for day in 1...totalDays {
            cells.append(HeatmapDay(day: day, dateString: String(format: "%04d-%02d-%02d", year, month, day)))
        }
        while cells.count % 7 != 0 {
            cells.append(HeatmapDay(day: nil, dateString: nil))
        }
        return cells
    }

    static func monthTitle(year: Int, month: Int) -> String {
        guard let date = utcCalendar.date(from: DateComponents(year: year, month: month, day: 1)) else {
            return "\(month)/\(year)"
        }
        let formatter = DateFormatter()
        formatter.calendar = utcCalendar
        formatter.timeZone = utcCalendar.timeZone
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }
}
