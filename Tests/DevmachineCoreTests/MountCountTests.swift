import XCTest
@testable import DevmachineCore

final class MountCountTests: XCTestCase {
    func testOnlyTheFirstEnterAndTheLastLeaveCount() {
        var mounts = MountCount()
        XCTAssertTrue(mounts.enter())
        XCTAssertFalse(mounts.enter())
        XCTAssertFalse(mounts.leave())
        XCTAssertTrue(mounts.leave())
    }

    func testALeaveWithNothingMountedChangesNothing() {
        var mounts = MountCount()
        XCTAssertFalse(mounts.leave())
        XCTAssertTrue(mounts.enter())
    }
}
