import XCTest
@testable import DevmachineApp

@MainActor
final class WorkspaceFocusTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "app.devmachine.mac.tests.focus.\(UUID().uuidString)"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func shown(_ focused: [String], of all: [String] = ["acme", "globex", "initech"]) -> [String] {
        WorkspaceFocus.filter(all, focused: focused) { $0 }
    }

    func testNoFocusShowsEveryWorkspace() {
        XCTAssertEqual(shown([]), ["acme", "globex", "initech"])
    }

    func testAFocusShowsOnlyItsWorkspaces() {
        XCTAssertEqual(shown(["globex"]), ["globex"])
    }

    func testSeveralFocusedKeepTheSidebarsOrder() {
        XCTAssertEqual(shown(["initech", "acme"]), ["acme", "initech"])
    }

    func testAFocusOnAWorkspaceThatIsGoneHidesNothing() {
        XCTAssertEqual(shown(["removed"]), ["acme", "globex", "initech"])
    }

    func testTogglingAddsThenRemoves() {
        let focus = WorkspaceFocus(defaults: defaults, persists: true)
        focus.toggle("acme")
        focus.toggle("globex")
        XCTAssertEqual(focus.aliases, ["acme", "globex"])
        focus.toggle("acme")
        XCTAssertEqual(focus.aliases, ["globex"])
        focus.remove("globex")
        XCTAssertTrue(focus.aliases.isEmpty)
    }

    func testTheFocusIsKeptBetweenRuns() {
        WorkspaceFocus(defaults: defaults, persists: true).toggle("acme")
        XCTAssertEqual(WorkspaceFocus(defaults: defaults, persists: true).aliases, ["acme"])
    }

    func testADemoNeverSavesIt() {
        WorkspaceFocus(defaults: defaults, persists: false).toggle("acme")
        XCTAssertNil(defaults.stringArray(forKey: WorkspaceFocus.key))
    }

    func testClearShowsEverythingAgain() {
        let focus = WorkspaceFocus(defaults: defaults, persists: true)
        focus.toggle("acme")
        focus.clear()
        XCTAssertTrue(focus.aliases.isEmpty)
    }
}
