import XCTest
@testable import DevmachineApp
@testable import DevmachineCore

/// A press on a control view runs one of the view's own commands, behind
/// the approval of the whole widget.
@MainActor
final class ControlPressTests: XCTestCase {
    private var folder: URL!
    private var runner: ScriptedSourceRunner!
    private var launcher: AppFakeLauncher!
    private var clock = Date(timeIntervalSince1970: 1_000)
    private var controller: WidgetSourceController!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ControlPressTests-\(UUID().uuidString)")
        runner = ScriptedSourceRunner([.success(.output(.text("on")))])
        launcher = AppFakeLauncher()
        controller = makeController()
        controller.start()
    }

    override func tearDown() async throws {
        controller.stop()
        runner.release()
        launcher.releaseAll()
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeController(isDemo: Bool = false) -> WidgetSourceController {
        let environment = SourceRunEnvironment(
            cli: { CLIInvocationContext(executable: "/opt/homebrew/bin/devmachine", environment: [:]) },
            localEnvironment: [:], home: "/Users/alice", isExecutable: { _ in true })
        let runner: any SourceRunner = self.runner
        return WidgetSourceController(
            runners: SourceRunners(
                command: runner, url: runner, prompt: runner, session: runner, launcher: launcher, environment: environment),
            approvalsFile: WidgetApprovalsFile(fileURL: folder.appendingPathComponent("approvals.json")),
            historyStore: SparklineHistoryStore(directory: folder.appendingPathComponent("history")), surface: "home",
            isDemo: isDemo, startsTimer: false, now: { [unowned self] in self.clock })
    }

    private func command(_ run: String, _ args: [String] = [], every: WidgetEvery = .manual) -> CommandSource {
        CommandSource(
            run: run, script: nil, args: args, shell: false, target: .local, every: every, timeout: 30, mode: .poll,
            keep: 200, parse: .text)
    }

    private func toggle(off: [String] = ["off"], every: WidgetEvery = .interval(60)) -> SourceWidgetEntry {
        var view = WidgetView(kind: "toggle")
        view.turnOn = command("lamp", ["on"])
        view.turnOff = command("lamp", off)
        let source = WidgetSource.command(command("cat", ["/tmp/lamp"], every: every))
        return SourceWidgetEntry(
            id: "lamp",
            source: ResolvedSource(source: source, view: view, every: every, needsApproval: true, package: nil, packagePath: nil),
            isVisible: true)
    }

    private func allow(_ id: String = "lamp") {
        controller.approve(id, hash: SourceWidgetCard.shownHash(controller.approvalState(id)))
    }

    private var presses: [SourceRunRequest] { runner.requests.filter { $0.action != nil } }

    func testNoPressRunsBeforeTheWidgetIsAllowed() async {
        controller.update([toggle()])
        controller.runAction("lamp", "turn_on")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty)
        XCTAssertEqual(controller.state("lamp").actions, [:])
    }

    func testAPressRunsThatCommandAndThenReadsTheStateAgain() async {
        controller.update([toggle()])
        allow()
        await waitUntil { self.controller.state("lamp").output == .text("on") }
        let reads = runner.calls
        controller.runAction("lamp", "turn_off")
        XCTAssertEqual(controller.state("lamp").actions["turn_off"], .running)
        await waitUntil { self.controller.state("lamp").actions["turn_off"] == .succeeded(self.clock) }
        XCTAssertEqual(presses.map(\.action), ["turn_off"])
        XCTAssertEqual(runner.calls, reads + 2, "the press, then one read of the state")
        XCTAssertNil(runner.requests.last?.action)
    }

    func testAPressBuildsTheArgvOfItsOwnCommand() throws {
        let request = SourceRunRequest(instanceID: "lamp", source: toggle().source, action: "turn_on")
        let environment = SourceRunEnvironment(
            cli: { CLIInvocationContext(executable: "/opt/homebrew/bin/devmachine", environment: [:]) },
            localEnvironment: ["PATH": "/usr/bin"], home: "/Users/alice", isExecutable: { $0 == "/usr/bin/lamp" })
        let built = try CommandSourceRunner.invocation(request, environment: environment)
        XCTAssertEqual(built.invocation.executable, "/usr/bin/lamp")
        XCTAssertEqual(built.invocation.arguments, ["on"])
        XCTAssertFalse(built.remote)
        XCTAssertThrowsError(try CommandSourceRunner.invocation(
            SourceRunRequest(instanceID: "lamp", source: toggle().source, action: "turn_sideways"), environment: environment))
    }

    private func slider() -> SourceWidgetEntry {
        var view = WidgetView(kind: ControlViews.slider)
        view.step = 5
        view.setValue = command("volume", ["set"])
        let source = WidgetSource.command(command("volume", ["get"], every: .interval(60)))
        return SourceWidgetEntry(
            id: "volume",
            source: ResolvedSource(
                source: source, view: view, every: .interval(60), needsApproval: true, package: nil, packagePath: nil),
            isVisible: true)
    }

    func testChoosingAnOptionRunsItsCommandThenReadsTheStateAgain() async {
        var view = WidgetView(kind: ControlViews.select)
        view.options = ["0", "1", "2"].enumerated().map { index, speed in
            ViewAction(key: String(index), label: "Speed \(speed)", value: speed, command: command("fan", [speed]))
        }
        let source = WidgetSource.command(command("fan", ["speed"], every: .interval(60)))
        controller.update([SourceWidgetEntry(
            id: "fan",
            source: ResolvedSource(source: source, view: view, every: .interval(60), needsApproval: true, package: nil, packagePath: nil),
            isVisible: true)])
        controller.runAction("fan", "2")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty, "nothing runs before Allow")
        allow("fan")
        await waitUntil { self.runner.calls == 1 }
        controller.runAction("fan", "2")
        await waitUntil { self.controller.state("fan").actions["2"] == .succeeded(self.clock) }
        XCTAssertEqual(presses.map(\.action), ["2"])
        XCTAssertNil(presses[0].value, "an option carries no value: its command is written whole")
        XCTAssertEqual(runner.calls, 3, "the first read, the press, then one read of the state")
        controller.runAction("fan", "5")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(presses.count, 1, "an option the view does not have runs nothing")
    }

    func testASliderLetGoRunsSetWithItsValueThenReadsTheStateAgain() async {
        runner = ScriptedSourceRunner([.success(.output(.text("40")))])
        controller.stop()
        controller = makeController()
        controller.start()
        controller.update([slider()])
        controller.runAction("volume", SliderModel.set, value: 62)
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty, "nothing runs before Allow")
        allow("volume")
        await waitUntil { self.runner.calls == 1 }
        let reads = runner.calls
        controller.runAction("volume", SliderModel.set, value: 62)
        await waitUntil { self.controller.state("volume").actions[SliderModel.set] == .succeeded(self.clock) }
        XCTAssertEqual(presses.map(\.action), [SliderModel.set])
        XCTAssertEqual(presses.map(\.value), [62], "the request carries the value; the runner puts it on the range")
        XCTAssertEqual(runner.calls, reads + 2, "the press, then one read of the state")
        let built = try? CommandSourceRunner.invocation(presses[0], environment: SourceRunEnvironment(
            cli: { CLIInvocationContext(executable: "/opt/homebrew/bin/devmachine", environment: [:]) },
            localEnvironment: ["PATH": "/usr/bin"], home: "/Users/alice", isExecutable: { $0 == "/usr/bin/volume" }))
        XCTAssertEqual(built?.invocation.arguments, ["set", "60"])
    }

    func testABoardEditToOneCommandStopsEveryPressUntilAllowedAgain() async {
        controller.update([toggle()])
        allow()
        await waitUntil { self.controller.state("lamp").output != nil }
        controller.update([toggle(off: ["off", "--forever"])])
        guard case .waiting = controller.approvalState("lamp") else { return XCTFail("the edit must ask again") }
        let before = runner.calls
        controller.runAction("lamp", "turn_on")
        controller.runAction("lamp", "turn_off")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(runner.calls, before, "turn_on did not change, and it is blocked all the same")
        allow()
        controller.runAction("lamp", "turn_on")
        await waitUntil { self.presses.count == 1 }
    }

    func testAFailedPressStaysOnTheTileAndTheStateIsNotReadAgain() async {
        controller.update([toggle(every: .manual)])
        allow()
        let failing = ScriptedSourceRunner([.failure(.exited(status: 1, stderr: "no lamp"))])
        controller.stop()
        runner = failing
        controller = makeController()
        controller.start()
        controller.update([toggle(every: .manual)])
        controller.runAction("lamp", "turn_on")
        await waitUntil { self.controller.state("lamp").actions["turn_on"] == .failed(.exited(status: 1, stderr: "no lamp")) }
        XCTAssertEqual(failing.calls, 1)
        XCTAssertEqual(ToggleModel.status(controller.state("lamp"), now: clock), .failed(.exited(status: 1, stderr: "no lamp")))
    }

    func testASecondPressWaitsForTheFirst() async {
        runner = ScriptedSourceRunner([.success(.output(.text("on")))], gated: true)
        controller.stop()
        controller = makeController()
        controller.start()
        controller.update([toggle(every: .manual)])
        allow()
        controller.runAction("lamp", "turn_on")
        controller.runAction("lamp", "turn_off")
        await waitUntil { self.runner.calls == 1 }
        XCTAssertEqual(presses.map(\.action), ["turn_on"])
        runner.release()
    }

    func testDemoModeNeverRunsAPress() async {
        controller.stop()
        controller = makeController(isDemo: true)
        controller.start()
        controller.update([toggle()])
        controller.runAction("lamp", "turn_on")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty)
    }

    func testAKeyTheViewDoesNotHaveRunsNothing() async {
        controller.update([toggle()])
        allow()
        await waitUntil { self.controller.state("lamp").output != nil }
        let before = runner.calls
        controller.runAction("lamp", "turn_sideways")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(runner.calls, before)
    }

    private func grid(second: [String] = ["-a", "Calculator"]) -> SourceWidgetEntry {
        var view = WidgetView(kind: "buttons")
        view.buttons = [
            ViewAction(key: "0", label: "Hello", command: command("say", ["hello"])),
            ViewAction(key: "1", label: "Calculator", command: command("open", second)),
        ]
        return SourceWidgetEntry(
            id: "pad",
            source: ResolvedSource(source: .none, view: view, every: .manual, needsApproval: true, package: nil, packagePath: nil),
            isVisible: true)
    }

    func testAGridRunsOnlyTheButtonPressedAndNothingByItself() async {
        controller.update([grid()])
        allow("pad")
        controller.tick()
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty, "a grid has no source to run")
        controller.runAction("pad", "1")
        await waitUntil { self.controller.state("pad").actions["1"] == .succeeded(self.clock) }
        XCTAssertEqual(runner.requests.map(\.action), ["1"])
        XCTAssertNil(controller.state("pad").actions["0"])
    }

    func testAnEditToOneGridButtonStopsTheOthersToo() async {
        controller.update([grid()])
        allow("pad")
        controller.update([grid(second: ["-a", "Terminal"])])
        guard case .waiting = controller.approvalState("pad") else { return XCTFail("the edit must ask again") }
        controller.runAction("pad", "0")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty)
    }

    func testALauncherIsNeverAJobAndNeverRunsAnything() async {
        var view = WidgetView(kind: "launcher")
        view.launch = .workspace("acme")
        let entry = SourceWidgetEntry(
            id: "open",
            source: ResolvedSource(source: .none, view: view, every: .manual, needsApproval: false, package: nil, packagePath: nil),
            isVisible: true)
        controller.update([entry])
        XCTAssertEqual(controller.approvalState("open"), .notNeeded)
        controller.tick()
        controller.runNow("open")
        controller.runAction("open", "0")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(runner.requests.isEmpty)
    }
}
