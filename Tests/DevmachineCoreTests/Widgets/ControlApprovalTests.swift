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
}
