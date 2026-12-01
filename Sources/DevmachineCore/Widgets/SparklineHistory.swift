import Foundation

/// One value a widget with a past drew, with the time it arrived, so a saved
/// history keeps its spacing across launches.
public struct SparklinePoint: Codable, Equatable, Sendable {
    public let at: Date
    public let value: Double

    public init(at: Date, value: Double) {
        self.at = at
        self.value = value
    }
}

/// A widget's last `capacity` points (a sparkline, a stat card); a widget
/// keeps a bounded past however long the app runs.
public struct SparklineHistory: Codable, Equatable, Sendable {
    public static let capacity = 120

    public private(set) var points: [SparklinePoint] = []

    public init(points: [SparklinePoint] = []) {
        self.points = Array(points.suffix(Self.capacity))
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
        return SparklineHistory(points: history.points)
    }

    public func save(_ history: SparklineHistory, surface: String, id: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(history).write(to: fileURL(surface: surface, id: id), options: .atomic)
    }
}
