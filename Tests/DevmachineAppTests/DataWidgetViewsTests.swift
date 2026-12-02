import XCTest
import SwiftUI
@testable import DevmachineApp
@testable import DevmachineCore

/// The views that draw a past or a pattern: each fits from the 160x80
/// minimum up, at every text size, and draws in every built-in theme.
@MainActor
final class DataWidgetViewsTests: XCTestCase {
    static let sizes: [(String, CGSize)] = {
        var sizes = WidgetContract.presetOrder.map { preset -> (String, CGSize) in
            let size = CanvasLayout.presetSize(preset)!
            return (preset, CGSize(width: size.w, height: size.h))
        }
        sizes.append(("the minimum", CGSize(width: 160, height: 80)))
        sizes.append(("a large frame", CGSize(width: 960, height: 640)))
        return sizes
    }()

    private func source(_ view: WidgetView, parse: ParseMode = .number) -> ResolvedSource {
        let command = CommandSource(
            run: "probe", script: nil, args: [], shell: false, target: .local, every: .interval(60), timeout: 30,
            mode: .poll, keep: 200, parse: parse)
        return ResolvedSource(
            source: .command(command), view: view, every: .interval(60), needsApproval: false, package: nil, packagePath: nil)
    }

    private func card(
        _ view: WidgetView, _ output: SourceOutput, series: [String: [SparklinePoint]] = [:], size: CGSize
    ) -> some View {
        var state = SourceWidgetState()
        state.output = output
        return SourceWidgetContent(
            title: "Latency of the API on main", source: source(view), state: state, history: [], series: series,
            size: size, onRun: {})
    }

    private func assertFits(
        _ name: String, file: StaticString = #filePath, line: UInt = #line, _ view: (CGSize) -> some View
    ) {
        for (preset, base) in Self.sizes {
            for scale in DMFitCheck.scales {
                let size = CGSize(width: base.width * scale, height: base.height * scale)
                let result = DMFitCheck.render(width: base.width, scale: scale) {
                    view(size).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(name) spills out of \(preset) x\(scale)", file: file, line: line)
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(name) in \(preset) x\(scale)", file: file, line: line)
            }
        }
    }

    // MARK: time series

    private var timeseries: WidgetView {
        var view = WidgetView(kind: MetricViews.timeseries)
        view.unit = "ms"
        view.range = .day
        return view
    }

    static func wave(_ count: Int, over seconds: TimeInterval) -> [SparklinePoint] {
        let span = Double(max(1, count - 1))
        return (0..<count).map { index -> SparklinePoint in
            let ago: TimeInterval = seconds * Double(count - 1 - index) / span
            let value: Double = 120 + 60 * sin(Double(index) / 6) + Double(index % 7) * 9
            return SparklinePoint(at: Date().addingTimeInterval(-ago), value: value)
        }
    }

    static var fullSeries: [String: [SparklinePoint]] {
        ["1h": wave(120, over: 3600), "24h": wave(120, over: 86_400), "7d": wave(40, over: 200_000)]
    }

    func testATimeSeriesFitsWithAFullHistoryAFewPointsAndNone() {
        let histories: [(String, [String: [SparklinePoint]])] = [
            ("full", Self.fullSeries), ("one point", ["24h": Self.wave(1, over: 0)]), ("none", [:]),
        ]
        for (name, series) in histories {
            assertFits("time series, \(name)") { size in self.card(self.timeseries, .number(183.25), series: series, size: size) }
        }
        assertFits("time series over text") { size in self.card(self.timeseries, .text("not a number"), size: size) }
    }

    // MARK: heatmap

    private var heatmap: WidgetView {
        var view = WidgetView(kind: MetricViews.heatmap)
        view.unit = "commits"
        return view
    }

    /// `days` of activity ending now; with `times` each item carries an hour.
    static func activity(days: Int, times: Bool) -> SourceOutput {
        let formatter = ISO8601DateFormatter()
        var items: [WidgetValue] = []
        for day in 0..<days {
            for slot in 0..<(times ? 5 : 1) {
                let amount: Int = (day * 7 + slot * 3) % 11
                guard amount > 2 else { continue }
                let moment = Date().addingTimeInterval(-Double(day) * 86_400 - Double(slot) * 9000)
                let text = formatter.string(from: moment)
                items.append(.object(["date": .string(times ? text : String(text.prefix(10))), "value": .int(amount)]))
            }
        }
        return .json(.list(items))
    }

    func testAHeatmapFitsByDayByHourEmptyAndUnreadable() {
        let outputs: [(String, SourceOutput)] = [
            ("a year of days", Self.activity(days: 400, times: false)), ("a week of hours", Self.activity(days: 9, times: true)),
            ("nothing", .json(.list([]))), ("one point", .json(.list([.object(["date": .string("2026-03-01")])]))),
            ("no item readable", .json(.list([.object(["date": .string("soon")]), .string("later")]))),
            ("not a list", .json(.object(["days": .int(3)]))),
        ]
        for (name, output) in outputs {
            assertFits("heatmap, \(name)") { size in self.card(self.heatmap, output, size: size) }
        }
    }

    // MARK: log

    private func log(_ pattern: String?) -> WidgetView {
        var view = WidgetView(kind: LogFilter.viewKind)
        view.pattern = pattern
        view.ignoreCase = true
        view.tail = 50
        return view
    }

    static var logText: String {
        (0..<120).map { index in
            index % 7 == 0
                ? "10:\(index / 60):\(index % 60) ERROR connection refused by 203.0.113.\(index) after a long wait for an answer"
                : "10:\(index / 60):\(index % 60) request ok in \(index)ms"
        }.joined(separator: "\n")
    }

    func testALogFitsWithMatchesWithNoneAndWithNoOutput() {
        let cases: [(String, WidgetView, SourceOutput)] = [
            ("matches", log("error|refused"), .text(Self.logText)), ("no match", log("panic"), .text(Self.logText)),
            ("no pattern", log(nil), .text(Self.logText)), ("nothing", log("error"), .text("")),
            ("lines", log("ok"), .lines(["ok", "not this"])),
        ]
        for (name, view, output) in cases {
            assertFits("log, \(name)") { size in self.card(view, output, size: size) }
        }
    }

    func testAMatchIsMarkedByWeightAsWellAsByColour() throws {
        let model = try LogFilter(pattern: "error", ignoreCase: true).apply(["an ERROR here", "error"], tail: nil)
        let text = LogWidgetView.attributed(model)
        XCTAssertEqual(String(text.characters), "an ERROR here\nerror")
        let strong = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        XCTAssertEqual(strong.map { String(text[$0.range].characters) }, ["ERROR", "error"])
        XCTAssertTrue(strong.allSatisfy { $0.backgroundColor != nil })
    }

    func testTheViewsDrawInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("data-widgets") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    card(timeseries, .number(183.25), series: Self.fullSeries, size: CGSize(width: 160, height: 80))
                    card(timeseries, .number(183.25), series: Self.fullSeries, size: CGSize(width: 320, height: 160))
                    card(timeseries, .number(183.25), series: Self.fullSeries, size: CGSize(width: 640, height: 320))
                    card(timeseries, .number(183.25), size: CGSize(width: 320, height: 160))
                }
                HStack(alignment: .top, spacing: 12) {
                    card(heatmap, Self.activity(days: 400, times: false), size: CGSize(width: 160, height: 80))
                    card(heatmap, Self.activity(days: 400, times: false), size: CGSize(width: 320, height: 160))
                    card(heatmap, Self.activity(days: 400, times: false), size: CGSize(width: 640, height: 160))
                    card(heatmap, Self.activity(days: 9, times: true), size: CGSize(width: 640, height: 160))
                }
                HStack(alignment: .top, spacing: 12) {
                    card(log("error|refused"), .text(Self.logText), size: CGSize(width: 160, height: 80))
                    card(log("error|refused"), .text(Self.logText), size: CGSize(width: 640, height: 160))
                    Text(LogWidgetView.attributed((try? LogFilter(pattern: "error|refused", ignoreCase: true))?
                        .apply(text: Self.logText, tail: 4) ?? LogModel(lines: [], matched: 0, total: 0, hasPattern: true)))
                        .font(.dm(11, design: .monospaced))
                        .foregroundStyle(Color.dmInk)
                }
            }
        }
    }
}
