import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

/// The one-value views (number, gauge, status, sparkline) drawn for real:
/// inside every preset and the minimum, at every text size, in every theme.
@MainActor
final class ValueWidgetViewsTests: XCTestCase {
    struct Sample {
        let name: String
        let view: WidgetView
        let output: SourceOutput
        var history: [SparklinePoint] = []
    }

    static var samples: [Sample] {
        var number = WidgetView(kind: "number")
        number.unit = "req/s"
        var gauge = WidgetView(kind: "gauge")
        gauge.unit = "%"
        gauge.warn = 70
        gauge.crit = 90
        var bytes = WidgetView(kind: "gauge")
        bytes.format = .bytes
        bytes.max = 2_147_483_648
        let status = WidgetView(kind: "status")
        var sparkline = WidgetView(kind: "sparkline")
        sparkline.unit = "ms"
        let wave = (0..<40).map { index in 120 + 40 * sin(Double(index) / 4) }
        let history = wave.enumerated().map { index, value in
            SparklinePoint(at: Date().addingTimeInterval(-30 * Double(wave.count - 1 - index)), value: value)
        }
        return [
            Sample(name: "number", view: number, output: .number(5182.25)),
            Sample(name: "gauge", view: gauge, output: .number(42)),
            Sample(name: "gauge warning", view: gauge, output: .number(76)),
            Sample(name: "gauge critical", view: gauge, output: .number(97)),
            Sample(name: "gauge of bytes", view: bytes, output: .number(1_610_612_736)),
            Sample(name: "status up", view: status, output: .status(code: 200, latency: 0.12)),
            Sample(name: "status down", view: status, output: .status(code: 503, latency: 2.4)),
            Sample(name: "sparkline", view: sparkline, output: .number(wave.last!), history: history),
            Sample(name: "sparkline with no past", view: sparkline, output: .number(7)),
        ]
    }

    private func source(_ view: WidgetView) -> ResolvedSource {
        let command = CommandSource(
            run: "probe", script: nil, args: [], shell: false, target: .local, every: .interval(60), timeout: 30,
            mode: .poll, keep: 200, parse: .number)
        return ResolvedSource(
            source: .command(command), view: view, every: .interval(60), needsApproval: false, package: nil, packagePath: nil)
    }

    private func card(_ sample: Sample, size: CGSize) -> some View {
        var state = SourceWidgetState()
        state.output = sample.output
        return SourceWidgetContent(
            title: "API on main", source: source(sample.view), state: state, history: sample.history, size: size,
            onRun: {})
    }

    func testEveryValueViewFitsEveryPresetAndTheMinimum() {
        var sizes = WidgetContract.presetOrder.map { preset -> (String, CGSize) in
            let size = CanvasLayout.presetSize(preset)!
            return (preset, CGSize(width: size.w, height: size.h))
        }
        sizes.append(("the minimum", CGSize(width: 160, height: 80)))
        sizes.append(("a large frame", CGSize(width: 960, height: 640)))
        for sample in Self.samples {
            for (name, size) in sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) { card(sample, size: size) }
                XCTAssertEqual(result.spilledPixels, 0, "\(sample.name) spills out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(sample.name) height in \(name)")
            }
            for scale in DMFitCheck.scales {
                let result = DMFitCheck.render(width: 160, scale: scale) {
                    card(sample, size: CGSize(width: 160 * scale, height: 80 * scale))
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(sample.name) spills out of the minimum at \(scale)")
            }
        }
    }

    /// `DEVMACHINE_RENDER=1` writes `/tmp/devmachine-value-widgets-<theme>.png`.
    func testEveryValueViewDrawsInEveryBuiltInTheme() throws {
        let sizes = [CGSize(width: 160, height: 80), CGSize(width: 320, height: 160), CGSize(width: 320, height: 320)]
        try AgentWidgetSamples.renderInEveryTheme("value-widgets") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(Self.samples.enumerated()), id: \.offset) { _, sample in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                            self.card(sample, size: size)
                        }
                    }
                }
            }
        }
    }
}
