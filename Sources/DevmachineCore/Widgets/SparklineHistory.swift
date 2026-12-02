import Foundation

/// The ranges a time series can show. The app keeps one layer of history
/// per range, each cut into `SparklineHistory.capacity` buckets: 30 s for
/// the hour, 12 min for the day, 84 min for the week.
public enum TimeSeriesRange: String, Hashable, Sendable, CaseIterable {
    case hour = "1h"
    case day = "24h"
    case week = "7d"

    public var seconds: TimeInterval {
        switch self {
        case .hour: return 3600
        case .day: return 86_400
        case .week: return 604_800
        }
    }

    public var bucket: TimeInterval { seconds / Double(SparklineHistory.capacity) }
}

/// One value a widget with a past drew, with the time it arrived, so a saved
/// history keeps its spacing across launches.
public struct SparklinePoint: Codable, Equatable, Sendable {
    public let at: Date
    public let value: Double
    /// A point of a status history stands for every check of its slice of
    /// time: how many there were, and how many read as a warning or as
    /// down. `value` is then the worst of them (0 up, 1 warning, 2 down).
    /// Nil on a point that is one number.
    public let samples: Int?
    public let warn: Int?
    public let down: Int?

    public init(at: Date, value: Double, samples: Int? = nil, warn: Int? = nil, down: Int? = nil) {
        self.at = at
        self.value = value
        self.samples = samples
        self.warn = warn
        self.down = down
    }
}

/// A widget's last `capacity` points (a sparkline, a stat card, an uptime
/// bar); a widget
/// keeps a bounded past however long the app runs.
public struct SparklineHistory: Codable, Equatable, Sendable {
    public static let capacity = 120

    public private(set) var points: [SparklinePoint] = []
    /// A time series' past: one list per range it can show, each at most
    /// `capacity` points, keyed by the range's name (`1h`, `24h`, `7d`).
    /// Nil for every other view, and in a file written before this key.
    public private(set) var layers: [String: [SparklinePoint]]?

    public init(points: [SparklinePoint] = [], layers: [String: [SparklinePoint]]? = nil) {
        self.points = Array(points.suffix(Self.capacity))
        guard let layers else { return }
        var kept: [String: [SparklinePoint]] = [:]
        for range in TimeSeriesRange.allCases {
            if let list = layers[range.rawValue] { kept[range.rawValue] = Array(list.suffix(Self.capacity)) }
        }
        self.layers = kept
    }

    /// One reading of a time series, written into every range's layer.
    /// Each layer keeps one point per bucket of its range (the last value
    /// read in it), so `capacity` points always reach back the whole range
    /// and a widget never holds more than `capacity` points per range.
    public mutating func append(sample value: Double, at date: Date) {
        guard value.isFinite else { return }
        var next = layers ?? [:]
        for range in TimeSeriesRange.allCases {
            var list = next[range.rawValue] ?? []
            if let last = list.last, Self.sameBucket(last.at, date, range.bucket) { list.removeLast() }
            list.append(SparklinePoint(at: date, value: value))
            if list.count > Self.capacity { list.removeFirst(list.count - Self.capacity) }
            next[range.rawValue] = list
        }
        layers = next
    }

    public func points(in range: TimeSeriesRange) -> [SparklinePoint] {
        layers?[range.rawValue] ?? []
    }

    public mutating func append(_ value: Double, at date: Date) {
        guard value.isFinite else { return }
        points.append(SparklinePoint(at: date, value: value))
        if points.count > Self.capacity { points.removeFirst(points.count - Self.capacity) }
    }

    /// Keeps one point per `bucket` seconds: a value landing in the last
    /// point's bucket takes its place. So `capacity` points reach back
    /// `capacity` buckets however often the widget polls.
    public mutating func append(_ value: Double, at date: Date, every bucket: TimeInterval) {
        guard value.isFinite else { return }
        if let last = points.last, Self.sameBucket(last.at, date, bucket) { points.removeLast() }
        append(value, at: date)
    }

    /// One check of a status: up, a warning or down. Checks in the same
    /// `bucket` are counted into one point, so the history holds one point
    /// per slice of time however often the widget polls.
    public mutating func append(level: WidgetLevel, at date: Date, every bucket: TimeInterval) {
        let code = Self.code(level)
        var point = SparklinePoint(at: date, value: code, samples: 1, warn: code == 1 ? 1 : 0, down: code == 2 ? 1 : 0)
        if let last = points.last, Self.sameBucket(last.at, date, bucket) {
            points.removeLast()
            point = SparklinePoint(
                at: date, value: Swift.max(last.value, code), samples: (last.samples ?? 1) + 1,
                warn: (last.warn ?? (last.value == 1 ? 1 : 0)) + (code == 1 ? 1 : 0),
                down: (last.down ?? (last.value == 2 ? 1 : 0)) + (code == 2 ? 1 : 0))
        }
        points.append(point)
        if points.count > Self.capacity { points.removeFirst(points.count - Self.capacity) }
    }

    /// A level nothing judged counts as up: only a rule or a failure says
    /// otherwise.
    static func code(_ level: WidgetLevel) -> Double {
        switch level {
        case .ok, .neutral: return 0
        case .warn: return 1
        case .bad: return 2
        }
    }

    static func sameBucket(_ a: Date, _ b: Date, _ bucket: TimeInterval) -> Bool {
        guard bucket > 0 else { return false }
        return (a.timeIntervalSince1970 / bucket).rounded(.down) == (b.timeIntervalSince1970 / bucket).rounded(.down)
    }
}

/// One small file per widget, so a sparkline draws its past at launch
/// without waiting for 120 polls.
public struct SparklineHistoryStore: Sendable {
    public static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return support.appendingPathComponent("Devmachine/widget-history")
    }

    public let directory: URL

    public init(directory: URL = SparklineHistoryStore.defaultDirectory) {
        self.directory = directory
    }

    public func fileURL(surface: String, id: String) -> URL {
        directory.appendingPathComponent("\(surface)-\(id).json")
    }

    public func load(surface: String, id: String) -> SparklineHistory {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL(surface: surface, id: id)),
              let history = try? decoder.decode(SparklineHistory.self, from: data)
        else { return SparklineHistory() }
        return SparklineHistory(points: history.points, layers: history.layers)
    }

    public func save(_ history: SparklineHistory, surface: String, id: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(history).write(to: fileURL(surface: surface, id: id), options: .atomic)
    }
}
