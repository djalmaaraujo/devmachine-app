import Foundation

/// When one item of a heatmap happened. A day written as a day is that day
/// wherever the Mac is; a moment is placed in the calendar's time zone.
public enum HeatmapDate {
    public struct Stamp: Equatable, Sendable {
        public let date: Date
        /// False for a plain day: it has no hour to draw.
        public let hasTime: Bool
    }

    private static var written: Regex<(Substring, Substring, Substring, Substring, Substring?, Substring?, Substring?, Substring?)> {
        /(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:[.,]\d+)?)?[ ]?(Z|z|[+-]\d{2}(?::?\d{2})?)?)?/
            .matchingSemantics(.unicodeScalar)
    }

    /// Above this a Unix time is milliseconds: seconds reach it only in the
    /// year 5138.
    static let millisecondsFrom: Double = 1e11

    public static func parse(_ value: WidgetValue, calendar: Calendar) -> Stamp? {
        switch value {
        case .int, .double:
            return value.number.flatMap(unix)
        case let .string(text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let number = Double(trimmed), trimmed.wholeMatch(of: /-?\d+(\.\d+)?/) != nil { return unix(number) }
            return parse(trimmed, calendar: calendar)
        default:
            return nil
        }
    }

    private static func unix(_ number: Double) -> Stamp? {
        guard number.isFinite, number >= 0 else { return nil }
        let seconds = number >= millisecondsFrom ? number / 1000 : number
        guard seconds < millisecondsFrom else { return nil }
        return Stamp(date: Date(timeIntervalSince1970: seconds), hasTime: true)
    }

    private static func parse(_ text: String, calendar: Calendar) -> Stamp? {
        guard let match = text.wholeMatch(of: written),
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { return nil }
        var parts = DateComponents(year: year, month: month, day: day)
        guard let hourText = match.4, let minuteText = match.5 else {
            return date(parts, in: calendar).map { Stamp(date: $0, hasTime: false) }
        }
        parts.hour = Int(hourText)
        parts.minute = Int(minuteText)
        parts.second = match.6.flatMap { Int($0) } ?? 0
        guard let zone = match.7 else {
            return date(parts, in: calendar).map { Stamp(date: $0, hasTime: true) }
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        guard let moment = date(parts, in: utc), let offset = offset(String(zone)) else { return nil }
        return Stamp(date: moment.addingTimeInterval(-offset), hasTime: true)
    }

    /// Nil for a day no calendar has, such as February 30: the calendar
    /// would roll it into March, and a wrong day is worse than none.
    private static func date(_ parts: DateComponents, in calendar: Calendar) -> Date? {
        guard let date = calendar.date(from: parts) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard back.year == parts.year, back.month == parts.month, back.day == parts.day else { return nil }
        if let hour = parts.hour, let minute = parts.minute {
            guard (0..<24).contains(hour), (0..<60).contains(minute), (0..<61).contains(parts.second ?? 0) else { return nil }
        }
        return date
    }

    private static func offset(_ zone: String) -> TimeInterval? {
        if zone == "Z" || zone == "z" { return 0 }
        let digits = zone.dropFirst().filter(\.isNumber)
        guard digits.count == 2 || digits.count == 4, let hours = Int(digits.prefix(2)) else { return nil }
        let minutes = digits.count == 4 ? Int(digits.suffix(2)) ?? 0 : 0
        guard hours <= 14, minutes < 60 else { return nil }
        return Double(hours * 3600 + minutes * 60) * (zone.hasPrefix("-") ? -1 : 1)
    }
}

/// The items a heatmap could read, and how many it could not.
public struct HeatmapData: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public let date: Date
        public let hasTime: Bool
        public let value: Double
    }

    public let items: [Item]
    /// Items whose date could not be read, or whose value is there and is
    /// not a number. They are left out, never drawn as zero.
    public let skipped: Int

    public var hasTimes: Bool { items.contains(where: \.hasTime) }

    public static let defaultDate = "{{item.date}}"
    public static let defaultValue = "{{item.value}}"

    public init(items: [Item], skipped: Int = 0) {
        self.items = items
        self.skipped = skipped
    }

    public static func read(output: SourceOutput, view: WidgetView, calendar: Calendar) throws -> HeatmapData {
        let elements = try ItemList.elements(of: output, at: view.items)
        var items: [Item] = []
        var skipped = 0
        for element in elements {
            guard let stamp = HeatmapDate.parse(
                ItemList.value(view.dateTemplate ?? defaultDate, of: element), calendar: calendar),
                let value = amount(ItemList.value(view.value ?? defaultValue, of: element))
            else {
                skipped += 1
                continue
            }
            items.append(Item(date: stamp.date, hasTime: stamp.hasTime, value: value))
        }
        return HeatmapData(items: items, skipped: skipped)
    }

    /// An item with no value is one event. A value that is there and is
    /// not a number is nil: the item is left out.
    static func amount(_ value: WidgetValue) -> Double? {
        switch value {
        case .null: return 1
        case let .string(text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return 1 }
            guard let number = Double(trimmed), number.isFinite else { return nil }
            return number
        case .int, .double:
            guard let number = value.number, number.isFinite else { return nil }
            return number
        case .bool, .list, .object:
            return nil
        }
    }
}

/// Activity binned into cells: days in columns of weeks, the last days in
/// one row, or the last 7 days by hour.
public struct HeatmapModel: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        /// One row of days, the last one today.
        case strip
        /// Seven rows of weekdays, one column per week, the last one this week.
        case weeks
        /// One row per day and 24 columns of hours.
        case hours
    }

    public struct Cell: Equatable, Sendable {
        public let column: Int
        public let row: Int
        /// The start of the day, or of the hour.
        public let start: Date
        public let value: Double
        /// 0 for nothing, 1...4 by the share of the highest cell.
        public let level: Int
        /// A day or an hour that has not come yet: drawn as a gap.
        public let isFuture: Bool
    }

    public let mode: Mode
    public let columns: Int
    public let rows: Int
    public let cells: [Cell]
    /// The highest cell: the dark end of the legend.
    public let peak: Double
    public let skipped: Int

    public static let levels = 4
    public static let hourDays = 7

    public func cell(column: Int, row: Int) -> Cell? {
        guard column >= 0, column < columns, row >= 0, row < rows else { return nil }
        let index = mode == .hours ? row * columns + column : column * rows + row
        return index < cells.count ? cells[index] : nil
    }

    static func level(_ value: Double, peak: Double) -> Int {
        guard value > 0, peak > 0 else { return 0 }
        return Swift.min(levels, Swift.max(1, Int((value / peak * Double(levels)).rounded(.up))))
    }

    /// `count` is how many days a strip draws, or how many weeks.
    public static func days(
        _ data: HeatmapData, mode: Mode, count: Int, calendar: Calendar, now: Date
    ) -> HeatmapModel {
        let today = calendar.startOfDay(for: now)
        var sums: [Date: Double] = [:]
        for item in data.items { sums[calendar.startOfDay(for: item.date), default: 0] += item.value }
        let count = Swift.max(1, count)
        let rows = mode == .weeks ? 7 : 1
        let first: Date
        if mode == .weeks {
            let weekday = calendar.component(.weekday, from: today)
            let intoWeek = (weekday - calendar.firstWeekday + 7) % 7
            first = calendar.date(byAdding: .day, value: -intoWeek - 7 * (count - 1), to: today) ?? today
        } else {
            first = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today
        }
        var drawn: [(column: Int, row: Int, start: Date, value: Double, isFuture: Bool)] = []
        for column in 0..<count {
            for row in 0..<rows {
                // Calendar days, never 86 400 s: a day a clock change made
                // 23 or 25 hours long is still one cell.
                let start = calendar.date(byAdding: .day, value: column * rows + row, to: first) ?? first
                let day = calendar.startOfDay(for: start)
                drawn.append((column, row, day, sums[day] ?? 0, day > today))
            }
        }
        let peak = drawn.filter { !$0.isFuture }.map(\.value).max() ?? 0
        return HeatmapModel(
            mode: mode == .weeks ? .weeks : .strip, columns: count, rows: rows,
            cells: drawn.map {
                Cell(column: $0.column, row: $0.row, start: $0.start, value: $0.isFuture ? 0 : $0.value,
                     level: $0.isFuture ? 0 : level($0.value, peak: peak), isFuture: $0.isFuture)
            },
            peak: Swift.max(0, peak), skipped: data.skipped)
    }

    /// The last `hourDays` days, one row each, by the hour. Only items
    /// that carry a time count: a plain day has no hour.
    public static func hours(_ data: HeatmapData, calendar: Calendar, now: Date) -> HeatmapModel {
        struct Slot: Hashable {
            let day: Date
            let hour: Int
        }
        let today = calendar.startOfDay(for: now)
        let thisHour = calendar.component(.hour, from: now)
        var sums: [Slot: Double] = [:]
        for item in data.items where item.hasTime {
            sums[Slot(day: calendar.startOfDay(for: item.date), hour: calendar.component(.hour, from: item.date)), default: 0]
                += item.value
        }
        var drawn: [(column: Int, row: Int, start: Date, value: Double, isFuture: Bool)] = []
        for row in 0..<hourDays {
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: row - (hourDays - 1), to: today) ?? today)
            for hour in 0..<24 {
                let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
                    ?? day.addingTimeInterval(Double(hour) * 3600)
                let isFuture = day > today || (day == today && hour > thisHour)
                drawn.append((hour, row, start, sums[Slot(day: day, hour: hour)] ?? 0, isFuture))
            }
        }
        let peak = drawn.filter { !$0.isFuture }.map(\.value).max() ?? 0
        return HeatmapModel(
            mode: .hours, columns: 24, rows: hourDays,
            cells: drawn.map {
                Cell(column: $0.column, row: $0.row, start: $0.start, value: $0.isFuture ? 0 : $0.value,
                     level: $0.isFuture ? 0 : level($0.value, peak: peak), isFuture: $0.isFuture)
            },
            peak: Swift.max(0, peak), skipped: data.skipped)
    }

    public static func make(_ data: HeatmapData, layout: HeatmapLayout, calendar: Calendar, now: Date) -> HeatmapModel {
        switch layout.mode {
        case .hours: return hours(data, calendar: calendar, now: now)
        case .weeks, .strip: return days(data, mode: layout.mode, count: layout.columns, calendar: calendar, now: now)
        }
    }

    /// What a press on a cell says: "Mar 3, 2026: 12 commits".
    public func caption(_ cell: Cell, view: WidgetView, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = mode == .hours ? "MMM d, HH:00" : "MMM d, yyyy"
        let when = formatter.string(from: cell.start)
        if cell.isFuture { return "\(when): not yet" }
        return "\(when): \(NumberText.format(cell.value, format: view.format, unit: view.unit))"
    }

    /// The first three letters of each row's weekday, for the hours mode.
    public func rowLabel(_ row: Int, calendar: Calendar) -> String {
        guard let cell = cell(column: 0, row: row) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE"
        return formatter.string(from: cell.start)
    }
}

/// What a heatmap draws in the room it has under its title, in points at
/// 100%: the frame decides the mode and how many days or weeks fit.
public struct HeatmapLayout: Equatable, Sendable {
    public let mode: HeatmapModel.Mode
    public let columns: Int
    public let rows: Int
    public let cellWidth: Double
    public let cellHeight: Double
    public let showsLegend: Bool
    /// The weekday of each row, in the hours mode.
    public let labelWidth: Double

    public static let gap: Double = 2
    public static let smallest: Double = 8
    public static let largest: Double = 18
    public static let legendHeight: Double = 20
    public static let stripCell: Double = 10
    public static let hoursMinimumWidth: Double = 420
    public static let mostWeeks = 53

    static func gridHeight(rows: Int, cell: Double) -> Double {
        Double(rows) * cell + Double(rows - 1) * gap
    }

    public static func plan(width: Double, height: Double, hasTimes: Bool) -> HeatmapLayout {
        let weeksMinimum = gridHeight(rows: 7, cell: smallest)
        if hasTimes, width >= hoursMinimumWidth, height >= weeksMinimum + legendHeight {
            let label: Double = 30
            let cellWidth = Swift.max(smallest, (width - label - 23 * gap) / 24)
            let cellHeight = Swift.min(largest * 1.5, Swift.max(smallest, (height - legendHeight - 6 * gap) / 7))
            return HeatmapLayout(
                mode: .hours, columns: 24, rows: 7, cellWidth: cellWidth.rounded(.down), cellHeight: cellHeight.rounded(.down),
                showsLegend: true, labelWidth: label)
        }
        if height >= weeksMinimum {
            let showsLegend = height >= weeksMinimum + legendHeight
            let room = height - (showsLegend ? legendHeight : 0)
            let cell = Swift.min(largest, Swift.max(smallest, ((room - 6 * gap) / 7).rounded(.down)))
            let weeks = Swift.min(mostWeeks, Swift.max(1, Int(((width + gap) / (cell + gap)).rounded(.down))))
            return HeatmapLayout(
                mode: .weeks, columns: weeks, rows: 7, cellWidth: cell, cellHeight: cell, showsLegend: showsLegend, labelWidth: 0)
        }
        let showsLegend = height >= smallest + legendHeight
        let cellHeight = Swift.min(24, Swift.max(smallest, height - (showsLegend ? legendHeight : 0)))
        let days = Swift.max(1, Int(((width + gap) / (stripCell + gap)).rounded(.down)))
        return HeatmapLayout(
            mode: .strip, columns: days, rows: 1, cellWidth: stripCell, cellHeight: cellHeight.rounded(.down),
            showsLegend: showsLegend, labelWidth: 0)
    }

    /// The cell under a point of the grid, which a press or a finger slid
    /// across the cells reads; nil outside it. A point in a gap belongs to
    /// the cell before it.
    public func cell(atX x: Double, y: Double) -> (column: Int, row: Int)? {
        let left = x - labelWidth
        guard left >= 0, y >= 0 else { return nil }
        let column = Int(left / (cellWidth + Self.gap))
        let row = Int(y / (cellHeight + Self.gap))
        guard column < columns, row < rows else { return nil }
        return (column, row)
    }

    public var gridWidth: Double { labelWidth + Double(columns) * cellWidth + Double(columns - 1) * Self.gap }
    public var gridHeight: Double { Self.gridHeight(rows: rows, cell: cellHeight) }
}
