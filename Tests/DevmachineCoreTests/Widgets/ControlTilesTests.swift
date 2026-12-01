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

    func testAGridPicksTheColumnsThatGiveTheLargestCells() {
        let wide = ButtonGridLayout.plan(count: 4, width: 600, height: 100)
        XCTAssertEqual(wide.columns, 4)
        XCTAssertEqual(wide.rows, 1)
        XCTAssertFalse(wide.scrolls)
        let square = ButtonGridLayout.plan(count: 4, width: 300, height: 300)
        XCTAssertEqual(square.columns, 2)
        XCTAssertEqual(square.rows, 2)
        XCTAssertEqual(square.cellWidth, 146)
        XCTAssertEqual(square.cellHeight, 146)
        let tall = ButtonGridLayout.plan(count: 3, width: 100, height: 600)
        XCTAssertEqual(tall.columns, 1)
        XCTAssertEqual(tall.rows, 3)
    }

    func testAGridKeepsTheColumnsItWasToldWhenTheyFit() {
        XCTAssertEqual(ButtonGridLayout.plan(count: 6, width: 600, height: 300, columns: 3).columns, 3)
        XCTAssertEqual(ButtonGridLayout.plan(count: 2, width: 600, height: 300, columns: 6).columns, 2)
        XCTAssertEqual(ButtonGridLayout.plan(count: 6, width: 100, height: 300, columns: 6).columns, 2, "a cell is never narrower than a touch target")
    }

    func testEveryCellIsATouchTargetAndTheGridScrollsWhenTheyDoNotFit() {
        for count in 1...12 {
            for (width, height) in [(144.0, 64.0), (304.0, 144.0), (1_000.0, 600.0)] {
                let layout = ButtonGridLayout.plan(count: count, width: width, height: height)
                XCTAssertGreaterThanOrEqual(layout.cellWidth, 44, "\(count) in \(width)x\(height)")
                XCTAssertGreaterThanOrEqual(layout.cellHeight, 44, "\(count) in \(width)x\(height)")
                XCTAssertGreaterThanOrEqual(layout.columns * layout.rows, count)
            }
        }
        XCTAssertTrue(ButtonGridLayout.plan(count: 12, width: 144, height: 64).scrolls)
        XCTAssertFalse(ButtonGridLayout.plan(count: 12, width: 1_000, height: 600).scrolls)
    }

    func testANarrowGridCellStacksSmallInsteadOfCuttingItsWords() {
        let cell = ControlTileLayout.of(width: 68, height: 64, inGrid: true)
        XCTAssertEqual(cell.arrangement, .stacked)
        XCTAssertEqual(cell.labelSize, 11)
        XCTAssertEqual(ControlTileLayout.of(width: 68, height: 64).arrangement, .row)
        XCTAssertEqual(ControlTileLayout.of(width: 68, height: 44, inGrid: true).arrangement, .row)
        XCTAssertEqual(ControlTileLayout.of(width: 144, height: 64, inGrid: true).arrangement, .row)
    }

    func testAGridButtonShowsItsOwnLastPress() {
        XCTAssertEqual(TileStatus.of(press: nil, now: start), .idle)
        XCTAssertEqual(TileStatus.of(press: .running, now: start), .running)
        XCTAssertEqual(TileStatus.of(press: .succeeded(start), now: start), .succeeded)
        XCTAssertEqual(TileStatus.of(press: .succeeded(start), now: start.addingTimeInterval(5)), .idle)
        XCTAssertEqual(TileStatus.of(press: .failed(.timedOut(30)), now: start), .failed(.timedOut(30)))
    }

    func testALauncherSaysWhereItLeads() throws {
        let page = LauncherTarget.url(try XCTUnwrap(URL(string: "https://example.com/status?x=1")))
        XCTAssertEqual(page.caption, "example.com")
        XCTAssertEqual(page.defaultIcon, "safari")
        XCTAssertEqual(LauncherTarget.session(workspace: "acme", name: "main").caption, "main in acme")
        XCTAssertEqual(LauncherTarget.session(workspace: nil, name: "notes").caption, "notes on this Mac")
        XCTAssertEqual(LauncherTarget.workspace("acme").caption, "Workspace acme")
        XCTAssertEqual(LauncherTarget.workspace("acme").defaultIcon, "square.grid.2x2")
    }

    func testAButtonIsAControlAndTextIsNot() {
        XCTAssertTrue(ControlViews.isControl("launcher"))
        XCTAssertTrue(ControlViews.isControl("buttons"))
        XCTAssertTrue(ControlViews.isControl("toggle"))
        XCTAssertTrue(ControlViews.isControl("button"))
        XCTAssertFalse(ControlViews.isControl("text"))
    }
}
