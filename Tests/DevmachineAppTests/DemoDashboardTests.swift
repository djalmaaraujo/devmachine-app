import XCTest
@testable import DevmachineApp
@testable import DevmachineCore

/// The website's "Ask for a dashboard" loop: the page an agent would write,
/// what each widget on it shows, and the one rule that matters most: a
/// demo's invented answers never stand in for an approval.
@MainActor
final class DemoDashboardTests: XCTestCase {
    private var folder: URL!
    private var runner: ScriptedSourceRunner!
    private var launcher: AppFakeLauncher!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("DemoDashboardTests-\(UUID().uuidString)")
        runner = ScriptedSourceRunner([.success(.output(.text("on")))])
        launcher = AppFakeLauncher()
    }

    override func tearDown() async throws {
        runner.release()
        launcher.releaseAll()
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeController(isDemo: Bool) -> WidgetSourceController {
        let environment = SourceRunEnvironment(
            cli: { CLIInvocationContext(executable: "/opt/homebrew/bin/devmachine", environment: [:]) },
            localEnvironment: [:], home: "/Users/alice", isExecutable: { _ in true })
        let runner: any SourceRunner = self.runner
        return WidgetSourceController(
            runners: SourceRunners(
                command: runner, url: runner, prompt: runner, session: runner, launcher: launcher, environment: environment),
            approvalsFile: WidgetApprovalsFile(fileURL: folder.appendingPathComponent("approvals.json")),
            historyStore: SparklineHistoryStore(directory: folder.appendingPathComponent("history")), surface: "home",
            isDemo: isDemo, startsTimer: false)
    }

    private func board(canvasWidth: Int = DemoDashboard.walkCanvasWidth) throws -> Board {
        try BoardCodec.decode(DemoDashboard.boardText(canvasWidth: canvasWidth))
    }

    private func resolve(_ widget: BoardWidget) -> WidgetResolution? {
        HomeCatalog.resolve(widget, catalog: DemoData.widgetCatalog)
    }

    private func entries() throws -> [SourceWidgetEntry] {
        HomeBoardController.sourceEntries(board: try board(), resolve: resolve, isOnScreen: { _ in true })
    }

    private func restartKey() throws -> String {
        let actions = try XCTUnwrap(entries().first { $0.id == DemoDashboard.actions })
        return try XCTUnwrap(actions.source.view.buttons.first { $0.label == DemoDashboard.restartLabel }?.key)
    }

    // MARK: - The board

    func testThePageIsABoardTheAppReadsAndEveryEntryResolves() throws {
        let board = try board()
        XCTAssertEqual(board.surface, DefaultBoard.surface)
        XCTAssertEqual(board.widgets.map(\.id), [
            "load", "cpu", "memory", "disk", "load-chart", "services", "processes", "site", "logs", "checks",
            "sessions", "maintenance", "actions", "open-site",
        ])
        for widget in board.widgets {
            guard case .ready? = resolve(widget) else { return XCTFail("\(widget.id) does not resolve") }
        }
        XCTAssertEqual(
            board.widgets.filter { $0.inline == nil }.map(\.type),
            ["devmachine-app/pull-request-checks", "devmachine-app/agent-sessions"])
    }

    func testEveryViewAskedForIsOnThePage() throws {
        let kinds = Set(try board().widgets.compactMap { widget -> String? in
            guard case let .ready(resolved)? = resolve(widget) else { return nil }
            return resolved.viewKind
        })
        XCTAssertEqual(kinds, [
            "stat", "progress", "timeseries", "uptime", "grid", "top", "log", "toggle", "buttons", "launcher",
            "app.pull-request-checks", "app.agent-sessions",
        ])
    }

    func testEveryCommandRunsOnTheWorkspaceAndTheDataIsInvented() throws {
        let text = DemoDashboard.boardText()
        XCTAssertEqual(
            text.components(separatedBy: "target: {workspace: globex}").count - 1,
            text.components(separatedBy: "target:").count - 1)
        XCTAssertTrue(text.contains("https://globex.example.com/health"))
        XCTAssertTrue(DemoDashboard.logText(restarted: true).contains("203.0.113.44"))
        XCTAssertTrue(DemoDashboard.pullRequests.allSatisfy { $0.repo.hasPrefix("globex/") })
    }

    func testTheWidgetsFillTheCanvasInFourColumnsWithoutOverlapping() throws {
        for width in [DemoDashboard.walkCanvasWidth, 1100, 1500] {
            let widgets = try board(canvasWidth: width).widgets
            let columns = DemoDashboard.columns(canvasWidth: width)
            XCTAssertEqual(columns.x[3] + columns.last, width - columns.x[0], "\(width): the margins match")
            let rects = widgets.map { widget -> CGRect in
                let height = widget.isAuto ? DemoDashboard.listHeight : widget.frame.h
                return CGRect(x: widget.frame.x, y: widget.frame.y, width: widget.frame.w, height: height)
            }
            for (index, rect) in rects.enumerated() {
                XCTAssertLessThanOrEqual(Int(rect.maxX), width - columns.x[0], widgets[index].id)
                for (other, second) in rects.enumerated() where other > index {
                    XCTAssertFalse(rect.intersects(second), "\(width): \(widgets[index].id) overlaps \(widgets[other].id)")
                }
            }
            let bottoms = Set(rects.filter { $0.minY >= rects[9].minY - 100 && $0.minY < rects[11].minY }.map { Int($0.maxY) })
            XCTAssertEqual(bottoms.count, 2, "\(width): the bar ends above the log, the rest of the row ends together")
        }
    }

    func testInstallingAddsOnePageToHomeAndRemovingLeavesTheFirstAlone() throws {
        let config = folder.appendingPathComponent("config")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        let catalog = WidgetCatalogStore(read: { DemoData.widgetCatalog })
        catalog.seed(DemoData.widgetCatalog)
        let controller = HomeBoardController(
            placementsFile: WidgetPlacementsFile(fileURL: folder.appendingPathComponent("widget-placements.json")),
            catalog: catalog, configPath: { nil }, sources: makeController(isDemo: true))
        controller.defaultBoard = { DefaultBoard.make(harnesses: ["claude"], canvasWidth: $0) }
        controller.canvasWidth = DemoDashboard.walkCanvasWidth
        controller.open(configDirectory: config.path)
        XCTAssertEqual(controller.pages, [.first])

        DemoDashboard.install(in: controller)
        XCTAssertEqual(controller.pages, [.first, DemoDashboard.page])
        XCTAssertEqual(controller.current, .first, "the page is there; Home has not turned to it")
        let file = config.appendingPathComponent("boards/home/globex.yml")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), DemoDashboard.boardText())

        controller.show(DemoDashboard.page)
        let widgets = try XCTUnwrap(controller.store?.board?.widgets)
        XCTAssertEqual(widgets.count, 14)
        for widget in widgets {
            guard case .ready? = controller.resolution(of: widget) else { return XCTFail("\(widget.id) does not resolve") }
        }

        controller.pageSlide = 0.5
        DemoDashboard.remove(from: controller)
        XCTAssertEqual(controller.pages, [.first])
        XCTAssertEqual(controller.current, .first)
        XCTAssertEqual(controller.pageSlide, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: - The seeds

    func testEveryWidgetThatWouldRunHasAnAnswerItsViewCanDraw() throws {
        let seeds = DemoDashboard.seeds(now: Date(timeIntervalSince1970: 1_800_000_000), restartKey: try restartKey())
        let entries = try entries()
        XCTAssertEqual(
            Set(entries.filter { $0.source.view.kind != "launcher" }.map(\.id)), Set(seeds.keys),
            "a widget without a seed would draw the demo placeholder")
        for entry in entries {
            guard let seed = seeds[entry.id] else { continue }
            let view = entry.source.view
            switch view.kind {
            case "stat", "progress", "timeseries":
                let output = try XCTUnwrap(seed.output, entry.id)
                XCTAssertNoThrow(try ValueExtraction.number(from: output, view: view), entry.id)
            case "toggle":
                XCTAssertEqual(try ToggleModel.isOn(output: try XCTUnwrap(seed.output), view: view), false)
            case "grid", "top":
                guard case .json? = seed.output else { return XCTFail("\(entry.id) needs a JSON answer") }
            case "uptime":
                XCTAssertEqual(UptimeModel.level(of: try XCTUnwrap(seed.output), view: view), .ok)
            case "log":
                guard case let .text(text)? = seed.output else { return XCTFail("the log needs text") }
                let model = try LogFilter(pattern: view.pattern, ignoreCase: view.ignoreCase)
                    .apply(TextTail.lines(of: text, tail: nil), tail: view.tail)
                XCTAssertEqual(model.lines.count, 6, "six lines fit the card; a seventh would be cut")
            default:
                XCTAssertEqual(view.kind, "buttons")
            }
        }
    }

    func testTheHistoriesAreBoundedAndReachBackTheirWindow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let seeds = DemoDashboard.seeds(now: now)
        for id in [DemoDashboard.load, DemoDashboard.cpu, DemoDashboard.memory] {
            let points = seeds[id]?.history?.points ?? []
            XCTAssertEqual(points.count, 60, id)
            XCTAssertEqual(points.last?.at, now, id)
            XCTAssertEqual(points.first?.at, now.addingTimeInterval(-59 * 60), id)
            XCTAssertGreaterThan(Set(points.map(\.value)).count, 5, "\(id) moves")
        }
        let layers = seeds[DemoDashboard.loadChart]?.history?.layers ?? [:]
        XCTAssertEqual(Set(layers.keys), Set(TimeSeriesRange.allCases.map(\.rawValue)))
        for range in TimeSeriesRange.allCases {
            let points = layers[range.rawValue] ?? []
            XCTAssertEqual(points.count, SparklineHistory.capacity, range.rawValue)
            XCTAssertEqual(points.last?.at, now, range.rawValue)
        }
        let slices = seeds[DemoDashboard.uptime]?.history?.points ?? []
        XCTAssertEqual(slices.count, 48)
        XCTAssertEqual(slices.reduce(0) { $0 + ($1.samples ?? 0) }, 48 * 30)
        XCTAssertEqual(slices.reduce(0) { $0 + ($1.down ?? 0) }, 19)
        XCTAssertEqual(Set(zip(slices, slices.dropFirst()).map { $1.at.timeIntervalSince($0.at) }), [1800])
    }

    func testTheSameMomentIsAlwaysTheSameSeeds() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(DemoDashboard.seeds(.restarted, now: now), DemoDashboard.seeds(.restarted, now: now))
        XCTAssertEqual(DemoDashboard.wave(count: 20, base: 1, swing: 0.5), DemoDashboard.wave(count: 20, base: 1, swing: 0.5))
    }

    func testAPressShowsRunningThenDoneAndTheNumbersMove() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let key = try restartKey()
        let steady = DemoDashboard.seeds(.steady, now: now, restartKey: key)
        let restarting = DemoDashboard.seeds(.restarting, now: now, restartKey: key)
        let restarted = DemoDashboard.seeds(.restarted, now: now, restartKey: key)
        XCTAssertEqual(steady[DemoDashboard.actions]?.actions, [:])
        XCTAssertEqual(restarting[DemoDashboard.actions]?.actions, [key: .running])
        XCTAssertEqual(restarted[DemoDashboard.actions]?.actions, [key: .succeeded(now)])
        XCTAssertNotEqual(restarting[DemoDashboard.services], steady[DemoDashboard.services])
        XCTAssertEqual(restarted[DemoDashboard.services], steady[DemoDashboard.services])
        XCTAssertEqual(steady[DemoDashboard.load]?.output, .number(0.42))
        XCTAssertEqual(restarted[DemoDashboard.load]?.output, .number(0.93))
        XCTAssertEqual(restarted[DemoDashboard.loadChart]?.output, .number(0.93))
        XCTAssertNotEqual(restarted[DemoDashboard.logs], steady[DemoDashboard.logs])

        let switching = DemoDashboard.seeds(.switching, now: now, restartKey: key)
        let on = DemoDashboard.seeds(.maintenance, now: now, restartKey: key)
        XCTAssertEqual(switching[DemoDashboard.maintenance]?.actions, [ToggleModel.turnOn: .running])
        XCTAssertEqual(switching[DemoDashboard.maintenance]?.output, .text("off"))
        XCTAssertEqual(on[DemoDashboard.maintenance]?.output, .text("on"))
        XCTAssertEqual(on[DemoDashboard.maintenance]?.actions, [ToggleModel.turnOn: .succeeded(now)])
    }

    // MARK: - Approvals

    /// Outside demo mode a seed is nothing: the widget still waits for
    /// Allow, shows no invented answer, and its card is the approval card.
    func testSeedsAreIgnoredOutsideDemoModeAndEveryCommandStillWaitsForAllow() async throws {
        let controller = makeController(isDemo: false)
        controller.start()
        defer { controller.stop() }
        let entries = try entries()
        controller.update(entries)
        controller.seedDemo(DemoDashboard.seeds(restartKey: try restartKey()))

        XCTAssertEqual(controller.demoSeeds, [:])
        for entry in entries where entry.source.needsApproval {
            XCTAssertFalse(controller.isDemoSeeded(entry.id), entry.id)
            let approval = controller.approvalState(entry.id)
            guard case .waiting = approval else { return XCTFail("\(entry.id) must wait for Allow") }
            XCTAssertFalse(approval.canRun, entry.id)
            XCTAssertNil(controller.state(entry.id).output, entry.id)
            XCTAssertTrue(controller.history(entry.id).isEmpty, entry.id)
            XCTAssertEqual(
                SourceWidgetCardMode.of(
                    approval: approval, needsApproval: true, isDemo: controller.isDemoMode,
                    viewKind: entry.source.view.kind, isSeeded: controller.isDemoSeeded(entry.id)),
                .approval, entry.id)
        }
        controller.runAction(DemoDashboard.actions, try restartKey())
        controller.runAction(DemoDashboard.maintenance, ToggleModel.turnOn)
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(
            Set(runner.requests.map(\.instanceID)), [DemoDashboard.uptime],
            "only the url check runs, which never asks; no command runs before Allow")
        XCTAssertTrue(runner.requests.allSatisfy { $0.action == nil }, "no press ran")
    }

    /// The card mode never trusts `isSeeded` by itself: without demo mode
    /// the approval decides.
    func testASeededFlagAloneNeverSkipsTheApprovalCard() {
        func mode(_ approval: ApprovalState, demo: Bool, seeded: Bool) -> SourceWidgetCardMode {
            SourceWidgetCardMode.of(approval: approval, needsApproval: true, isDemo: demo, viewKind: "stat", isSeeded: seeded)
        }
        XCTAssertEqual(mode(.waiting(hash: "abc"), demo: false, seeded: true), .approval)
        XCTAssertEqual(mode(.denied(hash: "abc"), demo: false, seeded: true), .approval)
        XCTAssertEqual(mode(.notNeeded, demo: false, seeded: true), .approval)
        XCTAssertEqual(mode(.waiting(hash: "abc"), demo: true, seeded: false), .approval)
        XCTAssertEqual(mode(.waiting(hash: "abc"), demo: true, seeded: true), .content)
    }

    /// In demo mode a seed is drawn, and that is all: it records no
    /// decision, the widget still counts as waiting, and nothing runs.
    func testInDemoModeASeedIsDrawnButAllowsAndRunsNothing() async throws {
        let controller = makeController(isDemo: true)
        controller.start()
        defer { controller.stop() }
        let key = try restartKey()
        controller.update(try entries())
        controller.seedDemo(DemoDashboard.seeds(restartKey: key))

        XCTAssertTrue(controller.isDemoSeeded(DemoDashboard.load))
        XCTAssertEqual(controller.state(DemoDashboard.load).output, .number(0.42))
        XCTAssertEqual(controller.history(DemoDashboard.load).count, 60)
        XCTAssertEqual(controller.series(DemoDashboard.loadChart)["1h"]?.count, SparklineHistory.capacity)
        guard case .waiting = controller.approvalState(DemoDashboard.load) else {
            return XCTFail("a seed is not an approval")
        }
        XCTAssertEqual(controller.approvals, WidgetApprovals())
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("approvals.json").path))

        controller.runNow(DemoDashboard.load)
        controller.runAction(DemoDashboard.actions, key)
        controller.runAction(DemoDashboard.maintenance, ToggleModel.turnOn)
        controller.tick()
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty, "demo mode never runs a widget")
    }

    // MARK: - What the agent says

    func testTheAgentsCommandsAreTheCLIsOwn() {
        let lines = DemoSiteWalk.dashboardPlayed.last?.transcript.components(separatedBy: "\n") ?? []
        let commands = lines.compactMap { line -> String? in
            guard let start = line.range(of: "Bash("), line.hasSuffix(")") else { return nil }
            return String(line[start.upperBound...].dropLast())
        }
        XCTAssertEqual(commands, [
            "devmachine widgets add devmachine-app/agent-sessions --page globex",
            "devmachine widgets add devmachine-app/pull-request-checks --page globex --at 344,24",
            "devmachine widgets validate",
        ])
        XCTAssertTrue(lines.contains { $0.contains("added agent-sessions (devmachine-app/agent-sessions) to the home/globex board at 24,24") })
        XCTAssertTrue(lines.contains { $0.contains("2 checked, all fine") })
        XCTAssertTrue(lines.contains { $0.contains("Write(boards/home/globex.yml)") })
        XCTAssertTrue(lines.contains { $0.contains("14 widgets") })
        XCTAssertEqual(try? BoardCodec.decode(DemoDashboard.boardText()).widgets.count, 14)
        XCTAssertTrue(lines.contains { $0.contains(DemoSiteWalk.dashboardRequest) })
    }
}
