import XCTest
@testable import DevmachineApp

final class HomeSummaryTests: XCTestCase {
    func testThePartOfTheDayFollowsTheHour() {
        XCTAssertEqual(HomeSummary.partOfDay(hour: 5), "Good morning")
        XCTAssertEqual(HomeSummary.partOfDay(hour: 11), "Good morning")
        XCTAssertEqual(HomeSummary.partOfDay(hour: 12), "Good afternoon")
        XCTAssertEqual(HomeSummary.partOfDay(hour: 17), "Good afternoon")
        XCTAssertEqual(HomeSummary.partOfDay(hour: 18), "Good evening")
        XCTAssertEqual(HomeSummary.partOfDay(hour: 3), "Good evening")
    }

    func testWhatWaitsComesFirstAndIsUrgent() {
        let parts = HomeSummary.parts(hour: 9, waiting: 2, working: 3, sessions: 8, workspaces: 4)
        XCTAssertEqual(parts.map(\.text), ["Good morning", "2 need you", "3 working", "4 workspaces"])
        XCTAssertEqual(parts.map(\.urgent), [false, true, false, false])
    }

    func testOneSessionAndOneWorkspaceAreSingular() {
        let parts = HomeSummary.parts(hour: 9, waiting: 1, working: 0, sessions: 1, workspaces: 1)
        XCTAssertEqual(parts.map(\.text), ["Good morning", "1 needs you", "1 workspace"])
    }

    func testAQuietHomeSaysSo() {
        XCTAssertEqual(
            HomeSummary.parts(hour: 20, waiting: 0, working: 0, sessions: 5, workspaces: 2).map(\.text),
            ["Good evening", "All quiet", "2 workspaces"])
        XCTAssertEqual(
            HomeSummary.parts(hour: 20, waiting: 0, working: 0, sessions: 0, workspaces: 2).map(\.text),
            ["Good evening", "No sessions yet", "2 workspaces"])
    }
}
