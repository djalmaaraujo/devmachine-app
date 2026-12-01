import XCTest
@testable import DevmachineCore

final class StatModelTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func points(_ values: [(ago: TimeInterval, value: Double)]) -> [SparklinePoint] {
        values.map { SparklinePoint(at: now.addingTimeInterval(-$0.ago), value: $0.value) }
    }

    private func view(_ change: (inout WidgetView) -> Void = { _ in }) -> WidgetView {
        var view = WidgetView(kind: MetricViews.stat)
        change(&view)
        return view
    }

    func testTheChangeIsAgainstTheOldestPointInsideTheWindow() throws {
        let history = points([(7200, 10), (3000, 80), (600, 90), (0, 100)])
        let model = StatModel.make(value: 100, history: history, view: view(), now: now)
        let change = try XCTUnwrap(model.change)
        XCTAssertEqual(change.amount, 20)
        XCTAssertEqual(try XCTUnwrap(change.percent), 25, accuracy: 0.001)
        XCTAssertEqual(change.trend, .up)
        XCTAssertEqual(change.tone, .good)
        XCTAssertEqual(change.span, 3000)
        XCTAssertEqual(change.amountText, "20")
        XCTAssertEqual(change.percentText, "25%")
        XCTAssertEqual(model.series, [80, 90, 100])
        XCTAssertEqual(change.spoken, "up 20 (25%) in 50m")
    }

    func testAWiderWindowReachesFurtherBack() throws {
        let history = points([(7200, 10), (3000, 80), (0, 100)])
        let model = StatModel.make(value: 100, history: history, view: view { $0.window = 3 * 3600 }, now: now)
        XCTAssertEqual(try XCTUnwrap(model.change).amount, 90)
        XCTAssertEqual(try XCTUnwrap(model.change).percentText, "900%")
    }

    func testNoHistoryAndOnePointShowNoChange() {
        XCTAssertNil(StatModel.make(value: 5, history: [], view: view(), now: now).change)
        let one = StatModel.make(value: 5, history: points([(0, 5)]), view: view(), now: now)
        XCTAssertNil(one.change)
        XCTAssertEqual(one.series, [5])
        let stale = StatModel.make(value: 5, history: points([(9000, 1), (8000, 2)]), view: view(), now: now)
        XCTAssertNil(stale.change, "points older than the window do not count")
    }

    func testAFallIsGoodWhenTheViewSaysSoAndNeitherWhenItSaysNone() throws {
        let history = points([(600, 8), (0, 6)])
        let down = StatModel.make(value: 6, history: history, view: view { $0.good = .down }, now: now)
        XCTAssertEqual(try XCTUnwrap(down.change).trend, .down)
        XCTAssertEqual(try XCTUnwrap(down.change).tone, .good)
        XCTAssertEqual(try XCTUnwrap(down.change).amountText, "2", "the arrow carries the sign")
        XCTAssertEqual(try XCTUnwrap(down.change).percentText, "25%")
        let up = StatModel.make(value: 6, history: history, view: view(), now: now)
        XCTAssertEqual(try XCTUnwrap(up.change).tone, .bad)
        let none = StatModel.make(value: 6, history: history, view: view { $0.good = .none }, now: now)
        XCTAssertEqual(try XCTUnwrap(none.change).tone, .neutral)
    }

    func testAChangeFromZeroHasNoPercentAndNoChangeIsFlat() throws {
        let fromZero = StatModel.make(value: 4, history: points([(60, 0), (0, 4)]), view: view(), now: now)
        XCTAssertNil(try XCTUnwrap(fromZero.change).percent)
        XCTAssertNil(try XCTUnwrap(fromZero.change).percentText)
        XCTAssertEqual(try XCTUnwrap(fromZero.change).spoken, "up 4 in 1m")
        let flat = StatModel.make(value: 4, history: points([(60, 4), (0, 4)]), view: view(), now: now)
        XCTAssertEqual(try XCTUnwrap(flat.change).trend, .flat)
        XCTAssertEqual(try XCTUnwrap(flat.change).tone, .neutral)
        XCTAssertEqual(try XCTUnwrap(flat.change).percentText, "0%")
    }

    func testANegativeBaseKeepsTheDirectionOfTheChange() throws {
        let model = StatModel.make(value: -5, history: points([(60, -10), (0, -5)]), view: view(), now: now)
        XCTAssertEqual(try XCTUnwrap(model.change).trend, .up)
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(model.change).percent), 50, accuracy: 0.001)
    }

    func testTheNumberAndItsUnitAreApart() {
        XCTAssertEqual(StatModel.make(value: 5182.25, history: [], view: view { $0.unit = "req/s" }, now: now).number, "5182.25")
        XCTAssertEqual(StatModel.make(value: 5182.25, history: [], view: view { $0.unit = "req/s" }, now: now).unit, "req/s")
        let bytes = StatModel.make(value: 1_610_612_736, history: [], view: view { $0.format = .bytes }, now: now)
        XCTAssertEqual(bytes.number, "1.5")
        XCTAssertEqual(bytes.unit, "GB")
        let percent = StatModel.make(value: 42, history: [], view: view { $0.format = .percent }, now: now)
        XCTAssertEqual(percent.number, "42")
        XCTAssertEqual(percent.unit, "%")
        let duration = StatModel.make(value: 3725, history: [], view: view { $0.format = .duration }, now: now)
        XCTAssertEqual(duration.number, "1h 2m")
        XCTAssertNil(duration.unit)
        XCTAssertNil(StatModel.make(value: 1, history: [], view: view { $0.unit = "" }, now: now).unit)
    }

    func testAChangeIsWrittenInTheViewsFormat() throws {
        let history = points([(60, 1_073_741_824), (0, 1_610_612_736)])
        let model = StatModel.make(value: 1_610_612_736, history: history, view: view { $0.format = .bytes }, now: now)
        XCTAssertEqual(try XCTUnwrap(model.change).amountText, "512 MB")
        XCTAssertEqual(try XCTUnwrap(model.change).percentText, "50%")
    }

    func testThresholdsReadInTheOrderTheyAreWritten() {
        XCTAssertEqual(ThresholdLevel.of(50, warn: nil, crit: nil), .neutral)
        XCTAssertEqual(ThresholdLevel.of(50, warn: 80, crit: 95), .ok)
        XCTAssertEqual(ThresholdLevel.of(80, warn: 80, crit: 95), .warn)
        XCTAssertEqual(ThresholdLevel.of(95, warn: 80, crit: 95), .bad)
        XCTAssertEqual(ThresholdLevel.of(90, warn: nil, crit: 90), .bad)
        XCTAssertEqual(ThresholdLevel.of(90, warn: 90, crit: nil), .warn)
        XCTAssertEqual(ThresholdLevel.of(60, warn: 30, crit: 10), .ok, "crit below warn: a low value is the bad one")
        XCTAssertEqual(ThresholdLevel.of(30, warn: 30, crit: 10), .warn)
        XCTAssertEqual(ThresholdLevel.of(10, warn: 30, crit: 10), .bad)
        XCTAssertEqual(StatModel.make(value: 96, history: [], view: view { $0.warn = 80; $0.crit = 95 }, now: now).level, .bad)
    }

    func testTheLayoutFollowsTheHeight() {
        XCTAssertEqual(StatLayout.of(width: 128, height: 16).shape, .line)
        XCTAssertEqual(StatLayout.of(width: 128, height: 16).numberSize, 16)
        XCTAssertEqual(StatLayout.of(width: 128, height: 60).shape, .stacked)
        XCTAssertEqual(StatLayout.of(width: 288, height: 96).shape, .chart)
        XCTAssertEqual(StatLayout.of(width: 1200, height: 900).numberSize, 64, "the number stops growing")
        XCTAssertEqual(StatLayout.of(width: 128, height: 300).numberSize, 22, "a narrow card keeps the number inside")
    }

    func testASpanReadsInOneUnit() {
        XCTAssertEqual(SpanText.short(0), "0s")
        XCTAssertEqual(SpanText.short(59), "59s")
        XCTAssertEqual(SpanText.short(60), "1m")
        XCTAssertEqual(SpanText.short(3599), "59m")
        XCTAssertEqual(SpanText.short(3600), "1h")
        XCTAssertEqual(SpanText.short(86_400), "24h")
        XCTAssertEqual(SpanText.short(3 * 86_400), "3d")
        XCTAssertEqual(SpanText.short(-5), "0s")
    }

    func testAStatKeepsOnePointPerHundredthOfItsWindow() {
        XCTAssertEqual(WidgetHistoryRule.bucket(view()), 36)
        XCTAssertEqual(WidgetHistoryRule.bucket(view { $0.window = 600 }), 6)
        XCTAssertNil(WidgetHistoryRule.bucket(WidgetView(kind: "sparkline")))
        XCTAssertTrue(WidgetHistoryRule.keeps(view()))
        XCTAssertTrue(WidgetHistoryRule.keeps(WidgetView(kind: "sparkline")))
        XCTAssertFalse(WidgetHistoryRule.keeps(WidgetView(kind: "number")))
    }
}
