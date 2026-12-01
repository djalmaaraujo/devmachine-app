import XCTest
@testable import DevmachineCore

final class ControlTilesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testARunShowsBeforeAnythingElse() {
        XCTAssertEqual(
            TileStatus.of(isRunning: true, error: .timedOut(30), lastSuccess: start, now: start), .running)
    }

    func testAFailureStaysUntilTheNextRun() {
        let later = start.addingTimeInterval(3_600)
        XCTAssertEqual(
            TileStatus.of(isRunning: false, error: .exited(status: 1, stderr: "no"), lastSuccess: start, now: later),
            .failed(.exited(status: 1, stderr: "no")))
    }

    func testASuccessShowsForAMomentAndThenLeaves() {
        XCTAssertEqual(TileStatus.of(isRunning: false, error: nil, lastSuccess: start, now: start), .succeeded)
        XCTAssertEqual(
            TileStatus.of(isRunning: false, error: nil, lastSuccess: start, now: start.addingTimeInterval(2.9)), .succeeded)
        XCTAssertEqual(
            TileStatus.of(isRunning: false, error: nil, lastSuccess: start, now: start.addingTimeInterval(3)), .idle)
        XCTAssertEqual(TileStatus.of(isRunning: false, error: nil, lastSuccess: nil, now: start), .idle)
    }

    func testVoiceOverHearsTheStatus() {
        XCTAssertNil(TileStatus.idle.accessibilityText)
        XCTAssertEqual(TileStatus.running.accessibilityText, "running")
        XCTAssertEqual(TileStatus.failed(.timedOut(30)).accessibilityText, "failed: Timed out after 30s")
    }

    func testTheSmallestWidgetPutsIconAndWordsSideBySide() {
        let layout = ControlTileLayout.of(width: 160, height: 80)
        XCTAssertEqual(layout.arrangement, .row)
        XCTAssertFalse(layout.showsCaption)
        XCTAssertEqual(ControlTileLayout.of(width: 100, height: 400).arrangement, .row)
    }

    func testARoomyTileStacksAndGrowsWithItsFrame() {
        let small = ControlTileLayout.of(width: 160, height: 160)
        let large = ControlTileLayout.of(width: 640, height: 480)
        XCTAssertEqual(small.arrangement, .stacked)
        XCTAssertEqual(large.arrangement, .stacked)
        XCTAssertGreaterThan(large.iconSize, small.iconSize)
        XCTAssertGreaterThan(large.labelSize, small.labelSize)
        XCTAssertTrue(small.showsCaption)
        XCTAssertFalse(ControlTileLayout.of(width: 160, height: 120).showsCaption)
    }

    func testAHugeTileStopsGrowingItsIconAndWords() {
        let huge = ControlTileLayout.of(width: 1_920, height: 1_080)
        XCTAssertEqual(huge.iconSize, 96)
        XCTAssertEqual(huge.labelSize, 28)
    }

    func testTheCaptionIsTheFirstLineOfTheAnswer() {
        XCTAssertEqual(TileCaption.firstLine(of: .text("\n  Tue Dec 1  \nmore")), "Tue Dec 1")
        XCTAssertEqual(TileCaption.firstLine(of: .lines(["one", "two"])), "one")
        XCTAssertEqual(TileCaption.firstLine(of: .number(3)), "3")
        XCTAssertNil(TileCaption.firstLine(of: .text("   \n")))
        XCTAssertNil(TileCaption.firstLine(of: .json(.object([:]))))
        XCTAssertNil(TileCaption.firstLine(of: nil))
        let long = TileCaption.firstLine(of: .text(String(repeating: "a", count: 200)))
        XCTAssertEqual(long?.count, TileCaption.longest)
        XCTAssertEqual(long?.last, "…")
    }

    func testAHoldFiresOnlyOnceItHasLastedASecond() {
        XCTAssertEqual(HoldToConfirm.duration, 1)
        XCTAssertFalse(HoldToConfirm.fires(elapsed: 0))
        XCTAssertFalse(HoldToConfirm.fires(elapsed: 0.99))
        XCTAssertTrue(HoldToConfirm.fires(elapsed: 1))
        XCTAssertTrue(HoldToConfirm.fires(elapsed: 5))
    }

    func testTheHoldFillsAsItGoesAndNeverPastFull() {
        XCTAssertEqual(HoldToConfirm.progress(elapsed: -1), 0)
        XCTAssertEqual(HoldToConfirm.progress(elapsed: 0.25), 0.25)
        XCTAssertEqual(HoldToConfirm.progress(elapsed: 1), 1)
        XCTAssertEqual(HoldToConfirm.progress(elapsed: 9), 1)
    }

    func testAButtonIsAControlAndTextIsNot() {
        XCTAssertTrue(ControlViews.isControl("button"))
        XCTAssertFalse(ControlViews.isControl("text"))
    }
}
