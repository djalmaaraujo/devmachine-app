import XCTest
@testable import DevmachineCore

final class DetachedWindowPlacementTests: XCTestCase {
    private let big = CGRect(x: 0, y: 0, width: 2560, height: 1400)
    private let small = CGRect(x: 400, y: -1080, width: 1920, height: 1080)

    func testTheFirstOpenTakesTheDisplayTheMainWindowIsNotOn() {
        XCTAssertEqual(DetachedWindowPlacement.first(displays: [big, small], main: big), small)
        XCTAssertEqual(DetachedWindowPlacement.first(displays: [big, small], main: small), big)
    }

    func testWithOneDisplayTheWindowIsCentredOnIt() {
        XCTAssertEqual(
            DetachedWindowPlacement.first(displays: [big], main: big),
            CGRect(x: 800, y: 380, width: 960, height: 640))
    }

    func testADisplaySmallerThanTheWindowGetsAWindowItsOwnSize() {
        let tiny = CGRect(x: 0, y: 0, width: 800, height: 480)
        XCTAssertEqual(DetachedWindowPlacement.first(displays: [tiny], main: nil), tiny)
    }

    func testWithNoDisplayTheWindowStillHasASize() {
        XCTAssertEqual(
            DetachedWindowPlacement.first(displays: [], main: nil), CGRect(x: 0, y: 0, width: 960, height: 640))
    }

    func testNextGoesRoundTheDisplays() {
        XCTAssertEqual(DetachedWindowPlacement.next(displays: [big, small], window: big), small)
        XCTAssertEqual(DetachedWindowPlacement.next(displays: [big, small], window: small), big)
        XCTAssertNil(DetachedWindowPlacement.next(displays: [big], window: big))
    }

    func testASavedFrameOnADisplayThatIsGoneIsNotUsed() {
        let saved = CGRect(x: 500, y: -900, width: 900, height: 600)
        XCTAssertEqual(DetachedWindowPlacement.restored(saved, displays: [big, small]), saved)
        XCTAssertNil(DetachedWindowPlacement.restored(saved, displays: [big]))
        XCTAssertNil(DetachedWindowPlacement.restored(nil, displays: [big]))
    }

    func testSavedFrameIsTheFirstFourNumbersOfAppKitsText() {
        XCTAssertEqual(
            DetachedWindowPlacement.saved("506 -1200 1920 1175 506 -1200 1920 1175 "),
            CGRect(x: 506, y: -1200, width: 1920, height: 1175))
        XCTAssertNil(DetachedWindowPlacement.saved(nil))
        XCTAssertNil(DetachedWindowPlacement.saved("506 -1200"))
        XCTAssertNil(DetachedWindowPlacement.saved("0 0 0 0 0 0 10 10"))
    }
}
