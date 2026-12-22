import XCTest
import SwiftUI
import PainelKit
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

    static func services(_ count: Int) -> SourceOutput {
        .json(.list((0..<count).map { index in
            let state = index % 11 == 3 ? "exited" : index % 7 == 2 ? "degraded" : "running"
            return .object(["name": .string("service-\(index + 1)"), "state": .string(state)])
        }))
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
        let bar = WidgetView(kind: MetricViews.uptime)
        var checks = SparklineHistory()
        let bucket = WidgetHistoryRule.bucket(bar) ?? 1800
        for slice in 0..<40 {
            let level: WidgetLevel = slice == 12 ? .bad : slice == 13 || slice == 30 ? .warn : .ok
            for check in 0..<3 {
                checks.append(level: slice == 13 && check == 0 ? .bad : level,
                              at: Date().addingTimeInterval(-bucket * Double(39 - slice) - Double(check)), every: bucket)
            }
        }
        let grid = WidgetView(kind: MetricViews.grid)
        var top = WidgetView(kind: MetricViews.top)
        top.value = "{{item.cpu}}"
        top.unit = "%"
        top.warn = 50
        top.crit = 80
        var long = top
        long.limit = 30
        func processes(_ count: Int) -> SourceOutput {
            .json(.list((0..<count).map { index in
                .object(["name": .string("process-with-a-long-name-\(index + 1)"), "cpu": .double(Double(count - index) * 91.5 / Double(count))])
            }))
        }
        return [
            Sample(name: "top", view: top, output: processes(8), history: []),
            Sample(name: "top of many", view: long, output: processes(30), history: []),
            Sample(name: "top of none", view: top, output: .json(.list([])), history: []),
            Sample(name: "grid", view: grid, output: services(6), history: []),
            Sample(name: "grid of many", view: grid, output: services(60), history: []),
            Sample(name: "grid of too many", view: grid, output: services(900), history: []),
            Sample(name: "grid of none", view: grid, output: .json(.list([])), history: []),
            Sample(name: "uptime", view: bar, output: .text("up"), history: checks.points),
            Sample(name: "uptime with no past", view: bar, output: .text("up"), history: []),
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

    /// Every step of Settings' text size slider. The presets were only ever
    /// drawn at 100%, which is how a grid 10% wider than its card shipped.
    static let sliderScales: [Double] = (0...16).map { 0.8 + 0.05 * Double($0) }

    func testABoxIsMeasuredBackToTheSamePointsAtEveryTextSize() {
        for scale in Self.sliderScales {
            let m = DMMetrics(scale: scale)
            XCTAssertEqual(m.base(541.5) * scale, 541.5, accuracy: 0.001, "x\(scale)")
            XCTAssertLessThanOrEqual(m.fit(108.3), 108.3 * scale, "x\(scale)")
        }
    }

    func testAGridsRowStaysInsideItsBoxAtEveryTextSize() {
        for scale in Self.sliderScales {
            let m = DMMetrics(scale: scale)
            for box in [300.0, 541.5, 900.0] {
                for count in [3, 7, 24] {
                    let layout = StatusGridLayout.of(count: count, width: m.base(box), height: m.base(220))
                    let row = StatusGridWidgetView.rowWidth(layout, m)
                    XCTAssertLessThanOrEqual(row, box + 0.001, "\(count) items in \(box) x\(scale)")
                    if layout.named, layout.columns < count {
                        XCTAssertGreaterThan(row, box * 0.97, "\(count) items fill \(box) x\(scale)")
                    }
                }
            }
        }
    }

    /// The views alone, with no card to clip them: what they draw past
    /// their box is counted.
    func testAGridAndAHeatmapDrawInsideTheirBoxAtEveryTextSize() {
        let grid = WidgetView(kind: MetricViews.grid)
        let heatmap = WidgetView(kind: MetricViews.heatmap)
        for scale in Self.sliderScales {
            for size in [CGSize(width: 300, height: 120), CGSize(width: 541.5, height: 200)] {
                let drawn = DMFitCheck.render(scale: scale) {
                    StatusGridWidgetView(view: grid, output: Self.services(7), density: .full)
                        .frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(drawn.spilledPixels, 0, "a grid spills out of \(size) x\(scale)")
                let days = DMFitCheck.render(scale: scale) {
                    HeatmapWidgetView(view: heatmap, output: DataWidgetViewsTests.activity(days: 400, times: false), density: .full)
                        .frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(days.spilledPixels, 0, "a heatmap spills out of \(size) x\(scale)")
            }
        }
    }

    func testAGrowingDashboardViewHugsItsContentAndStaysInsideACap() {
        for sample in Self.samples where WidgetContract.current.viewGrows(sample.view.kind) {
            for width in [160.0, 320, 960] {
                let hugged = DMFitCheck.render(width: width, scale: 1) {
                    card(sample, size: CGSize(width: width, height: 0), hugs: true)
                }
                XCTAssertEqual(hugged.spilledPixels, 0, "\(sample.name) spills at \(width)")
                XCTAssertGreaterThan(hugged.size.height, 44, "\(sample.name) at \(width)")
                XCTAssertLessThan(hugged.size.height, 1000, "\(sample.name) hugs its content at \(width)")
            }
            for size in [CGSize(width: 160, height: 80), CGSize(width: 320, height: 160)] {
                let boxed = DMFitCheck.render(width: size.width, scale: 1) { card(sample, size: size) }
                XCTAssertEqual(boxed.spilledPixels, 0, "\(sample.name) spills out of \(size)")
                XCTAssertEqual(boxed.size.height, size.height, accuracy: 1, "\(sample.name) in \(size)")
            }
        }
    }

    func testAnUptimeBarKeepsItsBarWhenACheckFails() {
        let sample = Self.samples.first { $0.name == "uptime" }!
        var state = SourceWidgetState()
        state.error = .timedOut(30)
        let failed = DMFitCheck.render(width: 320, scale: 1) {
            SourceWidgetContent(
                title: "Site", source: source(sample.view), state: state, history: sample.history,
                size: CGSize(width: 320, height: 0), onRun: {}, hugs: true)
        }
        let never = DMFitCheck.render(width: 320, scale: 1) {
            SourceWidgetContent(
                title: "Site", source: source(sample.view), state: state, history: [],
                size: CGSize(width: 320, height: 0), onRun: {}, hugs: true)
        }
        XCTAssertGreaterThan(failed.size.height, 44)
        XCTAssertNotEqual(failed.size.height, never.size.height, accuracy: 1, "with no history the error itself shows")
        XCTAssertEqual(UptimeWidgetView.spoken(UptimeModel.make(history: [], view: sample.view, now: Date())), "No history yet")
        XCTAssertGreaterThan(UptimeWidgetView.share(.ok), UptimeWidgetView.share(.warn))
        XCTAssertGreaterThan(UptimeWidgetView.share(.warn), UptimeWidgetView.share(.down))
        XCTAssertGreaterThan(UptimeWidgetView.share(.down), UptimeWidgetView.share(.empty))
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
                            self.card(
                                sample, size: size,
                                hugs: WidgetContract.current.viewGrows(sample.view.kind) && size.height > 160)
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.dmContentBg)
            .environment(\.dmMetrics, DMMetrics(scale: 1))
            .dmThemed()
            .painelStill()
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

    func testATopListGrowsWithItsRowsAndStopsAtItsLimit() {
        let short = Self.samples.first { $0.name == "top" }!
        let long = Self.samples.first { $0.name == "top of many" }!
        func height(_ sample: Sample) -> CGFloat {
            DMFitCheck.render(width: 320, scale: 1) { card(sample, size: CGSize(width: 320, height: 0), hugs: true) }.size.height
        }
        XCTAssertEqual(height(long) - height(short), 25 * TopWidgetView.rowHeight, accuracy: 2, "5 rows against 30")
    }
}
