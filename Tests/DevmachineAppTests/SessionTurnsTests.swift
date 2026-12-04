import XCTest
@testable import DevmachineApp

final class SessionTurnsTests: XCTestCase {
    func testATurnThatEndsAwayFromTheOpenSessionIsMarked() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: false)
        XCTAssertTrue(turns.ended.isEmpty)
        turns.observe("a/s", busy: false, selected: false)
        XCTAssertEqual(turns.ended, ["a/s"])
    }

    func testATurnThatEndsInTheOpenSessionIsNot() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: true)
        turns.observe("a/s", busy: false, selected: true)
        XCTAssertTrue(turns.ended.isEmpty)
    }

    func testASessionFirstSeenIdleIsNotMarked() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: false, selected: false)
        XCTAssertTrue(turns.ended.isEmpty)
    }

    func testWorkingAgainOrOpeningClearsTheMark() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: false)
        turns.observe("a/s", busy: false, selected: false)
        turns.observe("a/s", busy: true, selected: false)
        XCTAssertTrue(turns.ended.isEmpty)
        turns.observe("a/s", busy: false, selected: false)
        turns.markSeen("a/s")
        XCTAssertTrue(turns.ended.isEmpty)
    }

    func testSessionsAreKeptApart() {
        var turns = SessionTurns()
        turns.observe(SessionTurns.key(alias: "a", session: "s"), busy: true, selected: false)
        turns.observe(SessionTurns.key(alias: "b", session: "s"), busy: true, selected: false)
        turns.observe(SessionTurns.key(alias: "a", session: "s"), busy: false, selected: false)
        XCTAssertEqual(turns.ended, ["a/s"])
    }
}

final class WorkspaceGroupActionsTests: XCTestCase {
    func testJoinedPanelsAlwaysShowTheButtons() {
        XCTAssertTrue(WorkspaceGroupActions.shows(floats: false, hovering: false, holdsSelection: false))
    }

    func testFloatingPanelsShowThemUnderThePointerOrForTheOpenWorkspace() {
        XCTAssertFalse(WorkspaceGroupActions.shows(floats: true, hovering: false, holdsSelection: false))
        XCTAssertTrue(WorkspaceGroupActions.shows(floats: true, hovering: true, holdsSelection: false))
        XCTAssertTrue(WorkspaceGroupActions.shows(floats: true, hovering: false, holdsSelection: true))
    }

    func testTheOpenSessionsWorkspaceHoldsTheSelection() {
        XCTAssertTrue(WorkspaceGroupActions.holdsSelection(.session(alias: "a", name: "s"), alias: "a"))
        XCTAssertFalse(WorkspaceGroupActions.holdsSelection(.session(alias: "a", name: "s"), alias: "b"))
        XCTAssertFalse(WorkspaceGroupActions.holdsSelection(nil, alias: "a"))
    }

    func testAHeaderCountsWhatWaitsAndWhatRuns() {
        let need = SidebarNeed(asking: 2, running: 3)
        XCTAssertEqual(need?.waiting, 2)
        XCTAssertEqual(need?.running, 3)
    }
}
