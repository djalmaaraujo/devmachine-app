import Foundation

/// The dashboard views: a number read at a glance, with its past or its
/// parts, instead of a line of text.
public enum MetricViews {
    public static let stat = "stat"
    public static let progress = "progress"
    public static let uptime = "uptime"

    public static let kinds: Set<String> = [stat, progress, uptime]

    public static func isMetric(_ kind: String) -> Bool { kinds.contains(kind) }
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
        view.kind == "sparkline" || view.kind == MetricViews.stat || view.kind == MetricViews.uptime
    }

    /// Nil keeps every value as its own point, as a sparkline does. An
    /// uptime bar keeps one point per slice it draws.
    public static func bucket(_ view: WidgetView) -> TimeInterval? {
        switch view.kind {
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
        "ok", "up", "healthy", "running", "online", "active", "pass", "passing", "success", "ready", "true", "yes", "on",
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
