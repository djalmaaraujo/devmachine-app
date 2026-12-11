import XCTest
@testable import DevmachineApp

final class AppRailTests: XCTestCase {
    func testHomeIsCodeWithNothingOpen() {
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: nil, hasSelection: false), .home)
    }

    func testAnOpenSessionIsSessions() {
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: nil, hasSelection: true), .sessions)
    }

    func testAPageWinsOverTheModeUnderIt() {
        XCTAssertEqual(AppRail.Place.current(mode: .chats, page: .stats, hasSelection: false), .usage)
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: .focus, hasSelection: true), .focus)
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: .subdomains, hasSelection: false), .network)
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: .setup, hasSelection: false), .settings)
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: .scheduled, hasSelection: false), .schedule)
        XCTAssertEqual(AppRail.Place.current(mode: .code, page: .pullRequests, hasSelection: true), .pullRequests)
    }

    func testChatsAndScheduleAreTheirModes() {
        XCTAssertEqual(AppRail.Place.current(mode: .chats, page: nil, hasSelection: true), .chats)
        XCTAssertEqual(AppRail.Place.current(mode: .schedule, page: nil, hasSelection: false), .schedule)
    }

    func testPullRequestsComeAfterAllInOneInTheTopGroup() {
        XCTAssertEqual(
            AppRail.Place.top(pullRequests: true), [.home, .sessions, .chats, .schedule, .focus, .pullRequests])
        XCTAssertEqual(AppRail.Place.pullRequests.title, "PRs")
    }

    func testPullRequestsLeaveTheRailWhenTurnedOff() {
        XCTAssertEqual(AppRail.Place.top(pullRequests: false), [.home, .sessions, .chats, .schedule, .focus])
    }

    func testPublishIsListedOnlyWithAMachineThatPublishes() {
        XCTAssertEqual(AppRail.Place.bottom(publishes: true), [.usage, .network, .settings])
        XCTAssertEqual(AppRail.Place.bottom(publishes: false), [.usage, .settings])
    }

    func testTheClosedSidebarsToggleSitsOnTheRailUnderTheWindowButtons() {
        let buttons = CGRect(x: 20, y: 18, width: 52, height: 16)
        let center = SidebarTogglePlacement.center(
            collapsed: true, sidebarWidth: 304, buttons: buttons, railWidth: 64)
        XCTAssertEqual(center.x, 32)
        XCTAssertGreaterThan(center.y - SidebarTogglePlacement.hit / 2, buttons.maxY)
    }

    func testTheOpenSidebarsToggleStaysAtItsRightEdge() {
        let buttons = CGRect(x: 20, y: 18, width: 52, height: 16)
        let center = SidebarTogglePlacement.center(
            collapsed: false, sidebarWidth: 304, buttons: buttons, railWidth: 64)
        XCTAssertEqual(center.x, 304 - SidebarTogglePlacement.rightPadding - SidebarTogglePlacement.hit / 2)
        XCTAssertEqual(center.y, buttons.midY)
    }
}
