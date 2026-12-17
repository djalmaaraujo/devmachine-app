import XCTest
@testable import DevmachineCore

final class TerminalSelectionEraseTests: XCTestCase {
    private let left: [UInt8] = Array("\u{1b}[D".utf8)
    private let right: [UInt8] = Array("\u{1b}[C".utf8)

    private func repeated(_ bytes: [UInt8], _ count: Int) -> [UInt8] {
        Array((0..<count).map { _ in bytes }.joined())
    }

    func testTheCursorGoesToTheSelectionsEndThenBackspacesOverIt() {
        let bytes = TerminalSelectionErase.bytes(
            selection: (6, 11), cursor: 17, lineEnd: 17, applicationCursor: false)
        XCTAssertEqual(bytes, repeated(left, 6) + Array(repeating: 0x7F, count: 5))
    }

    func testASelectionPastTheCursorMovesRight() {
        let bytes = TerminalSelectionErase.bytes(
            selection: (4, 8), cursor: 2, lineEnd: 10, applicationCursor: false)
        XCTAssertEqual(bytes, repeated(right, 6) + Array(repeating: 0x7F, count: 4))
    }

    func testEitherOrderIsTheSameRange() {
        XCTAssertEqual(
            TerminalSelectionErase.bytes(selection: (11, 6), cursor: 17, lineEnd: 17, applicationCursor: false),
            TerminalSelectionErase.bytes(selection: (6, 11), cursor: 17, lineEnd: 17, applicationCursor: false))
    }

    /// Past the text the arrows stop, and every extra Backspace would erase a
    /// character before the selection.
    func testASelectionPastTheTextStopsAtTheText() {
        let bytes = TerminalSelectionErase.bytes(
            selection: (4, 9), cursor: 5, lineEnd: 5, applicationCursor: false)
        XCTAssertEqual(bytes, [0x7F])
    }

    func testApplicationCursorModeUsesItsOwnArrows() {
        let bytes = TerminalSelectionErase.bytes(
            selection: (0, 1), cursor: 3, lineEnd: 3, applicationCursor: true)
        XCTAssertEqual(bytes, repeated(Array("\u{1b}OD".utf8), 2) + [0x7F])
    }

    func testAnEmptySelectionErasesNothing() {
        XCTAssertNil(TerminalSelectionErase.bytes(selection: (3, 3), cursor: 5, lineEnd: 5, applicationCursor: false))
        XCTAssertNil(TerminalSelectionErase.bytes(selection: (8, 9), cursor: 5, lineEnd: 5, applicationCursor: false))
    }
}
