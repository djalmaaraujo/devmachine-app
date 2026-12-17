import XCTest
@testable import DevmachineCore

final class TerminalSelectionEraseTests: XCTestCase {
    private let left: [UInt8] = Array("\u{1b}[D".utf8)

    private func repeated(_ bytes: [UInt8], _ count: Int) -> [UInt8] {
        Array((0..<count).map { _ in bytes }.joined())
    }

    func testTheCursorGoesToTheSelectionsEndThenBackspacesOverIt() {
        let bytes = TerminalSelectionErase.bytes(selection: (6, 11), cursor: 17, applicationCursor: false)
        XCTAssertEqual(bytes, repeated(left, 6) + Array(repeating: 0x7F, count: 5))
    }

    func testASelectionEndingAtTheCursorNeedsNoArrow() {
        let bytes = TerminalSelectionErase.bytes(selection: (6, 12), cursor: 12, applicationCursor: false)
        XCTAssertEqual(bytes, Array(repeating: 0x7F, count: 6))
    }

    func testEitherOrderIsTheSameRange() {
        XCTAssertEqual(
            TerminalSelectionErase.bytes(selection: (11, 6), cursor: 17, applicationCursor: false),
            TerminalSelectionErase.bytes(selection: (6, 11), cursor: 17, applicationCursor: false))
    }

    /// Past the cursor nothing is erased: there is no telling the input from
    /// a right prompt or a suggestion, and a Backspace too many would eat what
    /// sits before the selection.
    func testOnlyThePartBeforeTheCursorIsErased() {
        let bytes = TerminalSelectionErase.bytes(selection: (6, 20), cursor: 12, applicationCursor: false)
        XCTAssertEqual(bytes, Array(repeating: 0x7F, count: 6))
    }

    func testNoRightArrowIsEverSent() {
        let bytes = TerminalSelectionErase.bytes(selection: (2, 9), cursor: 5, applicationCursor: false) ?? []
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("\u{1b}[C"))
    }

    func testApplicationCursorModeUsesItsOwnArrows() {
        let bytes = TerminalSelectionErase.bytes(selection: (0, 1), cursor: 3, applicationCursor: true)
        XCTAssertEqual(bytes, repeated(Array("\u{1b}OD".utf8), 2) + [0x7F])
    }

    func testNothingBeforeTheCursorErasesNothing() {
        XCTAssertNil(TerminalSelectionErase.bytes(selection: (3, 3), cursor: 5, applicationCursor: false))
        XCTAssertNil(TerminalSelectionErase.bytes(selection: (5, 9), cursor: 5, applicationCursor: false))
        XCTAssertNil(TerminalSelectionErase.bytes(selection: (8, 9), cursor: 5, applicationCursor: false))
    }
}
