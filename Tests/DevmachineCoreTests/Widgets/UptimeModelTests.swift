import XCTest
@testable import DevmachineCore

final class UptimeModelTests: XCTestCase {
    /// Half way through a slice of a 24h window in 48 slices (30 minutes
    /// each): slices follow the clock, not the moment the bar is drawn.
    private let now = Date(timeIntervalSince1970: 1_700_001_900)
    private let slice: TimeInterval = 1800

    private func view(_ change: (inout WidgetView) -> Void = { _ in }) -> WidgetView {
        var view = WidgetView(kind: MetricViews.uptime)
        change(&view)
        return view
    }

    private func history(_ checks: [(ago: TimeInterval, level: WidgetLevel)], every bucket: TimeInterval = 1800) -> [SparklinePoint] {
        var history = SparklineHistory()
        for check in checks.sorted(by: { $0.ago > $1.ago }) {
            history.append(level: check.level, at: now.addingTimeInterval(-check.ago), every: bucket)
        }
        return history.points
    }

    func testNoHistoryDrawsEverySliceEmptyAndNoPercent() {
        let model = UptimeModel.make(history: [], view: view(), now: now)
        XCTAssertEqual(model.slices, [UptimeModel.Slice](repeating: .empty, count: 48))
        XCTAssertNil(model.percent)
        XCTAssertEqual(model.percentText, "–")
        XCTAssertEqual(model.coverage, "No history yet")
        XCTAssertEqual(model.caption(for: 47, now: now), "Now: no checks")
        XCTAssertNil(model.caption(for: 48, now: now))
    }

    func testOneCheckFillsOnlyTheSliceOfNow() {
        let model = UptimeModel.make(history: history([(0, .ok)]), view: view(), now: now)
        XCTAssertEqual(model.slices.last, .ok)
        XCTAssertEqual(model.slices.dropLast().filter { $0 != .empty }.count, 0)
        XCTAssertEqual(model.percentText, "100%")
        XCTAssertEqual(model.samples, 1)
        XCTAssertEqual(model.coverage, "over 0s")
        XCTAssertEqual(model.caption(for: 47, now: now), "Now: 1 of 1 check up")
    }

    func testChecksInOneSliceAreCountedIntoOnePoint() {
        let checks: [(TimeInterval, WidgetLevel)] = [(3660, .ok), (3650, .bad), (3640, .ok), (3630, .warn)]
        let points = history(checks)
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points[0].samples, 4)
        XCTAssertEqual(points[0].down, 1)
        XCTAssertEqual(points[0].warn, 1)
        XCTAssertEqual(points[0].value, 2, "the worst of them")
    }

    func testASliceIsDownWhenHalfItsChecksWereAndAWarningWhenAnyWas() {
        XCTAssertEqual(UptimeModel.slice(samples: 0, down: 0, warn: 0), .empty)
        XCTAssertEqual(UptimeModel.slice(samples: 10, down: 0, warn: 0), .ok)
        XCTAssertEqual(UptimeModel.slice(samples: 10, down: 0, warn: 1), .warn)
        XCTAssertEqual(UptimeModel.slice(samples: 10, down: 1, warn: 0), .warn)
        XCTAssertEqual(UptimeModel.slice(samples: 10, down: 5, warn: 0), .down)
        XCTAssertEqual(UptimeModel.slice(samples: 1, down: 1, warn: 0), .down)
    }

    func testSlicesFollowTheClockAndThePercentCountsChecksNotSlices() {
        let checks: [(TimeInterval, WidgetLevel)] = [
            (0, .ok), (10, .ok), (20, .ok),
            (slice + 10, .bad), (slice + 20, .bad), (slice + 30, .ok),
            (3 * slice + 10, .warn), (3 * slice + 20, .ok),
            (30 * 3600, .bad),
        ]
        let model = UptimeModel.make(history: history(checks), view: view(), now: now)
        XCTAssertEqual(Array(model.slices.suffix(4)), [.warn, .empty, .down, .ok])
        XCTAssertEqual(model.samples, 8, "the check older than the window is not counted")
        XCTAssertEqual(try XCTUnwrap(model.percent), 75, accuracy: 0.001)
        XCTAssertEqual(model.percentText, "75%")
        XCTAssertEqual(model.coverage, "over 1h")
        XCTAssertEqual(model.caption(for: 46, now: now), "45m ago: 1 of 3 checks up")
        XCTAssertEqual(model.caption(for: 45, now: now), "1h ago: no checks")
    }

    func testThePercentIsCutNeverRoundedUp() {
        XCTAssertEqual(UptimeModel.text(99.97), "99.9%")
        XCTAssertEqual(UptimeModel.text(100), "100%")
        XCTAssertEqual(UptimeModel.text(0), "0%")
        XCTAssertEqual(UptimeModel.text(66.666), "66.6%")
    }

    func testAnOlderPointWithNoCountsIsOneCheck() {
        let points = [SparklinePoint(at: now, value: 2), SparklinePoint(at: now.addingTimeInterval(-slice), value: 0)]
        let model = UptimeModel.make(history: points, view: view(), now: now)
        XCTAssertEqual(Array(model.slices.suffix(2)), [.ok, .down])
        XCTAssertEqual(model.percentText, "50%")
    }

    func testTheWindowAndTheSlicesComeFromTheView() {
        let narrow = view { $0.window = 3600; $0.slices = 4 }
        XCTAssertEqual(WidgetHistoryRule.bucket(narrow), 900)
        XCTAssertEqual(WidgetHistoryRule.bucket(view()), 1800)
        let checks: [(TimeInterval, WidgetLevel)] = [(0, .ok), (1000, .bad), (5000, .bad)]
        let model = UptimeModel.make(history: history(checks, every: 900), view: narrow, now: now)
        XCTAssertEqual(model.slices.count, 4)
        XCTAssertEqual(model.slices, [.empty, .down, .empty, .ok], "now opens a slice of 15 minutes")
        XCTAssertEqual(model.percentText, "50%")
    }

    func testTheHistoryStaysBoundedAtTheMostSlices() {
        var history = SparklineHistory()
        let widest = view { $0.slices = 120; $0.window = 168 * 3600 }
        let bucket = WidgetHistoryRule.bucket(widest)!
        for check in 0..<50_000 {
            history.append(level: .ok, at: Date(timeIntervalSince1970: 1_700_000_000 + Double(check) * 60), every: bucket)
        }
        XCTAssertLessThanOrEqual(history.points.count, SparklineHistory.capacity)
        XCTAssertGreaterThan(history.points.map { $0.samples ?? 0 }.reduce(0, +), 10_000)
    }

    func testACheckReadsByItsRulesOrByTheUsualWords() {
        var ruled = view()
        ruled.okRule = StatusRule.parse("< 300")
        ruled.warnRule = StatusRule.parse("< 500")
        XCTAssertEqual(UptimeModel.level(of: .status(code: 200, latency: 0.1), view: ruled), .ok)
        XCTAssertEqual(UptimeModel.level(of: .status(code: 404, latency: 0.1), view: ruled), .warn)
        XCTAssertEqual(UptimeModel.level(of: .status(code: 503, latency: 0.1), view: ruled), .bad)
        XCTAssertEqual(UptimeModel.level(of: .status(code: 200, latency: 0.1), view: view()), .ok)
        XCTAssertEqual(UptimeModel.level(of: .status(code: 500, latency: 0.1), view: view()), .bad)
        XCTAssertEqual(UptimeModel.level(of: .text("running\n"), view: view()), .ok)
        XCTAssertEqual(UptimeModel.level(of: .text("Degraded"), view: view()), .warn)
        XCTAssertEqual(UptimeModel.level(of: .text("exited"), view: view()), .bad)
        XCTAssertEqual(UptimeModel.level(of: .text(""), view: view()), .bad)
        XCTAssertEqual(UptimeModel.level(of: .number(1), view: view()), .ok)
        XCTAssertEqual(UptimeModel.level(of: .number(0), view: view()), .bad)
        var picked = view()
        picked.value = "{{json.state}}"
        XCTAssertEqual(UptimeModel.level(of: .json(.object(["state": .string("up")])), view: picked), .ok)
        XCTAssertEqual(UptimeModel.level(of: .json(.object(["state": .bool(false)])), view: picked), .bad)
        XCTAssertEqual(UptimeModel.level(of: .json(.object([:])), view: picked), .bad, "a value that is not there is not up")
    }

    func testAPressFindsItsSlice() {
        XCTAssertEqual(UptimeStrip.index(at: 0, width: 480, count: 48), 0)
        XCTAssertEqual(UptimeStrip.index(at: 479, width: 480, count: 48), 47)
        XCTAssertEqual(UptimeStrip.index(at: 480, width: 480, count: 48), 47)
        XCTAssertEqual(UptimeStrip.index(at: 25, width: 480, count: 48), 2)
        XCTAssertNil(UptimeStrip.index(at: -1, width: 480, count: 48))
        XCTAssertNil(UptimeStrip.index(at: 5, width: 0, count: 48))
        XCTAssertEqual(UptimeStrip.gap(width: 480, count: 48), 2)
        XCTAssertEqual(UptimeStrip.gap(width: 128, count: 48), 0)
        XCTAssertEqual(UptimeStrip.gap(width: 200, count: 48), 1)
        XCTAssertEqual(UptimeStrip.sliceWidth(width: 480, count: 48) * 48 + 2 * 47, 480, accuracy: 0.001)
        XCTAssertEqual(UptimeStrip.sliceWidth(width: 100, count: 0), 0)
    }
}
