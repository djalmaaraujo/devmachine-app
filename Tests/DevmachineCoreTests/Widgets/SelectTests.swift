import XCTest
@testable import DevmachineCore

/// A select's options, which one the state names, and what its approval
/// covers, read from a board the way the app reads it.
final class SelectTests: XCTestCase {
    private func resolved(_ entry: String, file: StaticString = #filePath, line: UInt = #line) throws -> ResolvedSource {
        let text = """
            format: 1
            surface: home
            widgets:
              - id: tile
                title: Fan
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

    private let fan = """
        source: {kind: command, run: fan, args: [speed], every: 10s}
        view:
          kind: select
          options:
            - {label: "Off", value: 0, run: fan, args: ["0"]}
            - {label: Low, value: 1, run: fan, args: ["1"]}
            - {label: High, value: 2, run: fan, args: ["2"]}
        """

    private let words = """
        source: {kind: command, run: cat /tmp/mode, shell: true, every: 10s}
        view:
          kind: select
          options:
            - {label: Quiet, run: echo quiet > /tmp/mode, shell: true}
            - {label: Balanced, run: echo balanced > /tmp/mode, shell: true}
        """

    // MARK: which option is the current one

    func testTheStateNamesAnOptionByItsValue() throws {
        let view = try resolved(fan).view
        XCTAssertEqual(try SelectModel.current(output: .text("1\n"), view: view), 1)
        XCTAssertEqual(try SelectModel.current(output: .number(2), view: view), 2)
        XCTAssertEqual(try SelectModel.current(output: .text("2.0"), view: view), 2, "a number matches as a number")
        XCTAssertEqual(try SelectModel.current(output: .text("0"), view: view), 0)
    }

    func testWithNoValueTheLabelIsComparedWithoutCase() throws {
        let view = try resolved(words).view
        XCTAssertEqual(try SelectModel.current(output: .text("  BALANCED "), view: view), 1)
        XCTAssertEqual(try SelectModel.current(output: .text("quiet"), view: view), 0)
    }

    func testAStateNoOptionReadsAsMarksNothing() throws {
        let view = try resolved(fan).view
        XCTAssertNil(try SelectModel.current(output: .text("7"), view: view))
        XCTAssertNil(try SelectModel.current(output: .text(""), view: view))
        XCTAssertNil(try SelectModel.current(output: .text("low-ish"), view: view))
        XCTAssertNil(try SelectModel.current(output: .text("Low"), view: view), "this option reads 1, so its label is not its state")
        XCTAssertNil(try SelectModel.current(output: .number(1.5), view: view))
    }

    func testAJSONStateIsPickedWithValue() throws {
        var view = try resolved(fan).view
        view.value = "{{json.speed}}"
        XCTAssertEqual(try SelectModel.current(output: .json(.object(["speed": .int(2)])), view: view), 2)
        XCTAssertNil(try SelectModel.current(output: .json(.object(["speed": .list([])])), view: view))
        XCTAssertThrowsError(try SelectModel.current(output: .json(.object([:])), view: view))
    }

    // MARK: reading

    func testASelectReadsItsOptionsInOrder() throws {
        let view = try resolved(fan).view
        XCTAssertEqual(view.options.map(\.label), ["Off", "Low", "High"])
        XCTAssertEqual(view.options.map(\.value), ["0", "1", "2"])
        XCTAssertEqual(view.actions.map(\.key), ["0", "1", "2"])
        XCTAssertEqual(view.action("1")?.command.args, ["1"])
        XCTAssertTrue(ControlViews.isControl(view.kind))
    }

    func testEachOptionRuleSaysItsOwnProblem() {
        let one = """
            source: {kind: command, run: fan, args: [speed], every: 10s}
            view: {kind: select, options: [{label: Only, run: fan}]}
            """
        XCTAssertEqual(
            problem(one), "widget \"tile\": view.options has 1 option, and a select needs at least 2: one option is a button")
        XCTAssertEqual(
            problem(one.replacingOccurrences(of: ", options: [{label: Only, run: fan}]", with: ""))?.hasPrefix(
                "widget \"tile\": a select view needs view.options: a list such as"), true)
        let many = (0..<13).map { "{label: L\($0), run: fan}" }.joined(separator: ", ")
        XCTAssertEqual(
            problem(one.replacingOccurrences(of: "[{label: Only, run: fan}]", with: "[\(many)]")),
            "widget \"tile\": view.options has 13 options, and a select holds at most 12")
        XCTAssertEqual(
            problem(fan.replacingOccurrences(of: "label: Low, ", with: "")),
            "widget \"tile\": view.options[1] needs label: the words of the option")
        XCTAssertEqual(
            problem(fan.replacingOccurrences(of: "value: 1,", with: "value: 0,")),
            "widget \"tile\": view.options[1] reads the same state as view.options[0] (\"0\"): give one of them its own value")
        XCTAssertEqual(
            problem(fan.replacingOccurrences(of: "value: 1,", with: "value: [1],")),
            "widget \"tile\": view.options[1].value must be text or a number: what the state reads while this option is the current one")
        XCTAssertEqual(
            problem(fan.replacingOccurrences(of: "label: Low,", with: "label: Low, hold: true,")),
            "widget \"tile\": view.options[1].hold is not a field of an option: it takes args, label, run, shell, target, timeout, value")
        XCTAssertEqual(
            problem(fan.replacingOccurrences(of: #"run: fan, args: ["1"]"#, with: #"args: ["1"]"#)),
            "widget \"tile\": view.options[1] needs run: the program or shell line it runs")
        XCTAssertEqual(
            problem(words.replacingOccurrences(of: "label: Balanced", with: "label: QUIET")),
            "widget \"tile\": view.options[1] reads the same state as view.options[0] (\"quiet\"): give one of them its own value")
    }

    // MARK: layout

    func testOptionsSitSideBySideWhileEachCanBeTouchedAndRead() {
        XCTAssertEqual(SelectLayout.of(labels: ["Off", "Low", "High"], width: 160, height: 80).style, .segments)
        XCTAssertEqual(SelectLayout.of(labels: ["Off", "Low", "High"], width: 160, height: 80).padding, 8)
        XCTAssertEqual(SelectLayout.of(labels: ["Off", "Low", "Mid", "High"], width: 160, height: 80).style, .menu, "four do not get 44 pt each")
        XCTAssertEqual(SelectLayout.of(labels: ["Quiet", "Balanced", "Performance"], width: 320, height: 160).style, .segments)
        XCTAssertEqual(SelectLayout.of(labels: ["Quiet", "Balanced", "As fast as it can go"], width: 320, height: 160).style, .menu)
        XCTAssertEqual(SelectLayout.of(labels: (0..<12).map { "Preset \($0)" }, width: 1200, height: 160).style, .segments)
        XCTAssertEqual(SelectLayout.of(labels: (0..<12).map { "Preset \($0)" }, width: 640, height: 160).style, .menu)
        XCTAssertEqual(SelectLayout.of(labels: [], width: 0, height: 0).style, .menu)
    }

    // MARK: approval

    func testOneApprovalCoversTheStateAndEveryOptionWithItsLabel() throws {
        let approved = try hash(fan)
        XCTAssertNotEqual(approved, try hash(fan.replacingOccurrences(of: #"args: ["2"]"#, with: #"args: ["9"]"#)), "one option's command")
        XCTAssertNotEqual(approved, try hash(fan.replacingOccurrences(of: "label: High", with: "label: Low speed")), "a label names its command")
        XCTAssertNotEqual(approved, try hash(fan.replacingOccurrences(of: "args: [speed]", with: "args: [rpm]")), "the state command")
        let swapped = fan.replacingOccurrences(of: #"label: Low, value: 1, run: fan, args: ["1"]"#, with: "PLACEHOLDER")
            .replacingOccurrences(of: #"label: High, value: 2, run: fan, args: ["2"]"#, with: #"label: Low, value: 1, run: fan, args: ["1"]"#)
            .replacingOccurrences(of: "PLACEHOLDER", with: #"label: High, value: 2, run: fan, args: ["2"]"#)
        XCTAssertNotEqual(approved, try hash(swapped), "the order is part of it")
    }

    func testWhatAnOptionReadsAndHowTheSelectLooksNeverAskAgain() throws {
        let approved = try hash(fan)
        XCTAssertEqual(approved, try hash(fan.replacingOccurrences(of: "value: 2,", with: "value: fast,")))
        XCTAssertEqual(approved, try hash(fan.replacingOccurrences(of: "kind: select", with: "kind: select\n  icon: fan\n  label: Ceiling fan")))
        XCTAssertEqual(approved, try hash(fan.replacingOccurrences(of: "every: 10s", with: "every: 1m")))
    }

    func testAnOptionIsBlockedUntilTheWholeWidgetIsAllowed() throws {
        let source = try resolved(fan)
        XCTAssertNotNil(try SourceApprovalGate.blocked(SourceRunRequest(instanceID: "tile", source: source, action: "1")))
        var approvals = WidgetApprovals()
        approvals.record(.allowed, hash: try hash(fan), summary: "", at: Date(timeIntervalSince1970: 0))
        XCTAssertNil(try SourceApprovalGate.blocked(
            SourceRunRequest(instanceID: "tile", source: source, approvals: approvals, action: "1")))
        XCTAssertEqual(try source.action("2", context: [:])?.process, .argv(["fan", "2"]))
        XCTAssertNil(try source.action("3", context: [:]))
    }

    func testTheCardListsEveryOptionByItsLabel() throws {
        let card = ApprovalPrompt(try resolved(fan), context: [:])
        XCTAssertEqual(card.what, "State: fan speed\nOff: fan 0\nLow: fan 1\nHigh: fan 2")
        XCTAssertEqual(card.howOften, "the state every 10s, an option when you choose it")
    }
}
