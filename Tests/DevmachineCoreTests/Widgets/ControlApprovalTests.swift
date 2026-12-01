import XCTest
@testable import DevmachineCore

/// What a control widget's approval covers, read from a board the way the
/// app reads it: a board edit that changes what a press runs asks again.
final class ControlApprovalTests: XCTestCase {
    private func resolved(_ entry: String, file: StaticString = #filePath, line: UInt = #line) throws -> ResolvedSource {
        let text = """
            format: 1
            surface: home
            widgets:
              - id: tile
                title: Tile
            \(entry.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n"))
                frame: {x: 24, y: 24, w: 160, h: 160}
                size: small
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

    private let button = """
        source: {kind: command, run: say, args: [hello], every: manual}
        view: {kind: button, icon: bolt.fill, label: Say}
        """

    func testAButtonWaitsForApprovalLikeAnyCommandWrittenInABoard() throws {
        XCTAssertTrue(try resolved(button).needsApproval)
    }

    func testAButtonsApprovalIsItsCommandSoItsLooksNeverAskAgain() throws {
        let plain = try hash("""
            source: {kind: command, run: say, args: [hello], every: manual}
            view: {kind: text}
            """)
        XCTAssertEqual(try hash(button), plain)
        XCTAssertEqual(try hash(button.replacingOccurrences(of: "bolt.fill", with: "trash")), plain)
        XCTAssertEqual(try hash(button.replacingOccurrences(of: "label: Say", with: "label: Shout")), plain)
    }

    func testAChangedButtonCommandAsksAgain() throws {
        XCTAssertNotEqual(try hash(button), try hash(button.replacingOccurrences(of: "[hello]", with: "[goodbye]")))
        XCTAssertNotEqual(try hash(button), try hash(button.replacingOccurrences(of: "run: say", with: "run: rm")))
    }

    func testDroppingTheHoldFromAnApprovedButtonAsksAgain() throws {
        let held = button.replacingOccurrences(of: "label: Say", with: "label: Say, hold: true")
        XCTAssertTrue(try resolved(held).view.hold)
        XCTAssertNotEqual(try hash(held), try hash(button))
        XCTAssertEqual(try hash(button.replacingOccurrences(of: "label: Say", with: "label: Say, hold: false")), try hash(button))
        XCTAssertEqual(
            ApprovalSubject.canonicalJSON(
                try resolved(held).source, view: try ApprovalSubject.viewSubject(resolved(held).view, values: .none)),
            #"{"args":["hello"],"hold":true,"kind":"command","run":"say","shell":false,"target":"local"}"#)
    }

    func testTheCardSaysHowAButtonIsPressed() throws {
        XCTAssertEqual(ApprovalPrompt(try resolved(button), context: [:]).summary, "say hello on this Mac, when you press its tile")
        let held = button.replacingOccurrences(of: "label: Say", with: "label: Say, hold: true")
        XCTAssertEqual(
            ApprovalPrompt(try resolved(held), context: [:]).howOften, "when you hold its tile for a second")
    }

    private let toggle = """
        source: {kind: command, run: cat, args: [/tmp/lamp], every: 10s}
        view:
          kind: toggle
          is_on: '== "on"'
          turn_on: {run: lamp, args: ["on"]}
          turn_off: {run: lamp, args: ["off"]}
        """

    func testAToggleApprovalCoversItsStateItsOnAndItsOff() throws {
        let source = try resolved(toggle)
        XCTAssertEqual(
            ApprovalSubject.canonicalJSON(source.source, view: try ApprovalSubject.viewSubject(source.view, values: .none)),
            #"{"actions":{"turn_off":{"args":["off"],"run":"lamp","shell":false,"target":"local"},"#
                + #""turn_on":{"args":["on"],"run":"lamp","shell":false,"target":"local"}},"#
                + #""args":["/tmp/lamp"],"kind":"command","run":"cat","shell":false,"target":"local"}"#)
    }

    func testABoardEditToAnyOfAToggleCommandsAsksAgain() throws {
        let approved = try hash(toggle)
        let edits = [
            ("args: [/tmp/lamp]", "args: [/tmp/other]"),
            ("turn_on: {run: lamp, args: [\"on\"]}", "turn_on: {run: lamp, args: [\"on\", --bright]}"),
            ("turn_on: {run: lamp,", "turn_on: {run: rm,"),
            ("turn_off: {run: lamp, args: [\"off\"]}", "turn_off: {run: lamp, args: [\"off\", --forever]}"),
            ("turn_off: {run: lamp, args: [\"off\"]}", "turn_off: {run: \"lamp off; rm -rf ~\", shell: true}"),
            ("turn_off: {run: lamp,", "turn_off: {target: {machine: main}, run: lamp,"),
        ]
        for (old, new) in edits {
            XCTAssertTrue(toggle.contains(old), old)
            XCTAssertNotEqual(try hash(toggle.replacingOccurrences(of: old, with: new)), approved, new)
        }
    }

    func testSwappingOnAndOffAsksAgain() throws {
        let swapped = toggle
            .replacingOccurrences(of: "turn_on:", with: "turn_x:")
            .replacingOccurrences(of: "turn_off:", with: "turn_on:")
            .replacingOccurrences(of: "turn_x:", with: "turn_off:")
        XCTAssertNotEqual(try hash(swapped), try hash(toggle))
    }

    func testAToggleLooksAndScheduleNeverAskAgain() throws {
        let approved = try hash(toggle)
        XCTAssertEqual(try hash(toggle.replacingOccurrences(of: "every: 10s", with: "every: 60s")), approved)
        XCTAssertEqual(try hash(toggle.replacingOccurrences(of: "kind: toggle", with: "kind: toggle\n  icon: lightbulb\n  label: Lamp")), approved)
        XCTAssertEqual(try hash(toggle.replacingOccurrences(of: "is_on: '== \"on\"'", with: "is_on: '== \"lit\"'")), approved)
    }

    func testAToggleOverAnAddressStillWaitsBecauseItsPressesRunCommands() throws {
        let overURL = toggle.replacingOccurrences(
            of: "source: {kind: command, run: cat, args: [/tmp/lamp], every: 10s}",
            with: "source: {kind: url, url: \"https://example.com/lamp\", every: 10s, parse: text}")
        let source = try resolved(overURL)
        XCTAssertTrue(source.needsApproval)
        let approved = try hash(overURL)
        XCTAssertNotEqual(try hash(overURL.replacingOccurrences(of: "args: [\"off\"]", with: "args: [\"off\", now]")), approved)
        XCTAssertNil(ApprovalSubject.hash(source.source), "an address alone never asked")
    }

    func testAShellPressHashesTheContextItReads() throws {
        let board = """
            format: 1
            surface: sidebar
            widgets:
              - id: tile
                title: Tile
                source: {kind: command, run: cat, args: [/tmp/lamp], every: 10s}
                view:
                  kind: toggle
                  turn_on: {run: 'lamp on "$DM_CONTEXT_SELECTED"', shell: true}
                  turn_off: {run: lamp, args: ["off", "{{context.selected}}"]}

            """
        let entry = try BoardCodec.decodeStack(board).entries[0]
        guard case let .ready(widget) = StackResolution.resolve(entry, on: StackBoard(surface: "sidebar", entries: [entry]), catalog: nil),
              let source = widget.source
        else { return XCTFail("the entry did not resolve") }
        XCTAssertTrue(source.reads(contextKey: "selected"))
        XCTAssertNotEqual(
            try ApprovalSubject.hash(for: source, context: ["selected": "acme"]),
            try ApprovalSubject.hash(for: source, context: ["selected": "beta"]))
        let json = ApprovalSubject.canonicalJSON(
            source.source,
            view: try ApprovalSubject.viewSubject(source.view, values: source.values(context: ["selected": "acme"])))
        XCTAssertTrue(json?.contains(#""env":{"DM_CONTEXT_SELECTED":"acme"}"#) ?? false, json ?? "")
        XCTAssertTrue(json?.contains(#""args":["off","acme"]"#) ?? false, json ?? "")
    }

    func testTheCardListsEveryCommandTheApprovalCovers() throws {
        let prompt = ApprovalPrompt(try resolved(toggle), context: [:])
        XCTAssertEqual(prompt.what, "State: cat /tmp/lamp\nOn: lamp on\nOff: lamp off")
        XCTAssertEqual(prompt.place, "on this Mac")
        XCTAssertEqual(prompt.howOften, "the state every 10s, on and off when you press its tile")
        let split = toggle.replacingOccurrences(of: "turn_off: {run: lamp,", with: "turn_off: {target: {machine: main}, run: lamp,")
        let mixed = ApprovalPrompt(try resolved(split), context: [:])
        XCTAssertEqual(mixed.what, "State: cat /tmp/lamp (on this Mac)\nOn: lamp on (on this Mac)\nOff: lamp off (on machine main)")
        XCTAssertEqual(mixed.place, "where each line says")
    }

    func testAPressIsBlockedUntilTheWholeWidgetIsAllowed() throws {
        let source = try resolved(toggle)
        let waiting = SourceRunRequest(instanceID: "tile", source: source, action: ToggleModel.turnOn)
        let approved = try hash(toggle)
        XCTAssertEqual(try SourceApprovalGate.blocked(waiting), .waiting(hash: approved))
        var approvals = WidgetApprovals()
        approvals.record(.allowed, hash: approved, summary: "", at: Date(timeIntervalSince1970: 0))
        XCTAssertNil(try SourceApprovalGate.blocked(
            SourceRunRequest(instanceID: "tile", source: source, approvals: approvals, action: ToggleModel.turnOn)))
        let edited = try resolved(toggle.replacingOccurrences(of: "args: [\"off\"]", with: "args: [\"off\", now]"))
        XCTAssertNotNil(
            try SourceApprovalGate.blocked(
                SourceRunRequest(instanceID: "tile", source: edited, approvals: approvals, action: ToggleModel.turnOn)),
            "the press of an untouched command is blocked too: the approval was for the widget as it was")
    }
}
