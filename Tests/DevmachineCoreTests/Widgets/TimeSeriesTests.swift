import XCTest
@testable import DevmachineCore

/// A time series' bounded history (one layer per range) and the chart it
/// becomes.
final class TimeSeriesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func view(_ unit: String? = nil) -> WidgetView {
        var view = WidgetView(kind: MetricViews.timeseries)
        view.unit = unit
        return view
    }

    private func point(_ ago: TimeInterval, _ value: Double) -> SparklinePoint {
        SparklinePoint(at: now.addingTimeInterval(-ago), value: value)
    }

    // MARK: the history kept

    func testEachRangeIsCutIntoAsManyBucketsAsTheHistoryHolds() {
        XCTAssertEqual(TimeSeriesRange.hour.bucket, 30)
        XCTAssertEqual(TimeSeriesRange.day.bucket, 720)
        XCTAssertEqual(TimeSeriesRange.week.bucket, 5040)
        XCTAssertEqual(TimeSeriesRange.allCases.map(\.rawValue), ["1h", "24h", "7d"])
    }

    func testOneReadingLandsInEveryLayer() {
        var history = SparklineHistory()
        history.append(sample: 42, at: now)
        for range in TimeSeriesRange.allCases {
            XCTAssertEqual(history.points(in: range).map(\.value), [42])
        }
        XCTAssertTrue(history.points.isEmpty, "a time series keeps layers, not the sparkline's list")
    }

    func testALayerKeepsTheLastValueOfEachOfItsBuckets() {
        var history = SparklineHistory()
        let start = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 5040))
        for step in 0..<12 { history.append(sample: Double(step), at: start.addingTimeInterval(Double(step) * 10)) }
        XCTAssertEqual(history.points(in: .hour).map(\.value), [2, 5, 8, 11], "one point per 30 s")
        XCTAssertEqual(history.points(in: .day).map(\.value), [11])
        XCTAssertEqual(history.points(in: .week).map(\.value), [11])
    }

    func testAWidgetNeverHoldsMoreThanItsCapacityPerRange() {
        var history = SparklineHistory()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        // Eight days of a reading every 5 seconds.
        for step in stride(from: 0, to: 8 * 86_400, by: 5) {
            history.append(sample: Double(step), at: start.addingTimeInterval(Double(step)))
        }
        for range in TimeSeriesRange.allCases {
            let points = history.points(in: range)
            XCTAssertEqual(points.count, SparklineHistory.capacity, "\(range.rawValue)")
            let reach = points.last!.at.timeIntervalSince(points.first!.at)
            XCTAssertEqual(reach, range.seconds, accuracy: range.bucket * 2, "\(range.rawValue) reaches back its whole range")
        }
        XCTAssertEqual(history.layers?.values.map(\.count).reduce(0, +), 360)
    }

    func testAValueThatIsNotANumberIsNotAPoint() {
        var history = SparklineHistory()
        history.append(sample: .nan, at: now)
        history.append(sample: .infinity, at: now)
        XCTAssertNil(history.layers)
    }

    func testAFileWrittenBeforeLayersStillReads() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TimeSeriesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = SparklineHistoryStore(directory: folder)
        let old = #"{"points":[{"at":"2026-12-01T10:00:00Z","value":3},{"at":"2026-12-01T10:00:30Z","value":4,"samples":2,"warn":1,"down":0}]}"#
        try Data(old.utf8).write(to: store.fileURL(surface: "home", id: "load"))
        var history = store.load(surface: "home", id: "load")
        XCTAssertEqual(history.points.map(\.value), [3, 4])
        XCTAssertNil(history.layers)
        XCTAssertTrue(history.points(in: .day).isEmpty)

        history.append(sample: 9, at: now)
        try store.save(history, surface: "home", id: "load")
        let again = store.load(surface: "home", id: "load")
        XCTAssertEqual(again.points.map(\.value), [3, 4], "the old points are kept beside the new layers")
        XCTAssertEqual(again.points(in: .week).map(\.value), [9])
        XCTAssertEqual(again, history)
    }

    func testAFileWithTooMuchInItIsCutWhenItIsRead() throws {
        let many = (0..<500).map { point(Double(500 - $0), Double($0)) }
        let history = SparklineHistory(points: [], layers: ["1h": many, "30d": many])
        XCTAssertEqual(history.points(in: .hour).count, SparklineHistory.capacity)
        XCTAssertEqual(history.points(in: .hour).last?.value, 499)
        XCTAssertEqual(history.layers?.keys.sorted(), ["1h"], "a range this app does not draw is not kept")
    }

    // MARK: the chart

    func testNoPointsIsAHistoryStillBeingCollected() {
        let model = TimeSeriesModel.make(points: [], range: .hour, view: view(), now: now)
        XCTAssertTrue(model.isCollecting)
        XCTAssertNil(model.last)
        XCTAssertEqual([model.lastText, model.minText, model.maxText], ["–", "–", "–"])
        XCTAssertNil(model.coverage)
    }

    func testOnePointIsAValueAndNotYetALine() {
        let model = TimeSeriesModel.make(points: [point(10, 7)], range: .hour, view: view("ms"), now: now)
        XCTAssertTrue(model.isCollecting)
        XCTAssertEqual(model.lastText, "7 ms")
        XCTAssertEqual(model.dots.map(\.y), [0.5])
    }

    func testPointsArePlacedByTimeAndByValue() {
        let model = TimeSeriesModel.make(
            points: [point(3600, 10), point(1800, 30), point(0, 20)], range: .hour, view: view("ms"), now: now)
        XCTAssertFalse(model.isCollecting)
        XCTAssertEqual(model.dots.map(\.x), [0, 0.5, 1])
        XCTAssertEqual(model.dots.map(\.y), [0, 1, 0.5])
        XCTAssertEqual([model.minText, model.maxText, model.lastText], ["10 ms", "30 ms", "20 ms"])
        XCTAssertNil(model.coverage, "the history reaches back the whole range")
    }

    func testOnlyThePointsInsideTheRangeAreDrawn() {
        let points = [point(90_000, 999), point(4000, 500), point(1200, 1), point(600, 3)]
        let hour = TimeSeriesModel.make(points: points, range: .hour, view: view(), now: now)
        XCTAssertEqual(hour.dots.map(\.value), [1, 3])
        XCTAssertEqual(hour.maxText, "3", "a value outside the range does not set the scale")
        XCTAssertEqual(hour.coverage, "20m of 1h")
        let day = TimeSeriesModel.make(points: points, range: .day, view: view(), now: now)
        XCTAssertEqual(day.dots.map(\.value), [500, 1, 3])
        let week = TimeSeriesModel.make(points: points, range: .week, view: view(), now: now)
        XCTAssertEqual(week.dots.count, 4)
        XCTAssertEqual(week.coverage, "25h of 7d")
    }

    func testAFlatLineRunsThroughTheMiddle() {
        let model = TimeSeriesModel.make(points: [point(600, 5), point(300, 5), point(0, 5)], range: .hour, view: view(), now: now)
        XCTAssertEqual(model.dots.map(\.y), [0.5, 0.5, 0.5])
        XCTAssertEqual(model.minText, model.maxText)
    }

    func testPointsOutOfOrderOrNotNumbersDoNotBreakTheLine() {
        let points = [point(0, 2), SparklinePoint(at: now.addingTimeInterval(-60), value: .nan), point(120, 1), point(-9000, 50)]
        let model = TimeSeriesModel.make(points: points, range: .hour, view: view(), now: now)
        XCTAssertEqual(model.dots.map(\.value), [1, 2], "sorted by time, the NaN and the point from the future left out")
    }

    func testTheLastValueIsTheOneTheRunJustGave() {
        var bytes = view()
        bytes.format = .bytes
        let model = TimeSeriesModel.make(points: [point(60, 1024), point(30, 2048)], range: .hour, view: bytes, current: 4096, now: now)
        XCTAssertEqual(model.lastText, "4 KB")
        XCTAssertEqual(model.maxText, "2 KB")
        let unreadable = TimeSeriesModel.make(points: [point(60, 1024), point(30, 2048)], range: .hour, view: bytes, current: .nan, now: now)
        XCTAssertEqual(unreadable.lastText, "2 KB")
    }

    // MARK: the frame

    func testTheFrameDecidesWhatTheChartCarries() {
        XCTAssertEqual(TimeSeriesLayout.of(width: 136, height: 28).shape, .line, "the 160x80 minimum")
        XCTAssertEqual(TimeSeriesLayout.of(width: 296, height: 90).shape, .compact)
        XCTAssertEqual(TimeSeriesLayout.of(width: 200, height: 300).shape, .compact, "too narrow for the picker beside the value")
        XCTAssertEqual(TimeSeriesLayout.of(width: 296, height: 108).shape, .full)
        XCTAssertEqual(TimeSeriesLayout.of(width: 900, height: 600).numberSize, 34)
    }

    // MARK: reading

    func testTheRangeIsOneOfThree() throws {
        let source = WidgetSource.command(CommandSource(
            run: "x", script: nil, args: [], shell: false, target: .local, every: .interval(30), timeout: 30, mode: .poll,
            keep: 200, parse: .number))
        func read(_ fields: [String: WidgetValue]) throws -> WidgetView {
            try WidgetViewReader.read(.object(fields), source: source, sourceWritesParse: true, scope: .inline(contextKeys: []))
        }
        XCTAssertEqual(try read(["kind": .string("timeseries")]).range, .hour)
        XCTAssertEqual(try read(["kind": .string("timeseries"), "range": .string("7d")]).range, .week)
        XCTAssertThrowsError(try read(["kind": .string("timeseries"), "range": .string("30d")])) { error in
            XCTAssertEqual((error as? WidgetSpecProblem)?.message, "view.range \"30d\" is one of 1h, 24h, 7d")
        }
        XCTAssertThrowsError(try read(["kind": .string("timeseries"), "window": .string("1h")]))
        XCTAssertTrue(WidgetHistoryRule.keeps(try read(["kind": .string("timeseries")])))
        XCTAssertFalse(WidgetContract.current.viewGrows("timeseries"))
    }
}
