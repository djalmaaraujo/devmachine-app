import XCTest
@testable import DevmachineCore

final class HomeSwipeTests: XCTestCase {
    func testASwipeToTheLeftGoesToTheNextPage() {
        XCTAssertEqual(HomeSwipe.step(dx: -60, dy: 0), 1)
        XCTAssertEqual(HomeSwipe.step(dx: 120, dy: 10), -1)
    }

    func testAShortOrSlantedMoveIsNotASwipe() {
        XCTAssertNil(HomeSwipe.step(dx: -59, dy: 0))
        XCTAssertNil(HomeSwipe.step(dx: -90, dy: 60))
        XCTAssertNil(HomeSwipe.step(dx: 0, dy: 200))
        XCTAssertNil(HomeSwipe.step(dx: -70, dy: 0, least: HomeSwipe.scrollDistance))
    }
}
