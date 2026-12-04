import XCTest
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class LoadHistoryTests: XCTestCase {
    private func snapshot(_ collectedAt: String, load1: Double, load5: Double = 0, load15: Double = 0) -> StatsSnapshot {
        StatsSnapshot(
            collectedAt: collectedAt,
            memory: .init(totalBytes: 16_000, usedBytes: 8_000, availableBytes: 8_000),
            swap: .init(totalBytes: 0, usedBytes: 0),
            disk: .init(path: "/", usedBytes: 0, availableBytes: 0, usedPercent: 0),
            load: .init(load1: load1, load5: load5, load15: load15),
            docker: .init(available: true, containers: []),
            users: [], ports: [], errors: [])
    }

    func testEachNewReadAddsOnePoint() {
        let history = LoadHistory()
        history.record("acme", snapshot: snapshot("10:00", load1: 0.5))
        history.record("acme", snapshot: snapshot("10:01", load1: 0.7))
        XCTAssertEqual(history.points["acme"], [0.5, 0.7])
    }

    func testTheSameReadSeenAgainAddsNothing() {
        let history = LoadHistory()
        history.record("acme", snapshot: snapshot("10:00", load1: 0.5))
        history.record("acme", snapshot: snapshot("10:00", load1: 0.5))
        history.record("acme", snapshot: nil)
        XCTAssertEqual(history.points["acme"], [0.5])
    }

    func testAnEqualLoadFromALaterReadIsStillAPoint() {
        let history = LoadHistory()
        history.record("acme", snapshot: snapshot("10:00", load1: 0.5))
        history.record("acme", snapshot: snapshot("10:01", load1: 0.5))
        XCTAssertEqual(history.points["acme"], [0.5, 0.5])
    }

    func testMachinesKeepTheirOwnPoints() {
        let history = LoadHistory()
        history.record("acme", snapshot: snapshot("10:00", load1: 0.5))
        history.record("beta", snapshot: snapshot("10:00", load1: 2))
        XCTAssertEqual(history.points, ["acme": [0.5], "beta": [2]])
    }

    func testOnlyTheLastFortyAreKept() {
        let history = LoadHistory()
        for minute in 0..<45 {
            history.record("acme", snapshot: snapshot("t\(minute)", load1: Double(minute)))
        }
        XCTAssertEqual(history.points["acme"]?.count, LoadHistory.limit)
        XCTAssertEqual(history.points["acme"]?.first, 5)
        XCTAssertEqual(history.points["acme"]?.last, 44)
    }

    func testTheLineIsTheMachinesOwnAveragesUntilThreeReadsWereRecorded() {
        let current = snapshot("10:02", load1: 1, load5: 2, load15: 3)
        XCTAssertEqual(LoadHistory.series([], snapshot: current), [3, 2, 1])
        XCTAssertEqual(LoadHistory.series([0.4, 1], snapshot: current), [3, 2, 1])
        XCTAssertEqual(LoadHistory.series([0.2, 0.4, 1], snapshot: current), [0.2, 0.4, 1])
    }
}
