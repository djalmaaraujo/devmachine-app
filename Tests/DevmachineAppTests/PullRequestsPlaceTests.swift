import XCTest
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class PullRequestsPlaceTests: XCTestCase {
    private func model(enabled: Bool) -> AppModel {
        let model = AppModel(store: SessionStore(runner: BlockingRunner(output: "")))
        model.settings = AppSettings(
            opsRepoPath: "/Users/alice/.config/devmachine", hostAlias: "devmachine", publicIP: "203.0.113.10",
            baseDomain: "example.com", pullRequestsEnabled: enabled)
        return model
    }

    func testThePageOpensWhileItIsOn() {
        let model = model(enabled: true)
        model.showPage(.pullRequests)
        XCTAssertEqual(model.activePage, .pullRequests)
    }

    func testThePageDoesNotOpenWhenTurnedOff() {
        let model = model(enabled: false)
        model.showPage(.stats)
        model.showPage(.pullRequests)
        XCTAssertEqual(model.activePage, .stats)
    }

    func testGoingBackSkipsThePageOnceItIsTurnedOff() {
        let model = model(enabled: true)
        model.showPage(.stats)
        model.showPage(.pullRequests)
        model.showPage(.setup)
        model.settings?.pullRequestsEnabled = false

        model.goBack()

        XCTAssertEqual(model.activePage, .stats)
    }

    func testTheWalkShowsTheSwitchOnThenOffThenHome() {
        XCTAssertEqual(
            DemoSnapshots.walk(environment: ["DEVMACHINE_DEMO_WALK": "pull-requests-place"]).map(\.id),
            ["pull-requests-general", "pull-requests-general-off", "pull-requests-off-home"])
    }
}
