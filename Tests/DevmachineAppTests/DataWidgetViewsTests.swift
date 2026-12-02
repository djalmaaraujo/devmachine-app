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

    func testTheViewsDrawInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("data-widgets") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    card(timeseries, .number(183.25), series: Self.fullSeries, size: CGSize(width: 160, height: 80))
                    card(timeseries, .number(183.25), series: Self.fullSeries, size: CGSize(width: 320, height: 160))
                    card(timeseries, .number(183.25), series: Self.fullSeries, size: CGSize(width: 640, height: 320))
                    card(timeseries, .number(183.25), size: CGSize(width: 320, height: 160))
                }
            }
        }
    }
}
