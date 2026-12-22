import Foundation

/// The dashboard views: a number read at a glance, with its past or its
/// parts, instead of a line of text.
public enum MetricViews {
    public static let stat = "stat"
    public static let progress = "progress"
    public static let uptime = "uptime"
    public static let grid = "grid"
    public static let top = "top"
    public static let timeseries = "timeseries"
    public static let heatmap = "heatmap"

    public static let kinds: Set<String> = [stat, progress, uptime, grid, top, timeseries, heatmap]

    public static func isMetric(_ kind: String) -> Bool { kinds.contains(PainelViews.family(of: kind)) }
}

/// Which way of a number is the good one.
public enum GoodDirection: String, Hashable, Sendable, CaseIterable {
    case up, down, none
}

/// `warn` and `crit` read in the order they are written. `warn` below
/// `crit` means a high value is the bad one (a disk filling up); `crit`
/// below `warn` means a low value is (a battery running out). With one of
/// them alone, high is bad. With neither, nothing judges the value.
public enum ThresholdLevel {
    public static func of(_ value: Double, warn: Double?, crit: Double?) -> WidgetLevel {
        guard warn != nil || crit != nil else { return .neutral }
        if let warn, let crit, crit < warn {
            if value <= crit { return .bad }
            return value <= warn ? .warn : .ok
        }
        if let crit, value >= crit { return .bad }
        if let warn, value >= warn { return .warn }
        return .ok
    }
}

/// How long ago, in the one unit that reads best: `45s`, `12m`, `3h`.
public enum SpanText {
    public static func short(_ seconds: TimeInterval) -> String {
        let total = Int(Swift.max(0, seconds).rounded())
        if total < 60 { return "\(total)s" }
        if total < 3600 { return "\(total / 60)m" }
        if total < 172_800 { return "\(total / 3600)h" }
        return "\(total / 86_400)d"
    }
}

/// What a view that keeps a past writes down, and how coarsely. A view
/// with a window keeps one point per hundredth of it, so the bounded
/// history always reaches back the whole window.
public enum WidgetHistoryRule {
    public static let pointsPerWindow: Double = 100

    public static func keeps(_ view: WidgetView) -> Bool {
        ["sparkline", MetricViews.stat, MetricViews.uptime, MetricViews.timeseries].contains(view.family)
    }

    /// A time series keeps one layer of points per range instead of one
    /// list: each range has its own bucket.
    public static func keepsLayers(_ view: WidgetView) -> Bool {
        view.family == MetricViews.timeseries
    }

    /// Nil keeps every value as its own point, as a sparkline does. An
    /// uptime bar keeps one point per slice it draws.
    public static func bucket(_ view: WidgetView) -> TimeInterval? {
        switch view.family {
        case MetricViews.stat: return view.windowSeconds / pointsPerWindow
        case MetricViews.uptime: return view.windowSeconds / Double(view.sliceCount)
        default: return nil
        }
    }
}

/// A stat card: the value now, and how it moved since the oldest point its
/// history holds inside the window.
public struct StatModel: Equatable, Sendable {
    public enum Trend: Equatable, Sendable { case up, down, flat }
    public enum Tone: Equatable, Sendable { case good, bad, neutral }

    public struct Change: Equatable, Sendable {
        public let amount: Double
        /// Nil when the older value was 0: no percent says "from nothing".
        public let percent: Double?
        public let trend: Trend
        public let tone: Tone
        /// How far back the older value is; shorter than the window while
        /// the history is still filling.
        public let span: TimeInterval
        public let amountText: String
        public let percentText: String?

        /// "+1.5 GB (12.3%) in 45m", for a reader that cannot see the arrow.
        public var spoken: String {
            let direction = trend == .up ? "up" : trend == .down ? "down" : "unchanged"
            let percent = percentText.map { " (\($0))" } ?? ""
            return "\(direction) \(amountText)\(percent) in \(SpanText.short(span))"
        }
    }

    public let number: String
    public let unit: String?
    public let level: WidgetLevel
    public let change: Change?
    public let series: [Double]

    public static let defaultWindow: TimeInterval = 3600

    public static func make(value: Double, history: [SparklinePoint], view: WidgetView, now: Date) -> StatModel {
        let parts = split(value, view: view)
        let since = now.addingTimeInterval(-view.windowSeconds)
        let window = history.filter { $0.at >= since && $0.at <= now && $0.value.isFinite }
        var change: Change?
        if window.count > 1, let oldest = window.first {
            let amount = value - oldest.value
            let percent = oldest.value == 0 ? nil : amount / abs(oldest.value) * 100
            let trend: Trend = amount > 0 ? .up : amount < 0 ? .down : .flat
            let tone: Tone
            switch (trend, view.good) {
            case (.flat, _), (_, .none): tone = .neutral
            case (.up, .up), (.down, .down): tone = .good
            default: tone = .bad
            }
            change = Change(
                amount: amount, percent: percent, trend: trend, tone: tone, span: now.timeIntervalSince(oldest.at),
                amountText: NumberText.format(abs(amount), format: view.format, unit: view.unit),
                percentText: percent.map { NumberText.plain((abs($0) * 10).rounded() / 10) + "%" })
        }
        return StatModel(
            number: parts.number, unit: parts.unit, level: ThresholdLevel.of(value, warn: view.warn, crit: view.crit),
            change: change, series: window.map(\.value))
    }

    /// The number alone and its unit apart, so the card can draw the unit
    /// smaller. A duration reads as one piece.
    static func split(_ value: Double, view: WidgetView) -> (number: String, unit: String?) {
        switch view.format {
        case .plain: return (NumberText.plain(value), view.unit.flatMap { $0.isEmpty ? nil : $0 })
        case .percent: return (NumberText.plain(value), "%")
        case .duration: return (NumberText.format(value, format: .duration, unit: nil), nil)
        case .bytes:
            let text = NumberText.format(value, format: .bytes, unit: nil)
            guard let space = text.lastIndex(of: " ") else { return (text, nil) }
            return (String(text[..<space]), String(text[text.index(after: space)...]))
        }
    }
}

/// What a stat card has room for, from its content box in points.
public struct StatLayout: Equatable, Sendable {
    public enum Shape: Equatable, Sendable {
        /// The value and its change on one line.
        case line
        /// The value over its change.
        case stacked
        /// The value, its change, and the sparkline in what is left.
        case chart
    }

    public let shape: Shape
    public let numberSize: Double

    public static let stackedMinimum: Double = 44
    public static let chartMinimum: Double = 96

    public static func of(width: Double, height: Double) -> StatLayout {
        if height < stackedMinimum {
            return StatLayout(shape: .line, numberSize: Swift.min(26, Swift.max(13, height)))
        }
        let size = Swift.min(64, Swift.max(22, Swift.min(height * 0.3, width * 0.16)))
        return StatLayout(shape: height < chartMinimum ? .stacked : .chart, numberSize: size)
    }
}

/// A progress ring: a value against a goal, as a share of it.
public struct ProgressModel: Equatable, Sendable {
    /// The filled part of the ring, 0...1 however far past the goal.
    public let fraction: Double
    /// The real share, which may pass 100; nil when the goal is not above
    /// 0, because a share of nothing means nothing.
    public let percent: Double?
    public let percentText: String
    public let level: WidgetLevel
    /// "3.2 GB of 8 GB".
    public let caption: String

    public static let defaultGoal: Double = 100
    public static let noShare = "–"

    public static func make(value: Double, goal: Double, view: WidgetView) -> ProgressModel {
        let caption = NumberText.format(value, format: view.format, unit: view.unit) + " of "
            + NumberText.format(goal, format: view.format, unit: view.unit)
        guard goal > 0, goal.isFinite, value.isFinite else {
            return ProgressModel(fraction: 0, percent: nil, percentText: noShare, level: .neutral, caption: caption)
        }
        let percent = value / goal * 100
        return ProgressModel(
            fraction: Swift.min(1, Swift.max(0, value / goal)), percent: percent,
            percentText: NumberText.plain(percent.rounded()) + "%",
            level: ThresholdLevel.of(percent, warn: view.warn, crit: view.crit), caption: caption)
    }

    /// The goal a view names: a number, or a field of the same JSON answer.
    public static func goal(from output: SourceOutput, view: WidgetView) throws -> Double {
        guard let template = view.goalTemplate else { return view.goal ?? defaultGoal }
        guard case let .json(root) = output, let found = JSONPath.resolve(template, in: root) else {
            throw ValueError(message: "\(template) found nothing in the answer")
        }
        if case .bool = found { throw ValueError(message: "\(template) is \(found.text), not a number") }
        guard let number = found.number, number.isFinite else {
            throw ValueError(message: "\(template) is \"\(String(found.text.prefix(40)))\", not a number")
        }
        return number
    }
}

/// What a progress view has room for, from its content box in points.
public enum ProgressLayout: Equatable, Sendable {
    /// Too short for a ring: the percent beside a bar.
    case bar
    /// A ring of `side` points; `captionBeside` when the box is wide enough
    /// to say "3.2 GB of 8 GB" next to it, `captionInside` when the ring is
    /// large enough to hold it under the percent.
    case ring(side: Double, captionBeside: Bool, captionInside: Bool)

    public static let ringMinimum: Double = 44
    public static let besideMinimum: Double = 96
    public static let insideMinimum: Double = 150

    public static func of(width: Double, height: Double) -> ProgressLayout {
        guard height >= ringMinimum, width >= ringMinimum else { return .bar }
        let side = Swift.min(width, height)
        let beside = width - side >= besideMinimum
        return .ring(side: side, captionBeside: beside, captionInside: !beside && side >= insideMinimum)
    }
}

/// What a state reads as when no rule judges it: the words a health check
/// or a service manager prints.
public enum StateWords {
    public static let ok: Set<String> = [
        "ok", "up", "healthy", "running", "online", "active", "pass", "passing", "passed", "success", "succeeded", "ready",
        "true", "yes", "on",
    ]
    public static let warn: Set<String> = ["warn", "warning", "degraded", "slow", "pending", "starting", "unknown"]

    /// A word outside both lists is down. A number is up when above 0, the
    /// way a toggle reads one.
    public static func level(of value: WidgetValue) -> WidgetLevel {
        switch value {
        case let .bool(flag): return flag ? .ok : .bad
        case .int, .double: return (value.number ?? 0) > 0 ? .ok : .bad
        default:
            let word = value.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if ok.contains(word) { return .ok }
            if warn.contains(word) { return .warn }
            if let number = Double(word) { return number > 0 ? .ok : .bad }
            return .bad
        }
    }
}

/// An uptime bar: the window cut into slices, each coloured by the checks
/// its history holds for that slice, and the share of checks that were up.
public struct UptimeModel: Equatable, Sendable {
    public enum Slice: Equatable, Sendable { case empty, ok, warn, down }

    public struct Detail: Equatable, Sendable {
        public let slice: Slice
        public let start: Date
        public let samples: Int
        public let down: Int
        public let warn: Int
    }

    public let details: [Detail]
    /// Checks that were not down, out of every check in the window; nil
    /// with no check at all.
    public let percent: Double?
    public let percentText: String
    public let samples: Int
    /// How far back the oldest check in the window is: less than the
    /// window while the history is still filling.
    public let covered: TimeInterval

    public var slices: [Slice] { details.map(\.slice) }

    public static let defaultWindow: TimeInterval = 86_400
    public static let defaultSlices = 48
    public static let noHistory = "–"

    /// One check's level. A `status` view's rules judge it; with none, a
    /// URL is up below 400 and anything else reads by `StateWords`. A value
    /// the view cannot pick out is down: nothing showed it was up.
    public static func level(of output: SourceOutput, view: WidgetView) -> WidgetLevel {
        guard let model = try? StatusModel.make(output: output, view: view) else { return .bad }
        if model.level != .neutral { return model.level }
        guard let value = try? ValueExtraction.value(from: output, view: view) else { return .bad }
        return StateWords.level(of: value)
    }

    public static func make(history: [SparklinePoint], view: WidgetView, now: Date) -> UptimeModel {
        let count = view.sliceCount
        let bucket = view.windowSeconds / Double(count)
        let last = (now.timeIntervalSince1970 / bucket).rounded(.down)
        let first = last - Double(count - 1)
        var samples = [Int](repeating: 0, count: count)
        var down = [Int](repeating: 0, count: count)
        var warn = [Int](repeating: 0, count: count)
        var oldest: Date?
        for point in history {
            let index = (point.at.timeIntervalSince1970 / bucket).rounded(.down) - first
            guard index >= 0, index < Double(count) else { continue }
            let slot = Int(index)
            samples[slot] += Swift.max(1, point.samples ?? 1)
            down[slot] += point.down ?? (point.value >= 2 ? 1 : 0)
            warn[slot] += point.warn ?? (point.value == 1 ? 1 : 0)
            oldest = Swift.min(oldest ?? point.at, point.at)
        }
        let details = (0..<count).map { slot in
            Detail(
                slice: slice(samples: samples[slot], down: down[slot], warn: warn[slot]),
                start: Date(timeIntervalSince1970: (first + Double(slot)) * bucket), samples: samples[slot],
                down: Swift.min(down[slot], samples[slot]), warn: warn[slot])
        }
        let total = samples.reduce(0, +)
        let bad = details.map(\.down).reduce(0, +)
        let percent = total > 0 ? Double(total - bad) / Double(total) * 100 : nil
        return UptimeModel(
            details: details, percent: percent, percentText: percent.map(text) ?? noHistory, samples: total,
            covered: oldest.map { Swift.min(view.windowSeconds, Swift.max(0, now.timeIntervalSince($0))) } ?? 0)
    }

    /// A slice is down when at least half its checks were, a warning when
    /// any was down or a warning, and up only when every check was.
    static func slice(samples: Int, down: Int, warn: Int) -> Slice {
        guard samples > 0 else { return .empty }
        if down * 2 >= samples { return .down }
        return down > 0 || warn > 0 ? .warn : .ok
    }

    /// Cut, never rounded up: 99.97 reads 99.9%, so "100%" means no check
    /// was down.
    static func text(_ percent: Double) -> String {
        NumberText.plain((percent * 10).rounded(.down) / 10) + "%"
    }

    /// What a pressed slice says: "3h ago: 9 of 12 checks up".
    public func caption(for index: Int, now: Date) -> String? {
        guard details.indices.contains(index) else { return nil }
        let detail = details[index]
        let age = Swift.max(0, now.timeIntervalSince(detail.start))
        let when = index == details.count - 1 ? "Now" : "\(SpanText.short(age)) ago"
        guard detail.samples > 0 else { return "\(when): no checks" }
        let checks = detail.samples == 1 ? "check" : "checks"
        return "\(when): \(detail.samples - detail.down) of \(detail.samples) \(checks) up"
    }

    /// "over 3h", or why there is nothing to show yet.
    public var coverage: String {
        samples > 0 ? "over \(SpanText.short(covered))" : "No history yet"
    }
}

/// Where each slice of a strip sits, so a press finds its slice.
public enum UptimeStrip {
    /// The gap closes when the slices get thin.
    public static func gap(width: Double, count: Int) -> Double {
        guard count > 1 else { return 0 }
        let each = width / Double(count)
        return each >= 6 ? 2 : each >= 3 ? 1 : 0
    }

    public static func sliceWidth(width: Double, count: Int) -> Double {
        guard count > 0 else { return 0 }
        return Swift.max(0, (width - gap(width: width, count: count) * Double(count - 1)) / Double(count))
    }

    public static func index(at x: Double, width: Double, count: Int) -> Int? {
        guard count > 0, width > 0, x >= 0, x <= width else { return nil }
        return Swift.min(count - 1, Int(x / width * Double(count)))
    }
}

/// The items a view draws one by one: a JSON array, at the root of the
/// answer or where `view.items` points.
public enum ItemList {
    public static func elements(of output: SourceOutput, at template: String?) throws -> [WidgetValue] {
        guard case let .json(root) = output else { throw ValueError(message: "this view needs a JSON array") }
        guard let template else {
            guard case let .list(items) = root else {
                throw ValueError(message: "the answer is not a JSON array: name the list with items, such as \"{{json.services}}\"")
            }
            return items
        }
        guard let found = JSONPath.resolve(template, in: root) else {
            throw ValueError(message: "\(template) found nothing in the answer")
        }
        guard case let .list(items) = found else { throw ValueError(message: "\(template) is not a JSON array") }
        return items
    }

    /// One `{{item.path}}` alone keeps the JSON value's type, so a number
    /// stays a number; text around templates makes it text. A path the
    /// item does not have is empty text.
    public static func value(_ template: String, of element: WidgetValue) -> WidgetValue {
        if let match = template.trimmingCharacters(in: .whitespaces).wholeMatch(of: ListModel.itemTemplate) {
            guard let path = match.1 else { return element }
            return JSONPath.value(String(path), in: element) ?? .string("")
        }
        return .string(template.replacing(ListModel.itemTemplate) { match in
            guard let path = match.1 else { return element.text }
            return JSONPath.value(String(path), in: element)?.text ?? ""
        })
    }
}

/// A status grid: one cell per item, coloured by its state, and how many
/// are up, a warning or down.
public struct StatusGridModel: Equatable, Sendable {
    public struct Cell: Equatable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let state: String
        public let level: WidgetLevel

        /// "api: degraded", what a press or a screen reader says.
        public var spoken: String { state.isEmpty || state == name ? name : "\(name): \(state)" }
    }

    public let cells: [Cell]
    public let ok: Int
    public let warn: Int
    public let down: Int

    public static let defaultName = "{{item.name}}"
    public static let defaultState = "{{item.state}}"

    /// The view's `ok` and `warn` rules judge each state; with neither, the
    /// usual words do (`StateWords`). An item no rule passes is down.
    public static func make(output: SourceOutput, view: WidgetView) throws -> StatusGridModel {
        make(elements: try ItemList.elements(of: output, at: view.items), view: view)
    }

    public static func make(elements: [WidgetValue], view: WidgetView) -> StatusGridModel {
        let ruled = view.okRule != nil || view.warnRule != nil
        let cells = elements.enumerated().map { index, element -> Cell in
            let state = ItemList.value(view.stateTemplate ?? defaultState, of: element)
            let level: WidgetLevel
            if !ruled {
                level = StateWords.level(of: state)
            } else if view.okRule?.matches(number: state.number, text: state.text) == true {
                level = .ok
            } else if view.warnRule?.matches(number: state.number, text: state.text) == true {
                level = .warn
            } else {
                level = .bad
            }
            let name = ItemList.value(view.nameTemplate ?? defaultName, of: element).text
            return Cell(id: index, name: name.isEmpty ? "Item \(index + 1)" : name, state: state.text, level: level)
        }
        return StatusGridModel(
            cells: cells, ok: cells.filter { $0.level == .ok }.count, warn: cells.filter { $0.level == .warn }.count,
            down: cells.filter { $0.level == .bad }.count)
    }

    /// "12 up, 2 warnings, 1 down".
    public var spoken: String {
        "\(ok) up, \(warn) \(warn == 1 ? "warning" : "warnings"), \(down) down"
    }

    /// The points the three counts need side by side, from their digits.
    public var countsWidth: Double {
        62 + 7 * Double(String(ok).count + String(warn).count + String(down).count)
    }
}

/// How a grid's cells fill a box. Cells wide enough carry their name;
/// otherwise they are squares as large as the box allows, and a box too
/// small for every item at the smallest square ends in a "+N" count.
public struct StatusGridLayout: Equatable, Sendable {
    public let named: Bool
    public let columns: Int
    public let cellWidth: Double
    public let cellHeight: Double
    public let gap: Double
    /// Items drawn, and how many the "+N" cell stands for.
    public let shown: Int
    public let more: Int

    public static let namedWidth: Double = 88
    public static let namedHeight: Double = 28
    public static let namedTallest: Double = 44
    public static let largest: Double = 64
    public static let smallest: Double = 10
    /// The cells the "+N" count takes the place of, so its digits fit.
    public static let moreCells = 3

    public static func of(count: Int, width: Double, height: Double) -> StatusGridLayout {
        guard count > 0, width > 0, height > 0 else {
            return StatusGridLayout(named: false, columns: 1, cellWidth: 0, cellHeight: 0, gap: 0, shown: 0, more: Swift.max(0, count))
        }
        let gap = 4.0
        let namedColumns = Swift.min(count, Int((width + gap) / (namedWidth + gap)))
        if namedColumns >= 1 {
            let rows = Int((Double(count) / Double(namedColumns)).rounded(.up))
            let each = (height - gap * Double(rows - 1)) / Double(rows)
            if each >= namedHeight {
                return StatusGridLayout(
                    named: true, columns: namedColumns, cellWidth: (width - gap * Double(namedColumns - 1)) / Double(namedColumns),
                    cellHeight: Swift.min(namedTallest, each), gap: gap, shown: count, more: 0)
            }
        }
        var best: (columns: Int, cell: Double)?
        for columns in 1...count {
            let rows = Int((Double(count) / Double(columns)).rounded(.up))
            let cell = Swift.min((width - gap * Double(columns - 1)) / Double(columns), (height - gap * Double(rows - 1)) / Double(rows))
            if cell > (best?.cell ?? 0) { best = (columns, cell) }
        }
        if let best, best.cell >= smallest {
            let cell = Swift.min(largest, best.cell)
            return StatusGridLayout(named: false, columns: best.columns, cellWidth: cell, cellHeight: cell, gap: gap, shown: count, more: 0)
        }
        let tight = 2.0
        let cell = Swift.min(smallest, height)
        let columns = Swift.max(1, Int((width + tight) / (cell + tight)))
        let rows = Swift.max(1, Int((height + tight) / (cell + tight)))
        let room = columns * rows
        guard room < count else {
            return StatusGridLayout(named: false, columns: columns, cellWidth: cell, cellHeight: cell, gap: tight, shown: count, more: 0)
        }
        guard width >= Double(moreCells) * cell + Double(moreCells - 1) * tight else {
            return StatusGridLayout(named: false, columns: 1, cellWidth: 0, cellHeight: 0, gap: 0, shown: 0, more: count)
        }
        let shown = Swift.max(0, room - moreCells)
        return StatusGridLayout(
            named: false, columns: columns, cellWidth: cell, cellHeight: cell, gap: tight, shown: shown, more: count - shown)
    }

    /// The width of the "+N" count: the cells it replaced, and their gaps.
    public var moreWidth: Double {
        Double(Self.moreCells) * cellWidth + Double(Self.moreCells - 1) * gap
    }

    public var rows: Int {
        guard cellWidth > 0 else { return 0 }
        let drawn = shown + (more > 0 ? Self.moreCells : 0)
        return Int((Double(drawn) / Double(Swift.max(1, columns))).rounded(.up))
    }
}

/// How a top list orders its items before it cuts them at `limit`.
public enum TopSort: String, Hashable, Sendable, CaseIterable {
    case desc, asc, none
}

/// A top list: the items of a JSON array by their number, each with a bar
/// as long as its share of the largest.
public struct TopModel: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let value: Double
        public let text: String
        /// 0...1 of the bar's scale.
        public let fraction: Double
        public let level: WidgetLevel
    }

    public let rows: [Row]
    /// Items with a number that `limit` left out.
    public let more: Int
    /// Items whose value was not a number; they are left out, never drawn
    /// as zero.
    public let skipped: Int

    public static let defaultLimit = 5
    public static let defaultName = "{{item.name}}"

    public static func make(output: SourceOutput, view: WidgetView) throws -> TopModel {
        let elements = try ItemList.elements(of: output, at: view.items)
        let template = view.value ?? "{{item}}"
        var found: [(index: Int, name: String, value: Double)] = []
        for (index, element) in elements.enumerated() {
            let read = ItemList.value(template, of: element)
            if case .bool = read { continue }
            guard let number = read.number, number.isFinite else { continue }
            let name = ItemList.value(view.nameTemplate ?? defaultName, of: element).text
            found.append((index, name.isEmpty ? "Item \(index + 1)" : name, number))
        }
        if found.isEmpty, !elements.isEmpty {
            throw ValueError(message: "no item has a number at \(template)")
        }
        switch view.sort {
        case .desc: found.sort { $0.value != $1.value ? $0.value > $1.value : $0.index < $1.index }
        case .asc: found.sort { $0.value != $1.value ? $0.value < $1.value : $0.index < $1.index }
        case .none: break
        }
        let kept = found.prefix(Swift.max(1, view.limit ?? defaultLimit))
        let scale = view.max ?? kept.map(\.value).max() ?? 0
        let rows = kept.map { item in
            Row(
                id: item.index, name: item.name, value: item.value,
                text: NumberText.format(item.value, format: view.format, unit: view.unit),
                fraction: scale > 0 ? Swift.min(1, Swift.max(0, item.value / scale)) : 0,
                level: ThresholdLevel.of(item.value, warn: view.warn, crit: view.crit))
        }
        return TopModel(rows: rows, more: found.count - rows.count, skipped: elements.count - found.count)
    }
}

/// A time series: the points of one range placed in a unit square, with
/// the lowest, highest and last value written out.
public struct TimeSeriesModel: Equatable, Sendable {
    public struct Dot: Equatable, Sendable {
        /// 0 at the start of the range, 1 now.
        public let x: Double
        /// 0 at the lowest value drawn, 1 at the highest; 0.5 on a flat line.
        public let y: Double
        public let value: Double
    }

    public let dots: [Dot]
    public let last: Double?
    public let lastText: String
    public let minText: String
    public let maxText: String
    /// How far back the oldest point drawn is: shorter than the range
    /// while the history is still filling, or after a gap.
    public let span: TimeInterval
    public let range: TimeSeriesRange

    /// A line needs two points; one point is a value, not a past.
    public var isCollecting: Bool { dots.count < 2 }

    /// "12m of 24h" while the history reaches less far back than the range.
    public var coverage: String? {
        guard !isCollecting, span < range.seconds * 0.9 else { return nil }
        return "\(SpanText.short(span)) of \(range.rawValue)"
    }

    /// `current` is the value the last run gave, when there is one: it is
    /// what "last" says even before it is a point.
    public static func make(
        points: [SparklinePoint], range: TimeSeriesRange, view: WidgetView, current: Double? = nil, now: Date
    ) -> TimeSeriesModel {
        let start = now.addingTimeInterval(-range.seconds)
        let inside = points
            .filter { $0.value.isFinite && $0.at >= start && $0.at <= now.addingTimeInterval(range.bucket) }
            .sorted { $0.at < $1.at }
        let values = inside.map(\.value)
        let low = values.min()
        let high = values.max()
        func text(_ value: Double?) -> String {
            value.map { NumberText.format($0, format: view.format, unit: view.unit) } ?? "–"
        }
        let dots = inside.map { point -> Dot in
            let x = Swift.min(1, Swift.max(0, point.at.timeIntervalSince(start) / range.seconds))
            let y: Double
            if let low, let high, high - low > 1e-12 { y = (point.value - low) / (high - low) } else { y = 0.5 }
            return Dot(x: x, y: y, value: point.value)
        }
        let last = current.flatMap { $0.isFinite ? $0 : nil } ?? values.last
        return TimeSeriesModel(
            dots: dots, last: last, lastText: text(last), minText: text(low), maxText: text(high),
            span: inside.first.map { Swift.max(0, now.timeIntervalSince($0.at)) } ?? 0, range: range)
    }
}

/// What a time series has room for under its title, in points at 100%.
public struct TimeSeriesLayout: Equatable, Sendable {
    public enum Shape: Equatable, Sendable {
        /// The last value beside a small line: the 160x80 minimum.
        case line
        /// The last value and the lowest and highest over the chart.
        case compact
        /// The range picker and the last value over the chart, with the
        /// lowest and highest beside it.
        case full
    }

    public let shape: Shape
    public let numberSize: Double

    public static let compactMinimum: Double = 44
    /// The picker is a 44 pt row and the chart under it needs to be seen.
    public static let fullMinimum: Double = 100
    public static let fullMinimumWidth: Double = 240

    public static func of(width: Double, height: Double) -> TimeSeriesLayout {
        if height < compactMinimum { return TimeSeriesLayout(shape: .line, numberSize: 15) }
        if height < fullMinimum || width < fullMinimumWidth { return TimeSeriesLayout(shape: .compact, numberSize: 15) }
        return TimeSeriesLayout(shape: .full, numberSize: Swift.min(34, Swift.max(18, height * 0.14)))
    }
}
