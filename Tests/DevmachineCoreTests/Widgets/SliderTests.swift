import XCTest
@testable import DevmachineCore

/// A slider's range, the value it hands its command, and what its approval
/// covers, read from a board the way the app reads it.
final class SliderTests: XCTestCase {
    private func resolved(_ entry: String, file: StaticString = #filePath, line: UInt = #line) throws -> ResolvedSource {
        let text = """
            format: 1
            surface: home
            widgets:
              - id: tile
                title: Volume
            \(entry.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n"))
                frame: {x: 24, y: 24, w: 320, h: 160}
                size: medium
                minimized: false
                z: 1

            """
        let board = try BoardCodec.decode(text)
        guard case let .ready(widget) = WidgetResolution.resolveInline(board.widgets[0]) else {
            XCTFail("the entry did not resolve", file: file, line: line)
            throw WidgetCommandError.nothingToRun
        }
        return try XCTUnwrap(widget.source, file: file, line: line)
    }

    private func hash(_ entry: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        try XCTUnwrap(ApprovalSubject.hash(for: resolved(entry, file: file, line: line), context: [:]), file: file, line: line)
    }

    private func problem(_ entry: String) -> String? {
        do {
            _ = try resolved(entry)
            return nil
        } catch let problem as BoardProblem {
            return problem.message
        } catch {
            return "\(error)"
        }
    }

    private let shell = """
        source: {kind: command, run: cat /tmp/volume, shell: true, every: 10s}
        view:
          kind: slider
          min: 0
          max: 100
          step: 5
          unit: "%"
          set: {run: 'echo "$DM_INPUT_VALUE" > /tmp/volume', shell: true}
        """

    private let program = """
        source: {kind: command, run: volume, args: [get], every: 10s, parse: number}
        view: {kind: slider, set: {run: volume, args: [set]}}
        """

    // MARK: the range

    func testAValueLandsOnTheNearestStepInsideTheRange() {
        let range = SliderModel.Range(min: 0, max: 100, step: 5)
        XCTAssertEqual(range.snapped(42), 40)
        XCTAssertEqual(range.snapped(43), 45)
        XCTAssertEqual(range.snapped(-20), 0)
        XCTAssertEqual(range.snapped(1e9), 100)
        XCTAssertEqual(range.snapped(.nan), 0)
        XCTAssertEqual(range.snapped(.infinity), 0, "a value that is not a number never reaches the command")
    }

    func testStepsCountFromTheMinimumAndTheEndIsAlwaysReachable() {
        let odd = SliderModel.Range(min: 3, max: 10, step: 4)
        XCTAssertEqual(odd.snapped(4), 3)
        XCTAssertEqual(odd.snapped(6), 7)
        XCTAssertEqual(odd.snapped(9.4), 10, "the last step falls short of the end, so the end is itself a stop")
        XCTAssertEqual(odd.snapped(10), 10)
        XCTAssertEqual(odd.stepped(7, by: 1), 10)
        XCTAssertEqual(odd.stepped(3, by: -1), 3)
    }

    func testAFractionalStepLeavesNoBinaryDust() {
        let range = SliderModel.Range(min: 0, max: 1, step: 0.1)
        XCTAssertEqual(range.snapped(0.3000000001), 0.3)
        XCTAssertEqual(GoFloat.json(range.snapped(0.1 + 0.2)), "0.3")
        XCTAssertEqual(range.value(atFraction: 0.72), 0.7)
        XCTAssertEqual(range.value(atFraction: 7), 1)
        XCTAssertEqual(range.value(atFraction: -1), 0)
    }

    func testANegativeRangeWorksLikeAnyOther() {
        let range = SliderModel.Range(min: -10, max: 10, step: 2.5)
        XCTAssertEqual(range.snapped(-3), -2.5)
        XCTAssertEqual(range.fraction(of: 0), 0.5)
        XCTAssertEqual(range.fraction(of: 99), 1)
        XCTAssertEqual(range.fraction(of: -99), 0)
    }

    func testARangeThatIsNotOneGivesItsMinimumAndNoFraction() {
        for broken in [
            SliderModel.Range(min: 5, max: 5, step: 1), SliderModel.Range(min: 0, max: 10, step: 0),
            SliderModel.Range(min: 0, max: 10, step: 11), SliderModel.Range(min: 9, max: 1, step: 1),
        ] {
            XCTAssertFalse(broken.isValid)
            XCTAssertEqual(broken.snapped(7), broken.min)
            XCTAssertEqual(broken.fraction(of: 7), 0)
        }
    }

    // MARK: the value read and the word sent

    func testTheStateIsANumberHoweverItIsPrinted() throws {
        var view = WidgetView(kind: ControlViews.slider)
        XCTAssertEqual(try SliderModel.current(output: .text(" 40\n"), view: view), 40)
        XCTAssertEqual(try SliderModel.current(output: .number(12.5), view: view), 12.5)
        view.value = "{{json.level}}"
        XCTAssertEqual(try SliderModel.current(output: .json(.object(["level": .int(7)])), view: view), 7)
        XCTAssertThrowsError(try SliderModel.current(output: .text("loud"), view: view))
        XCTAssertThrowsError(try SliderModel.current(output: .text(""), view: view))
        XCTAssertThrowsError(try SliderModel.current(output: .text("nan"), view: view))
        XCTAssertThrowsError(try SliderModel.current(output: .json(.object(["level": .bool(true)])), view: view))
    }

    func testTheWordSentIsOnlyANumberOnAStep() {
        var view = WidgetView(kind: ControlViews.slider)
        view.step = 5
        XCTAssertEqual(SliderModel.argument(42, view: view), "40")
        XCTAssertEqual(SliderModel.argument(1e12, view: view), "100")
        view.min = -1
        view.max = 1
        view.step = 0.25
        XCTAssertEqual(SliderModel.argument(-0.3, view: view), "-0.25")
        XCTAssertEqual(SliderModel.label(0.5, view: view), "0.5")
        view.unit = "%"
        XCTAssertEqual(SliderModel.label(1, view: view), "1 %")
    }

    // MARK: reading

    func testASliderReadsItsRangeAndItsSetCommand() throws {
        let view = try resolved(shell).view
        XCTAssertEqual(SliderModel.Range(view), SliderModel.Range(min: 0, max: 100, step: 5))
        XCTAssertEqual(view.actions.map(\.key), [SliderModel.set])
        XCTAssertEqual(view.unit, "%")
        XCTAssertEqual(SliderModel.Range(try resolved(program).view), SliderModel.Range(min: 0, max: 100, step: 1))
        XCTAssertTrue(ControlViews.isControl(view.kind))
    }

    func testEachRangeRuleSaysItsOwnProblem() {
        XCTAssertEqual(
            problem(program.replacingOccurrences(of: ", set: {run: volume, args: [set]}", with: "")),
            "widget \"tile\": a slider view needs view.set: the command a press runs, such as {run: say, args: [hello]}")
        XCTAssertEqual(
            problem(shell.replacingOccurrences(of: "min: 0", with: "min: 200")), "widget \"tile\": view.max 100 must be above view.min 200")
        XCTAssertEqual(problem(shell.replacingOccurrences(of: "step: 5", with: "step: 0")), "widget \"tile\": view.step 0 must be above 0")
        XCTAssertEqual(
            problem(shell.replacingOccurrences(of: "step: 5", with: "step: 500")),
            "widget \"tile\": view.step 500 is wider than the range 0 to 100")
        XCTAssertEqual(problem(shell.replacingOccurrences(of: "step: 5", with: "step: big")), "widget \"tile\": view.step must be a number")
        XCTAssertEqual(
            problem(shell.replacingOccurrences(of: "shell: true}", with: "shell: true, every: 5s}")),
            "widget \"tile\": view.set.every is not a field of what a press runs: it takes args, run, shell, target, timeout")
    }

    // MARK: how the value travels

    func testAShellLineReadsTheValueFromTheEnvironmentAndNeverHoldsIt() throws {
        let source = try resolved(shell)
        let built = try XCTUnwrap(source.action(SliderModel.set, context: [:], value: 42))
        XCTAssertEqual(
            built.process,
            .shell(line: #"echo "$DM_INPUT_VALUE" > /tmp/volume"#, environment: ["DM_INPUT_VALUE": "40"]))
        let local = try XCTUnwrap(ArgvBuilder.local(built.process, environment: ["PATH": "/usr/bin"], home: "/Users/alice"))
        XCTAssertEqual(local.arguments, ["-c", #"echo "$DM_INPUT_VALUE" > /tmp/volume"#], "the line is the one approved, byte for byte")
        XCTAssertEqual(local.environment?["DM_INPUT_VALUE"], "40")
        let remote = try XCTUnwrap(ArgvBuilder.remote(
            built.process, target: .machine("main"), cli: CLIInvocationContext(executable: "devmachine", environment: [:])))
        XCTAssertEqual(
            remote.arguments,
            ["--machine", "main", "run", "--no-log", "--argv", "--", "/usr/bin/env", "DM_INPUT_VALUE=40", "/bin/sh", "-c",
             #"echo "$DM_INPUT_VALUE" > /tmp/volume"#])
    }

    func testAProgramGetsTheValueAsItsLastArgument() throws {
        let built = try XCTUnwrap(try resolved(program).action(SliderModel.set, context: [:], value: 73.4))
        XCTAssertEqual(built.process, .argv(["volume", "set", "73"]))
    }

    func testAValueOutsideTheRangeNeverReachesTheCommand() throws {
        let source = try resolved(shell)
        for (asked, sent) in [(-500.0, "0"), (1e30, "100"), (99.9, "100"), (2.4, "0")] {
            let built = try XCTUnwrap(source.action(SliderModel.set, context: [:], value: asked))
            XCTAssertEqual(built.process, .shell(line: #"echo "$DM_INPUT_VALUE" > /tmp/volume"#, environment: ["DM_INPUT_VALUE": sent]))
        }
        XCTAssertThrowsError(try source.action(SliderModel.set, context: [:], value: .nan))
        XCTAssertThrowsError(try source.action(SliderModel.set, context: [:], value: nil), "set runs only with a value")
    }

    func testOnlyASlidersSetCommandTakesAValue() throws {
        let toggle = try resolved("""
            source: {kind: command, run: cat, args: [/tmp/lamp], every: 10s}
            view: {kind: toggle, turn_on: {run: lamp, args: ["on"]}, turn_off: {run: lamp, args: ["off"]}}
            """)
        let built = try XCTUnwrap(toggle.action(ToggleModel.turnOn, context: [:], value: 9))
        XCTAssertEqual(built.process, .argv(["lamp", "on"]))
    }

    func testTheBuilderRefusesAValueWithANulByte() {
        let command = CommandSource(
            run: "volume", script: nil, args: [], shell: false, target: .local, every: .manual, timeout: 30, mode: .poll,
            keep: 200, parse: .text)
        XCTAssertThrowsError(try ArgvBuilder.command(command, package: nil, packagePath: nil, value: "4\u{0}0"))
        XCTAssertEqual(try ArgvBuilder.command(command, package: nil, packagePath: nil, value: "; rm -rf /"), .argv(["volume", "; rm -rf /"]),
                       "whatever the word is, it stays one word")
    }

    // MARK: approval

    func testOneApprovalCoversTheStateTheSetCommandAndTheRange() throws {
        let approved = try hash(shell)
        XCTAssertNotEqual(approved, try hash(shell.replacingOccurrences(of: "max: 100", with: "max: 1000")), "a wider range")
        XCTAssertNotEqual(approved, try hash(shell.replacingOccurrences(of: "min: 0", with: "min: -50")))
        XCTAssertNotEqual(approved, try hash(shell.replacingOccurrences(of: "step: 5", with: "step: 1")))
        XCTAssertNotEqual(approved, try hash(shell.replacingOccurrences(of: "> /tmp/volume'", with: "> /tmp/other'")), "the set command")
        XCTAssertNotEqual(approved, try hash(shell.replacingOccurrences(of: "cat /tmp/volume", with: "cat /tmp/other")), "the state command")
        XCTAssertEqual(approved, try hash(shell.replacingOccurrences(of: "unit: \"%\"", with: "unit: dB\n  icon: speaker\n  label: Loud")))
        XCTAssertEqual(approved, try hash(shell.replacingOccurrences(of: "every: 10s", with: "every: 30s")))
    }

    func testTheValueIsNotPartOfTheApproval() throws {
        let source = try resolved(shell)
        var approvals = WidgetApprovals()
        approvals.record(.allowed, hash: try hash(shell), summary: "", at: Date(timeIntervalSince1970: 0))
        for value in [0.0, 35, 100] {
            XCTAssertNil(try SourceApprovalGate.blocked(SourceRunRequest(
                instanceID: "tile", source: source, approvals: approvals, action: SliderModel.set, value: value)))
        }
        XCTAssertNotNil(try SourceApprovalGate.blocked(SourceRunRequest(
            instanceID: "tile", source: source, action: SliderModel.set, value: 35)), "nothing runs before Allow")
    }

    func testTheDefaultRangeHashesLikeTheSameRangeWritten() throws {
        XCTAssertEqual(try hash(program), try hash(program.replacingOccurrences(of: "kind: slider,", with: "kind: slider, min: 0, max: 100, step: 1,")))
    }

    func testTheCardNamesTheRangeAndHowTheValueArrives() throws {
        let card = ApprovalPrompt(try resolved(shell), context: [:])
        XCTAssertEqual(
            card.what,
            "State: cat /tmp/volume\nSet: echo \"$DM_INPUT_VALUE\" > /tmp/volume (with DM_INPUT_VALUE set to a number from 0 to 100 in steps of 5)")
        XCTAssertEqual(card.howOften, "the state every 10s, set when you let go of the slider")
        XCTAssertEqual(
            ApprovalPrompt(try resolved(program), context: [:]).what,
            "State: volume get\nSet: volume set (then a number from 0 to 100 in steps of 1 as the last argument)")
    }
}
