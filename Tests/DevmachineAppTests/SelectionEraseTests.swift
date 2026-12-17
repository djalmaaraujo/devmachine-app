import XCTest
import AppKit
import SwiftTerm
@testable import DevmachineApp

/// Delete with text selected on the cursor's line erases it; a selection
/// anywhere else leaves the key to the program.
@MainActor
final class SelectionEraseTests: XCTestCase {
    private let left: [UInt8] = Array("\u{1b}[D".utf8)

    private func pane(_ text: String) -> SelectingTerminalView {
        let view = SelectingTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        view.feed(text: text)
        return view
    }

    private func select(_ view: SelectingTerminalView, row: Int, from: Int, to: Int) throws {
        let selection = try XCTUnwrap(TerminalSelectionReader.selection(behind: view))
        selection.setSelection(start: Position(col: from, row: row), end: Position(col: to, row: row))
    }

    func testDeleteErasesTheWordSelectedOnThePrompt() throws {
        let view = pane("done\r\n$ hello brave world")
        try select(view, row: 1, from: 8, to: 13)
        XCTAssertEqual(view.getSelection(), "brave")

        XCTAssertEqual(
            view.selectionEraseBytes(),
            Array((0..<6).map { _ in left }.joined()) + Array(repeating: 0x7F, count: 5))
        XCTAssertTrue(view.eraseSelectionOnCursorLine())
        XCTAssertFalse(view.selectionActive)
    }

    func testASelectionInTheOutputAboveIsLeftToTheProgram() throws {
        let view = pane("done\r\n$ hello")
        try select(view, row: 0, from: 0, to: 4)

        XCTAssertNil(view.selectionEraseBytes())
        XCTAssertFalse(view.eraseSelectionOnCursorLine())
        XCTAssertTrue(view.selectionActive)
    }

    func testASelectionOverTwoLinesIsLeftToTheProgram() throws {
        let view = pane("done\r\n$ hello")
        let selection = try XCTUnwrap(TerminalSelectionReader.selection(behind: view))
        selection.setSelection(start: Position(col: 2, row: 0), end: Position(col: 4, row: 1))

        XCTAssertNil(view.selectionEraseBytes())
        XCTAssertFalse(view.eraseSelectionOnCursorLine())
    }

    func testNothingSelectedLeavesTheKeyToTheProgram() {
        let view = pane("$ hello")
        XCTAssertNil(view.selectionEraseBytes())
        XCTAssertFalse(view.eraseSelectionOnCursorLine())
    }

    /// A wide character is two cells but one arrow and one Backspace.
    func testAWideCharacterCountsOnce() throws {
        let view = pane("$ 日本語")
        try select(view, row: 0, from: 4, to: 6)
        XCTAssertEqual(view.getSelection(), "本")

        XCTAssertEqual(view.selectionEraseBytes(), left + [0x7F])
    }

    /// The pinned SwiftTerm has no public way to a view's selection or to the
    /// first row of its screen; both are read by reflection. A bump that
    /// renames them makes this fail, not Delete in the running app.
    func testTheSelectionAndTheScreenRowAreFound() throws {
        let view = pane("$ hello")
        XCTAssertNotNil(TerminalSelectionReader.selection(behind: view))
        let terminal = try XCTUnwrap(TerminalLineTrim.terminal(behind: view))
        XCTAssertEqual(TerminalSelectionReader.yBase(of: terminal.buffer), 0)
    }

    /// Cells nobody wrote are not text: a drag from a word into the blank
    /// space after the prompt erases the word and nothing before it.
    func testADragPastTheTextErasesOnlyTheSelectedWord() throws {
        let view = pane("$ git status")
        try select(view, row: 0, from: 6, to: 20)

        XCTAssertEqual(view.selectionEraseBytes(), Array(repeating: 0x7F, count: 6))
    }

    func testASelectionAfterTheCursorIsLeftToTheProgram() throws {
        let view = pane("$ hello world\u{1b}[8D")
        try select(view, row: 0, from: 8, to: 13)

        XCTAssertNil(view.selectionEraseBytes())
    }

    func testASelectionThroughTheLastColumnErasesItsLastCharacter() throws {
        let view = pane("$ ")
        let terminal = try XCTUnwrap(TerminalLineTrim.terminal(behind: view))
        let cols = terminal.cols
        view.feed(text: String(repeating: "a", count: cols - 3) + "b")
        // A selection ending on the last column is drawn through that
        // column ("ab" highlighted), though `getSelection` stops before it.
        try select(view, row: 0, from: cols - 2, to: cols - 1)

        XCTAssertEqual(view.selectionEraseBytes(), [0x7F, 0x7F])
    }
}
