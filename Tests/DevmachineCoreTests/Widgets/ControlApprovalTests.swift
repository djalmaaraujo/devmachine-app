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

    private let grid = """
        source: {kind: none}
        view:
          kind: buttons
          buttons:
            - {label: Hello, icon: hand.wave, run: say, args: [hello]}
            - {label: Calculator, run: open, args: [-a, Calculator]}
            - {label: Empty trash, run: "rm -rf ~/.Trash/*", shell: true, hold: true}
        """

    func testAGridWaitsEvenThoughItsSourceReadsNothing() throws {
        let source = try resolved(grid)
        XCTAssertEqual(source.source, .none)
        XCTAssertTrue(source.needsApproval)
        XCTAssertNil(ApprovalSubject.hash(source.source), "nothing to approve without the buttons")
    }

    func testAGridApprovalCoversEveryButtonWithItsLabelAndHold() throws {
        let source = try resolved(grid)
        XCTAssertEqual(
            ApprovalSubject.canonicalJSON(source.source, view: try ApprovalSubject.viewSubject(source.view, values: .none)),
            #"{"actions":{"0":{"args":["hello"],"label":"Hello","run":"say","shell":false,"target":"local"},"#
                + #""1":{"args":["-a","Calculator"],"label":"Calculator","run":"open","shell":false,"target":"local"},"#
                + #""2":{"args":[],"hold":true,"label":"Empty trash","run":"rm -rf ~/.Trash/*","shell":true,"target":"local"}},"#
                + #""kind":"none"}"#)
    }

    func testABoardEditToAnyButtonAsksAgain() throws {
        let approved = try hash(grid)
        let edits = [
            ("args: [hello]", "args: [goodbye]"),
            ("run: open, args: [-a, Calculator]", "run: open, args: [-a, Terminal]"),
            ("run: open,", "run: osascript,"),
            ("rm -rf ~/.Trash/*", "rm -rf ~"),
            ("shell: true, hold: true", "shell: true"),
            ("label: Calculator", "label: Hello again"),
            ("    - {label: Calculator, run: open, args: [-a, Calculator]}\n", ""),
            ("{label: Calculator, run:", "{label: Calculator, target: {workspace: acme}, run:"),
        ]
        for (old, new) in edits {
            XCTAssertTrue(grid.contains(old), old)
            XCTAssertNotEqual(try hash(grid.replacingOccurrences(of: old, with: new)), approved, new)
        }
        let added = grid + "\n    - {label: One more, run: date}"
        XCTAssertNotEqual(try hash(added), approved)
    }

    func testSwappingTwoButtonsLabelsAsksAgain() throws {
        let swapped = grid
            .replacingOccurrences(of: "label: Hello,", with: "label: X,")
            .replacingOccurrences(of: "label: Empty trash,", with: "label: Hello,")
            .replacingOccurrences(of: "label: X,", with: "label: Empty trash,")
        XCTAssertNotEqual(try hash(swapped), try hash(grid), "the words on a button are part of what was approved")
    }

    func testAGridIconsAndColumnsNeverAskAgain() throws {
        let approved = try hash(grid)
        XCTAssertEqual(try hash(grid.replacingOccurrences(of: "icon: hand.wave", with: "icon: star")), approved)
        XCTAssertEqual(try hash(grid.replacingOccurrences(of: "kind: buttons", with: "kind: buttons\n  columns: 3")), approved)
    }

    func testTheCardListsEveryButton() throws {
        let prompt = ApprovalPrompt(try resolved(grid), context: [:])
        XCTAssertEqual(prompt.what, "Hello: say hello\nCalculator: open -a Calculator\nEmpty trash: rm -rf ~/.Trash/*")
        XCTAssertEqual(prompt.summary, prompt.what + " on this Mac, each when you press its button")
    }

    func testAPressOfOneButtonIsBlockedAfterAnotherButtonChanged() throws {
        let approved = try hash(grid)
        var approvals = WidgetApprovals()
        approvals.record(.allowed, hash: approved, summary: "", at: Date(timeIntervalSince1970: 0))
        XCTAssertNil(try SourceApprovalGate.blocked(
            SourceRunRequest(instanceID: "tile", source: try resolved(grid), approvals: approvals, action: "0")))
        let edited = try resolved(grid.replacingOccurrences(of: "rm -rf ~/.Trash/*", with: "rm -rf ~"))
        XCTAssertNotNil(try SourceApprovalGate.blocked(
            SourceRunRequest(instanceID: "tile", source: edited, approvals: approvals, action: "0")))
    }

    func testALauncherNeverAsksBecauseItRunsNothing() throws {
        for view in [
            "view: {kind: launcher, url: \"https://example.com\"}",
            "view: {kind: launcher, workspace: acme, session: main}",
            "view: {kind: launcher, workspace: acme}",
        ] {
            let source = try resolved("source: {kind: none}\n" + view)
            XCTAssertFalse(source.needsApproval, view)
            XCTAssertNil(try ApprovalSubject.hash(for: source, context: [:]), view)
            XCTAssertNil(try SourceApprovalGate.blocked(SourceRunRequest(instanceID: "tile", source: source)), view)
        }
    }

    func testAControlThatRunsOnlyWhenPressedTakesNoEveryOverride() throws {
        let pad = try resolved(grid)
        let widget = CatalogWidget.inline(id: "tile", title: "Tile", sizes: [], fits: [], viewKind: "buttons")
        let resolvedGrid = ResolvedWidget(
            widget: widget, provider: "", viewKind: "buttons", arguments: [:], every: 0,
            minimum: CanvasSize(w: 160, h: 80), source: pad)
        XCTAssertEqual(
            EntryOverrideRules.everyProblem(id: "tile", type: "acme/pad", every: "60s", resolved: resolvedGrid),
            "tile: it reads nothing and runs only when pressed, so it takes no every")
        let resolvedButton = ResolvedWidget(
            widget: widget, provider: "", viewKind: "button", arguments: [:], every: 0,
            minimum: CanvasSize(w: 160, h: 80), source: try resolved(button))
        XCTAssertEqual(
            EntryOverrideRules.everyProblem(id: "tile", type: "acme/say", every: "60s", resolved: resolvedButton),
            "tile: a button runs its command when it is pressed, so it takes no every")
    }
}
