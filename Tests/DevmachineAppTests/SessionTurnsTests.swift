import XCTest
@testable import DevmachineApp

final class SessionTurnsTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)
    private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
    private var quiet: TimeInterval { SessionTurns.quietSeconds }

    func testATurnThatEndsAwayFromTheOpenSessionIsMarked() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: false, at: start)
        XCTAssertEqual(turns.running, ["a/s"])
        turns.observe("a/s", busy: false, selected: false, at: after(1))
        XCTAssertTrue(turns.ended.isEmpty)
        turns.settle(at: after(1 + quiet))
        XCTAssertEqual(turns.ended, ["a/s"])
        XCTAssertTrue(turns.running.isEmpty)
    }

    func testAShortPauseKeepsTheSessionRunning() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: false, at: start)
        turns.observe("a/s", busy: false, selected: false, at: after(1))
        turns.settle(at: after(quiet - 1))
        XCTAssertEqual(turns.running, ["a/s"])
        turns.observe("a/s", busy: true, selected: false, at: after(quiet))
        turns.settle(at: after(quiet * 3))
        XCTAssertEqual(turns.running, ["a/s"])
        XCTAssertTrue(turns.ended.isEmpty)
        XCTAssertFalse(turns.hasPending)
    }

    func testATurnThatEndsInTheOpenSessionIsNot() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: true, at: start)
        turns.observe("a/s", busy: false, selected: true, at: after(1))
        turns.settle(at: after(1 + quiet))
        XCTAssertTrue(turns.ended.isEmpty)
        XCTAssertTrue(turns.running.isEmpty)
    }

    func testOpeningDuringThePauseKeepsTheTurnUnmarked() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: false, at: start)
        turns.observe("a/s", busy: false, selected: false, at: after(1))
        turns.markSeen("a/s")
        turns.settle(at: after(1 + quiet))
        XCTAssertTrue(turns.ended.isEmpty)
    }

    func testLeavingDuringThePauseMarksTheTurn() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: true, at: start)
        turns.observe("a/s", busy: false, selected: true, at: after(1))
        turns.markLeft("a/s")
        turns.settle(at: after(1 + quiet))
        XCTAssertEqual(turns.ended, ["a/s"])
    }

    func testASessionFirstSeenIdleIsNotMarked() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: false, selected: false, at: start)
        turns.settle(at: after(quiet * 2))
        XCTAssertTrue(turns.ended.isEmpty)
        XCTAssertFalse(turns.hasPending)
    }

    func testWorkingAgainOrOpeningClearsTheMark() {
        var turns = SessionTurns()
        turns.observe("a/s", busy: true, selected: false, at: start)
        turns.observe("a/s", busy: false, selected: false, at: after(1))
        turns.settle(at: after(1 + quiet))
        turns.observe("a/s", busy: true, selected: false, at: after(2 + quiet))
        XCTAssertTrue(turns.ended.isEmpty)
        turns.observe("a/s", busy: false, selected: false, at: after(3 + quiet))
        turns.settle(at: after(3 + quiet * 2))
        XCTAssertEqual(turns.ended, ["a/s"])
        turns.markSeen("a/s")
        XCTAssertTrue(turns.ended.isEmpty)
    }

    func testSessionsAreKeptApart() {
        var turns = SessionTurns()
        turns.observe(SessionTurns.key(alias: "a", session: "s"), busy: true, selected: false, at: start)
        turns.observe(SessionTurns.key(alias: "b", session: "s"), busy: true, selected: false, at: start)
        turns.observe(SessionTurns.key(alias: "a", session: "s"), busy: false, selected: false, at: after(1))
        turns.settle(at: after(1 + quiet))
        XCTAssertEqual(turns.ended, ["a/s"])
        XCTAssertEqual(turns.running, ["b/s"])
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
