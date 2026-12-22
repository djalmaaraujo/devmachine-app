import XCTest
import SwiftUI
import PainelKit
import DevmachineCore
@testable import DevmachineApp

/// Every PainelKit view drawn for real, with data of its family: inside
/// every preset and the 160x80 minimum, and in the built-in themes.
@MainActor
final class PainelWidgetViewsTests: XCTestCase {
    typealias Sample = MetricWidgetViewsTests.Sample

    private static func points(_ count: Int, step: TimeInterval) -> [SparklinePoint] {
        (0..<count).map { index in
            let wave = 48 + 22 * sin(Double(index) / 5) + Double(index % 7)
            return SparklinePoint(at: Date().addingTimeInterval(-step * Double(count - 1 - index)), value: wave)
        }
    }

    private static var checks: [SparklinePoint] {
        let bar = WidgetView(kind: MetricViews.uptime)
        let bucket = WidgetHistoryRule.bucket(bar) ?? 1800
        var history = SparklineHistory()
        for slice in 0..<40 {
            let level: WidgetLevel = slice == 12 ? .bad : slice == 30 ? .warn : .ok
            history.append(level: level, at: Date().addingTimeInterval(-bucket * Double(39 - slice)), every: bucket)
        }
        return history.points
    }

    private static func hosts() -> SourceOutput {
        .json(.object([
            "hours": .list((0..<12).map { .string(String(format: "%02d", 8 + $0)) }),
            "hosts": .list(["alpha", "beta", "gamma"].enumerated().map { index, name in
                .object(["name": .string(name), "points": .list((0..<12).map { .double(Double(10 + index * 12) + 8 * sin(Double($0 + index) / 2)) })])
            }),
        ]))
    }

    private static func pipeline() -> SourceOutput {
        let rows: [(String, String, String, String)] = [
            ("build", "passed", "acme/web main", "2m"), ("test", "running", "412 of 520 specs", "now"),
            ("deploy", "failed", "exit 1 on step migrate", "14m"), ("backup", "passed", "nightly to example.com", "6h"),
        ]
        return .json(.list(rows.map {
            .object(["name": .string($0.0), "state": .string($0.1), "note": .string($0.2), "at": .string($0.3)])
        }))
    }

    static var samples: [Sample] {
        var samples: [Sample] = []
        for kind in PainelViews.all {
            var view = WidgetView(kind: kind.name)
            let output: SourceOutput
            var history: [SparklinePoint] = []
            switch kind.family {
            case MetricViews.stat:
                view.unit = "req/s"
                view.warn = 9000
                view.icon = kind.extras["icon"] != nil ? "bolt.fill" : nil
                output = .number(5182.25)
                history = MetricWidgetViewsTests.history((0..<30).map { 4800 + 400 * sin(Double($0) / 4) + Double($0) * 9 } + [5182.25])
            case MetricViews.timeseries:
                view.unit = "%"
                output = .number(52)
                history = points(80, step: 45)
            case MetricViews.progress:
                view.goal = 8
                view.unit = "km"
                output = .number(5.4)
            case "gauge":
                view.unit = "%"
                view.warn = 70
                view.crit = 90
                output = .number(62)
            case MetricViews.top:
                if PainelViews.readsSeries(kind.name) {
                    view.items = "{{json.hosts}}"
                    view.value = "{{item.points}}"
                    view.labels = "{{json.hours}}"
                    output = hosts()
                } else {
                    view.value = "{{item.cpu}}"
                    view.unit = "%"
                    view.warn = 50
                    view.crit = 80
                    output = .json(.list((0..<6).map { index in
                        .object(["name": .string("worker-\(index + 1)"), "cpu": .double(Double(6 - index) * 14.5)])
                    }))
                }
            case MetricViews.grid:
                view.detailTemplate = kind.extras["detail"] != nil ? "{{item.note}}" : nil
                view.timeTemplate = kind.extras["time"] != nil ? "{{item.at}}" : nil
                output = pipeline()
            case MetricViews.uptime:
                view.icon = kind.extras["icon"] != nil ? "server.rack" : nil
                output = .text("up")
                history = checks
            case MetricViews.heatmap:
                output = DataWidgetViewsTests.activity(days: 30, times: true)
            case ControlViews.toggle:
                view.icon = "lightbulb.fill"
                view.label = "Desk lamp"
                view.isOnRule = StatusRule.parse("== \"on\"")
                view.turnOn = CommandSource(
                    run: "lamp", script: nil, args: ["on"], shell: false, target: .local, every: .manual, timeout: 30,
                    mode: .poll, keep: 200, parse: .text)
                view.turnOff = view.turnOn
                output = .text("on")
            default:
                view.icon = "arrow.clockwise"
                view.label = "Restart"
                output = .text("done")
            }
            samples.append(Sample(name: kind.name, view: view, output: output, history: history))
        }
        return samples
    }

    private func source(_ view: WidgetView) -> ResolvedSource {
        let command = CommandSource(
            run: "uptime", script: nil, args: [], shell: false, target: .local, every: .interval(60), timeout: 30,
            mode: .poll, keep: 200, parse: .text)
        return ResolvedSource(
            source: .command(command), view: view, every: .interval(60), needsApproval: false, package: nil, packagePath: nil)
    }

    private func card(_ sample: Sample, size: CGSize) -> some View {
        var state = SourceWidgetState()
        state.output = sample.output
        let series = sample.view.family == MetricViews.timeseries ? DataWidgetViewsTests.fullSeries : [:]
        return SourceWidgetContent(
            title: "Requests on main", source: source(sample.view), state: state, history: sample.history, series: series,
            size: size, onRun: {})
    }

    func testAListTriesAtMostFiftyRows() {
        XCTAssertEqual(PainelRows.counts(3), [3, 2, 1])
        XCTAssertEqual(PainelRows.counts(10_000).first, PainelRows.max)
    }

    func testThereIsASampleForEveryPainelView() {
        XCTAssertEqual(Self.samples.map(\.name), PainelViews.all.map(\.name))
    }

    func testEveryPainelViewFitsEveryPresetAndTheMinimum() {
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
        }
    }

    func testEveryPainelViewFitsAtEveryTextSize() {
        for sample in Self.samples {
            for scale in DMFitCheck.scales {
                let size = CGSize(width: 320 * scale, height: 160 * scale)
                let result = DMFitCheck.render(width: 320, scale: scale) { card(sample, size: size) }
                XCTAssertEqual(result.spilledPixels, 0, "\(sample.name) spills at x\(scale)")
            }
        }
    }

    func testAPainelViewWithNoDataSaysSoInPlace() {
        for sample in Self.samples where sample.view.family == MetricViews.top || sample.view.family == MetricViews.grid {
            let empty = Sample(name: sample.name, view: sample.view, output: .text("not json"), history: [])
            let result = DMFitCheck.render(width: 320, scale: 1) { card(empty, size: CGSize(width: 320, height: 160)) }
            XCTAssertEqual(result.spilledPixels, 0, "\(sample.name) error spills")
        }
    }

    /// `DEVMACHINE_RENDER=1` writes `/tmp/devmachine-painel-widgets-<theme>-<part>.png`:
    /// every PainelKit view at small, medium and large, in parts of eight
    /// so no image is too tall to encode.
    func testEveryPainelViewRendersInTheBuiltInThemes() throws {
        defer { ThemeRuntime.shared.apply(BuiltInThemes.fallback) }
        let sizes = [CGSize(width: 160, height: 160), CGSize(width: 320, height: 160), CGSize(width: 320, height: 320)]
        let all = Self.samples
        let parts = stride(from: 0, to: all.count, by: 8).map { Array(all[$0..<min($0 + 8, all.count)]) }
        for theme in BuiltInThemes.all {
            ThemeRuntime.shared.apply(theme)
            for (part, samples) in parts.enumerated() {
                let gallery = VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                        HStack(alignment: .top, spacing: 12) {
                            Text(verbatim: sample.name).font(.dm(11, weight: .medium)).foregroundStyle(Color.dmMuted)
                                .frame(width: 130, alignment: .leading)
                            ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                                self.card(sample, size: size)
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
                let image = try XCTUnwrap(renderer.nsImage, theme.name)
                XCTAssertGreaterThan(image.size.height, 0, theme.name)
                if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil {
                    let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
                    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-painel-widgets-\(theme.name)-\(part + 1).png"))
                }
            }
        }
    }
}
