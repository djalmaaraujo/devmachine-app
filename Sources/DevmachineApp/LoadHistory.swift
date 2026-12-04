import SwiftUI
import DevmachineCore

/// The last 1-minute loads read from each machine, for a sparkline. Kept in
/// memory only: a short trend since the app opened, not a record.
@MainActor
final class LoadHistory: ObservableObject {
    static let shared = LoadHistory()

    /// How many points a machine keeps; the oldest goes first.
    static let limit = 40

    @Published private(set) var points: [String: [Double]] = [:]
    private var lastCollected: [String: String] = [:]

    /// One point per read. The same snapshot comes back on every redraw and
    /// from the cache, so a `collectedAt` already seen adds nothing.
    func record(_ machine: String, snapshot: StatsSnapshot?) {
        guard let snapshot, lastCollected[machine] != snapshot.collectedAt else { return }
        lastCollected[machine] = snapshot.collectedAt
        var series = points[machine] ?? []
        series.append(snapshot.load.load1)
        if series.count > Self.limit { series.removeFirst(series.count - Self.limit) }
        points[machine] = series
    }

    /// Demo mode never reads a machine twice, so it would only ever draw the
    /// three averages: a fixed wave that ends on the snapshot's load instead.
    static func demoSeries(_ snapshot: StatsSnapshot) -> [Double] {
        let load = snapshot.load.load1
        return (0..<24).map { step in
            let wave = sin(Double(step) * 0.55) * 0.18 + sin(Double(step) * 0.21 + load) * 0.12
            let settle = Double(23 - step) / 23
            return max(load * (1 + wave * settle - 0.25 * settle), 0)
        }
    }

    /// What a sparkline draws for `snapshot`: the recorded loads, or the
    /// machine's own 15, 5 and 1-minute averages until three were recorded.
    static func series(_ recorded: [Double], snapshot: StatsSnapshot) -> [Double] {
        recorded.count < 3 ? [snapshot.load.load15, snapshot.load.load5, snapshot.load.load1] : recorded
    }
}
