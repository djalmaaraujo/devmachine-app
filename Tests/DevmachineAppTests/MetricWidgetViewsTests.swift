import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

/// The dashboard views drawn for real: inside every preset and the 160x80
/// minimum, and in each built-in theme.
@MainActor
final class MetricWidgetViewsTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    struct Sample {
        let name: String
        let view: WidgetView
        let output: SourceOutput
        let history: [SparklinePoint]
    }

    static func history(_ values: [Double], step: TimeInterval = 30) -> [SparklinePoint] {
        values.enumerated().map { index, value in
            SparklinePoint(at: Date().addingTimeInterval(-step * Double(values.count - 1 - index)), value: value)
        }
    }

    static var samples: [Sample] {
        var stat = WidgetView(kind: MetricViews.stat)
        stat.unit = "req/s"
        stat.warn = 9000
        var falling = WidgetView(kind: MetricViews.stat)
        falling.format = .bytes
        falling.good = .down
        var hot = WidgetView(kind: MetricViews.stat)
        hot.format = .percent
        hot.warn = 80
        hot.crit = 95
        let wave: [Double] = (0..<40).map { index in
            let step = Double(index)
            return 4800.0 + 400.0 * sin(step / 4.0) + step * 9.0
        }
        var ring = WidgetView(kind: MetricViews.progress)
        ring.goal = 8
        ring.unit = "km"
        var disk = WidgetView(kind: MetricViews.progress)
        disk.value = "{{json.used}}"
        disk.goalTemplate = "{{json.total}}"
        disk.format = .bytes
        disk.warn = 80
        disk.crit = 95
        let full = SourceOutput.json(.object(["used": .double(480_000_000_000), "total": .double(500_000_000_000)]))
        return [
            Sample(name: "progress", view: ring, output: .number(3), history: []),
            Sample(name: "progress critical", view: disk, output: full, history: []),
            Sample(name: "progress with no goal", view: disk, output: .json(.object(["used": .int(3), "total": .int(0)])), history: []),
            Sample(name: "stat", view: stat, output: .number(5182.25), history: history(wave + [5182.25])),
            Sample(name: "stat falling", view: falling, output: .number(1_610_612_736),
                   history: history([2_147_483_648, 1_900_000_000, 1_610_612_736])),
            Sample(name: "stat critical", view: hot, output: .number(97), history: history([91, 94, 97])),
            Sample(name: "stat with no past", view: stat, output: .number(7), history: []),
        ]
    }

    private func source(_ view: WidgetView) -> ResolvedSource {
        let command = CommandSource(
            run: "uptime", script: nil, args: [], shell: false, target: .local, every: .interval(60), timeout: 30,
            mode: .poll, keep: 200, parse: .text)
        return ResolvedSource(
            source: .command(command), view: view, every: .interval(60), needsApproval: false, package: nil, packagePath: nil)
    }

    private func card(_ sample: Sample, size: CGSize, hugs: Bool = false) -> some View {
        var state = SourceWidgetState()
        state.output = sample.output
        return SourceWidgetContent(
            title: "Requests on main", source: source(sample.view), state: state, history: sample.history, size: size,
            onRun: {}, hugs: hugs)
    }

    func testEveryDashboardViewFitsEveryPresetAndTheMinimum() {
        var sizes = WidgetContract.presetOrder.map { preset -> (String, CGSize) in
            let size = CanvasLayout.presetSize(preset)!
            return (preset, CGSize(width: size.w, height: size.h))
        }
        sizes.append(("the minimum", CGSize(width: 160, height: 80)))
        sizes.append(("a large frame", CGSize(width: 960, height: 640)))
        for sample in Self.samples where !WidgetContract.current.viewGrows(sample.view.kind) {
            for (name, size) in sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) { card(sample, size: size) }
                XCTAssertEqual(result.spilledPixels, 0, "\(sample.name) spills out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(sample.name) height in \(name)")
            }
        }
    }

    func testEveryDashboardViewFitsAtEveryTextSize() {
        for sample in Self.samples where !WidgetContract.current.viewGrows(sample.view.kind) {
            for scale in DMFitCheck.scales {
                let result = DMFitCheck.render(width: 160, scale: scale) {
                    card(sample, size: CGSize(width: 160 * scale, height: 80 * scale))
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(sample.name) spills out of the minimum at \(scale)")
            }
        }
    }

    func testAStatCardSaysItsChangeToAReaderThatCannotSeeTheArrow() {
        let view = WidgetView(kind: MetricViews.stat)
        let history = [
            SparklinePoint(at: Self.now.addingTimeInterval(-600), value: 80),
            SparklinePoint(at: Self.now, value: 100),
        ]
        let model = StatModel.make(value: 100, history: history, view: view, now: Self.now)
        XCTAssertEqual(StatWidgetView.spoken(model), "100, up 20 (25%) in 10m")
        XCTAssertEqual(StatWidgetView.spoken(StatModel.make(value: 100, history: [], view: view, now: Self.now)), "100")
        XCTAssertEqual(StatWidgetView.arrow(.up), "arrow.up.right")
        XCTAssertEqual(StatWidgetView.arrow(.down), "arrow.down.right")
        XCTAssertEqual(StatWidgetView.arrow(.flat), "arrow.right")
    }

    /// `DEVMACHINE_RENDER=1` writes `/tmp/devmachine-metric-widgets-<theme>.png`:
    /// every sample at the minimum, small, medium and large, to look at in
    /// each built-in theme.
    func testEveryDashboardViewRendersInEveryBuiltInTheme() throws {
        defer { ThemeRuntime.shared.apply(BuiltInThemes.fallback) }
        let sizes = [CGSize(width: 160, height: 80), CGSize(width: 160, height: 160), CGSize(width: 320, height: 160),
                     CGSize(width: 320, height: 320)]
        for theme in BuiltInThemes.all {
            ThemeRuntime.shared.apply(theme)
            let gallery = VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(Self.samples.enumerated()), id: \.offset) { _, sample in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                            self.card(sample, size: size, hugs: WidgetContract.current.viewGrows(sample.view.kind))
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.dmContentBg)
            .environment(\.dmMetrics, DMMetrics(scale: 1))
            .dmThemed()
            let renderer = ImageRenderer(content: gallery)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.nsImage)
            XCTAssertGreaterThan(image.size.height, 0, theme.name)
            if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil,
               let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
               let png = bitmap.representation(using: .png, properties: [:]) {
                try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-metric-widgets-\(theme.name).png"))
            }
        }
    }

    func testAProgressRingWithAGoalItCannotReadShowsTheErrorInPlace() {
        var view = WidgetView(kind: MetricViews.progress)
        view.value = "{{json.used}}"
        view.goalTemplate = "{{json.total}}"
        let answer = SourceOutput.json(.object(["used": .int(3), "total": .string("plenty")]))
        XCTAssertThrowsError(try ProgressWidgetView.model(output: answer, view: view)) { error in
            XCTAssertEqual(SourceErrorPresentation.message(error), "{{json.total}} is \"plenty\", not a number")
        }
        XCTAssertEqual(try ProgressWidgetView.model(output: .json(.object(["used": .int(3), "total": .int(4)])), view: view).percentText, "75%")
    }
}
