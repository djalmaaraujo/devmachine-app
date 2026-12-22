import Foundation

/// A list of named series for the PainelKit series views: each item's
/// `value` is a list of numbers (one number is a list of one), and `labels`
/// names the points.
public struct PainelSeriesModel: Equatable, Sendable {
    public struct Series: Equatable, Sendable {
        public let name: String
        public let values: [Double]
    }

    public let series: [Series]
    public let labels: [String]
    /// Items left out by `limit`.
    public let more: Int

    public static let maxPoints = 500

    public static func make(output: SourceOutput, view: WidgetView) throws -> PainelSeriesModel {
        let elements = try ItemList.elements(of: output, at: view.items)
        let template = view.value ?? "{{item}}"
        var found: [Series] = []
        for (index, element) in elements.enumerated() {
            var values: [Double]
            switch ItemList.value(template, of: element) {
            case let .list(list): values = list.compactMap { $0.number }.filter(\.isFinite)
            case .bool: continue
            case let read: guard let number = read.number, number.isFinite else { continue }; values = [number]
            }
            guard !values.isEmpty else { continue }
            values = Array(values.suffix(maxPoints))
            let name = ItemList.value(view.nameTemplate ?? TopModel.defaultName, of: element).text
            found.append(Series(name: name.isEmpty ? "Item \(index + 1)" : name, values: values))
        }
        if found.isEmpty, !elements.isEmpty {
            throw ValueError(message: "no item has numbers at \(template)")
        }
        let length = found.map(\.values.count).max() ?? 0
        var labels: [String] = []
        if let path = view.labels, case let .json(root) = output, case let .list(list)? = JSONPath.resolve(path, in: root) {
            labels = list.suffix(maxPoints).map(\.text)
        }
        if labels.count < length { labels += (labels.count..<length).map { String($0 + 1) } }
        let kept = Array(found.prefix(Swift.max(1, view.limit ?? TopModel.defaultLimit)))
        return PainelSeriesModel(series: kept, labels: Array(labels.prefix(length)), more: found.count - kept.count)
    }

    /// One number per item: the items are the points of a single series.
    public var isOnePerItem: Bool { series.allSatisfy { $0.values.count == 1 } }
}

/// A list of named states with a line of detail and a time, for the event,
/// pipeline and status header views. The rules judge each state as a
/// status grid does.
public struct PainelEventsModel: Equatable, Sendable {
    public struct Event: Equatable, Sendable {
        public let id: Int
        public let name: String
        public let state: String
        public let level: WidgetLevel
        public let detail: String?
        public let time: String
    }

    public let events: [Event]
    public let ok: Int
    public let warn: Int
    public let down: Int

    /// The worst level of the list; neutral when it is empty.
    public var level: WidgetLevel { down > 0 ? .bad : warn > 0 ? .warn : events.isEmpty ? .neutral : .ok }

    public static func make(output: SourceOutput, view: WidgetView) throws -> PainelEventsModel {
        let elements = try ItemList.elements(of: output, at: view.items)
        let grid = StatusGridModel.make(elements: elements, view: view)
        let events = zip(grid.cells, elements).map { cell, element -> Event in
            func text(_ template: String?) -> String? {
                guard let template else { return nil }
                let value = ItemList.value(template, of: element).text.trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
            return Event(
                id: cell.id, name: cell.name, state: cell.state, level: cell.level, detail: text(view.detailTemplate),
                time: text(view.timeTemplate) ?? "")
        }
        return PainelEventsModel(events: events, ok: grid.ok, warn: grid.warn, down: grid.down)
    }

    /// "All up", "2 warnings", "1 down": the header's title.
    public var headline: String {
        if events.isEmpty { return "Nothing to check" }
        if down > 0 { return "\(down) down" }
        if warn > 0 { return warn == 1 ? "1 warning" : "\(warn) warnings" }
        return "All up"
    }

    /// "12 up, 2 warnings, 1 down".
    public var counts: String {
        "\(ok) up, \(warn) \(warn == 1 ? "warning" : "warnings"), \(down) down"
    }
}

/// The last days of a heatmap's data as totals, oldest first, today last.
public struct PainelDayTotals: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let start: Date
        public let total: Double
        public let count: Int
    }

    public let days: [Day]

    public static func make(_ data: HeatmapData, days count: Int = 7, calendar: Calendar, now: Date) -> PainelDayTotals {
        let today = calendar.startOfDay(for: now)
        let starts = (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var totals = [Date: (Double, Int)]()
        for item in data.items {
            let day = calendar.startOfDay(for: item.date)
            guard day >= (starts.first ?? today), day <= today else { continue }
            let old = totals[day] ?? (0, 0)
            totals[day] = (old.0 + item.value, old.1 + 1)
        }
        return PainelDayTotals(days: starts.map { Day(start: $0, total: totals[$0]?.0 ?? 0, count: totals[$0]?.1 ?? 0) })
    }
}

/// A range's points cut into stretches, each with its lowest and highest
/// value, for the band view.
public enum PainelBands {
    public struct Stretch: Equatable, Sendable {
        public let start: Date
        public let low: Double
        public let high: Double
        public let last: Double
    }

    public static func make(_ points: [SparklinePoint], range: TimeSeriesRange, stretches: Int = 12, now: Date) -> [Stretch] {
        let start = now.addingTimeInterval(-range.seconds)
        let step = range.seconds / Double(Swift.max(1, stretches))
        var out: [Stretch] = []
        for index in 0..<stretches {
            let from = start.addingTimeInterval(Double(index) * step)
            let to = from.addingTimeInterval(step)
            let inside = points.filter { $0.at >= from && $0.at < to && $0.value.isFinite }.sorted { $0.at < $1.at }
            guard let low = inside.map(\.value).min(), let high = inside.map(\.value).max(), let last = inside.last else {
                continue
            }
            out.append(Stretch(start: from, low: low, high: high, last: last.value))
        }
        return out
    }
}
