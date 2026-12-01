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

    private func toggle(_ rule: String? = nil, value: String? = nil) -> WidgetView {
        var view = WidgetView(kind: "toggle")
        view.isOnRule = rule.flatMap(StatusRule.parse)
        view.value = value
        return view
    }

    func testAToggleWithNoRuleReadsTheCommonWords() throws {
        for text in ["on", " ON\n", "true", "yes", "1"] {
            XCTAssertTrue(try ToggleModel.isOn(output: .text(text), view: toggle()), text)
        }
        for text in ["off", "", "0", "no", "enabled?"] {
            XCTAssertFalse(try ToggleModel.isOn(output: .text(text), view: toggle()), text)
        }
        XCTAssertTrue(try ToggleModel.isOn(output: .number(2), view: toggle()))
        XCTAssertFalse(try ToggleModel.isOn(output: .number(0), view: toggle()))
    }

    func testAToggleRuleDecidesWhenThereIsOne() throws {
        XCTAssertTrue(try ToggleModel.isOn(output: .text("lit\n"), view: toggle("== \"lit\"")))
        XCTAssertFalse(try ToggleModel.isOn(output: .text("on"), view: toggle("== \"lit\"")))
        XCTAssertTrue(try ToggleModel.isOn(output: .number(3), view: toggle("> 0")))
        let json = SourceOutput.json(.object(["lamp": .object(["lit": .bool(true)])]))
        XCTAssertTrue(try ToggleModel.isOn(output: json, view: toggle(value: "{{json.lamp.lit}}")))
        XCTAssertThrowsError(try ToggleModel.isOn(output: json, view: toggle(value: "{{json.lamp.missing}}")))
    }

    func testAPressRunsTheCommandThatLeavesTheStateShown() {
        XCTAssertEqual(ToggleModel.action(whenOn: true), "turn_off")
        XCTAssertEqual(ToggleModel.action(whenOn: false), "turn_on")
    }

    func testAToggleSpinsForAPressAndTheFirstReadOnly() {
        var state = SourceWidgetState()
        state.isRunning = true
        XCTAssertEqual(ToggleModel.status(state, now: start), .running)
        state.output = .text("on")
        XCTAssertEqual(ToggleModel.status(state, now: start), .idle, "a state read on a timer does not flash the tile")
        state.actions["turn_off"] = .running
        XCTAssertEqual(ToggleModel.status(state, now: start), .running)
        state.actions["turn_off"] = .succeeded(start)
        XCTAssertEqual(ToggleModel.status(state, now: start.addingTimeInterval(1)), .succeeded)
        XCTAssertEqual(ToggleModel.status(state, now: start.addingTimeInterval(10)), .idle)
        state.actions["turn_off"] = .failed(.timedOut(30))
        XCTAssertEqual(ToggleModel.status(state, now: start), .failed(.timedOut(30)))
        state.actions = [:]
        state.error = .exited(status: 2, stderr: "")
        XCTAssertEqual(ToggleModel.status(state, now: start), .failed(.exited(status: 2, stderr: "")))
    }

    func testAButtonIsAControlAndTextIsNot() {
        XCTAssertTrue(ControlViews.isControl("toggle"))
        XCTAssertTrue(ControlViews.isControl("button"))
        XCTAssertFalse(ControlViews.isControl("text"))
    }
}
