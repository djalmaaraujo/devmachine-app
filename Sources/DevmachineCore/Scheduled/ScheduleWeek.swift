import Foundation

/// Where each scheduled task lands in the days ahead, for the Scheduled
/// page's week. The firing rules are the CLI's (`internal/scheduled/
/// schedule.go`), so the week agrees with `next_run_at`: a schedule fires in
/// its own timezone, and a monthly day past the month's end is its last day.
public enum ScheduleWeek {
    /// One run at a set time.
    public struct Run: Equatable, Sendable, Identifiable {
        public let taskID: String
        public let date: Date
        /// Minutes after midnight on the viewer's clock, which is where the
        /// run is drawn; the schedule's own timezone may say another hour.
        public let minute: Int

        public var id: String { "\(taskID)@\(Int(date.timeIntervalSince1970))" }

        public var clock: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    }

    public struct Day: Equatable, Sendable, Identifiable {
        /// Midnight on the viewer's clock.
        public let start: Date
        public let runs: [Run]
        /// The tasks that run every hour on this day. They are listed once,
        /// not drawn 24 times.
        public let hourly: [String]

        public var id: Date { start }
    }

    /// The `count` days from today on the viewer's `calendar`, with every
    /// run still to come. A paused or finished task has none.
    public static func days(
        _ tasks: [(id: String, task: ScheduledTask)], from now: Date, calendar: Calendar, count: Int = 7
    ) -> [Day] {
        let today = calendar.startOfDay(for: now)
        let starts = (0...count).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        guard starts.count == count + 1, let end = starts.last, now < end else { return [] }
        let live = tasks.filter { !$0.task.paused && !$0.task.done }

        var runs = [[Run]](repeating: [], count: count)
        var hourly = [[String]](repeating: [], count: count)
        for (id, task) in live {
            // The CLI's next run is strictly after now.
            let dates = occurrences(of: task.schedule, in: now..<end).filter { $0 > now }
            for date in dates {
                guard let index = starts.lastIndex(where: { $0 <= date }), index < count else { continue }
                if task.schedule.every == "hourly" {
                    if hourly[index].last != id { hourly[index].append(id) }
                } else {
                    let parts = calendar.dateComponents([.hour, .minute], from: date)
                    runs[index].append(Run(taskID: id, date: date, minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0)))
                }
            }
        }
        return (0..<count).map { index in
            Day(start: starts[index], runs: runs[index].sorted { ($0.date, $0.taskID) < ($1.date, $1.taskID) },
                hourly: hourly[index])
        }
    }

    /// Every time `schedule` fires in `range`, oldest first. A schedule the
    /// CLI would refuse (no such timezone, no clock time) never fires.
    public static func occurrences(of schedule: ScheduledSchedule, in range: Range<Date>) -> [Date] {
        guard let zone = TimeZone(identifier: schedule.timezone) else { return [] }
        // The CLI counts on the Gregorian calendar whatever this Mac uses.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone

        if schedule.every == "hourly" { return hourly(schedule, in: range, calendar: calendar) }
        guard let clock = clock(schedule.at) else { return [] }

        let first = calendar.startOfDay(for: range.lowerBound)
        var found: [Date] = []
        for offset in 0...maxDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first), day < range.upperBound else { break }
            guard fires(schedule, on: day, calendar: calendar) else { continue }
            var parts = calendar.dateComponents([.year, .month, .day], from: day)
            parts.hour = clock.hour
            parts.minute = clock.minute
            if let date = calendar.date(from: parts), range.contains(date) { found.append(date) }
        }
        return found
    }

    /// Where runs at `minutes` after midnight (sorted) go in a column
    /// `height` tall that shows the whole day: each at its time, pushed
    /// down or up just enough not to cover its neighbour. What cannot fit
    /// is nil, the latest first.
    public static func stack(minutes: [Int], height: Double, chip: Double, gap: Double) -> [Double?] {
        guard chip > 0, height >= chip else { return minutes.map { _ in nil } }
        let fits = min(minutes.count, Int((height + gap) / (chip + gap)))
        var offsets = minutes.prefix(fits).map { height * Double($0) / 1440 }
        for index in offsets.indices.dropFirst() {
            offsets[index] = max(offsets[index], offsets[index - 1] + chip + gap)
        }
        for index in offsets.indices.reversed() {
            let limit = index == offsets.count - 1 ? height - chip : offsets[index + 1] - chip - gap
            offsets[index] = max(0, min(offsets[index], limit))
        }
        return offsets.map(Optional.some) + [Double?](repeating: nil, count: minutes.count - fits)
    }

    private static let maxDays = 400
    private static let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    private static func hourly(_ schedule: ScheduledSchedule, in range: Range<Date>, calendar: Calendar) -> [Date] {
        guard let minute = schedule.minute, (0...59).contains(minute) else { return [] }
        var parts = calendar.dateComponents([.year, .month, .day, .hour], from: range.lowerBound)
        parts.minute = minute
        guard var date = calendar.date(from: parts) else { return [] }
        // Real hours from there, as the CLI adds them, so a clock change
        // neither skips nor repeats a run.
        while date < range.lowerBound { date += 3600 }
        var found: [Date] = []
        while date < range.upperBound, found.count < maxDays * 24 {
            found.append(date)
            date += 3600
        }
        return found
    }

    private static func clock(_ at: String?) -> (hour: Int, minute: Int)? {
        guard let at, at.count == 5 else { return nil }
        let parts = at.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0.count == 2 }),
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        return (hour, minute)
    }

    private static func fires(_ schedule: ScheduledSchedule, on day: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        guard let year = parts.year, let month = parts.month, let dayOfMonth = parts.day, let weekday = parts.weekday
        else { return false }
        switch schedule.every {
        case "daily":
            return true
        case "weekdays":
            return (2...6).contains(weekday)
        case "weekly":
            return weekdays[weekday - 1] == schedule.weekday
        case "monthly":
            guard let wanted = schedule.day, (1...31).contains(wanted) else { return false }
            let last = calendar.range(of: .day, in: .month, for: day)?.count ?? 31
            return dayOfMonth == min(wanted, last)
        case "once":
            return String(format: "%04d-%02d-%02d", year, month, dayOfMonth) == schedule.date
        default:
            return false
        }
    }
}
