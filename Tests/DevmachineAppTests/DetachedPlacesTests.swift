import XCTest
@testable import DevmachineApp

@MainActor
final class DetachedPlacesTests: XCTestCase {
    private func suite() -> UserDefaults {
        let name = "detached-places-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testTheCopyNamesThePlace() {
        XCTAssertEqual(DetachedPlace.home.openTitle, "Open Home in Its Own Window")
        XCTAssertEqual(DetachedPlace.home.bringBackTitle, "Bring Home Back")
        XCTAssertEqual(DetachedPlace.home.moveTitle, "Move Home to the Next Display")
        XCTAssertEqual(DetachedPlace.focus.openTitle, "Open All in one in Its Own Window")
        XCTAssertEqual(DetachedPlace.focus.bringBackTitle, "Bring All in one Back")
        XCTAssertEqual(DetachedPlace.focus.moveTitle, "Move All in one to the Next Display")
    }

    func testADetachedPlaceIsRememberedAndAnAttachedOneForgotten() {
        let defaults = suite()
        let places = DetachedPlaces(defaults: defaults)
        XCTAssertFalse(places.isDetached(.home))
        places.detach(.home)
        places.detach(.focus)
        XCTAssertEqual(DetachedPlaces(defaults: defaults).detached, [.home, .focus])
        places.attach(.home)
        XCTAssertEqual(DetachedPlaces(defaults: defaults).detached, [.focus])
    }

    func testQuittingTheAppLeavesAPlaceInItsOwnWindowAndOnlyThePersonBringsItBack() {
        XCTAssertFalse(DetachedWindows.bringsBack(closedByPerson: false))
        XCTAssertTrue(DetachedWindows.bringsBack(closedByPerson: true))
    }

    func testAnUnknownStoredNameIsIgnored() {
        XCTAssertEqual(DetachedPlaces.decode(["home", "nope"]), [.home])
    }

    func testWithNoDefaultsNothingIsKept() {
        let places = DetachedPlaces(defaults: nil)
        places.detach(.home)
        XCTAssertTrue(places.isDetached(.home))
        XCTAssertTrue(DetachedPlaces(defaults: nil).detached.isEmpty)
    }
}
