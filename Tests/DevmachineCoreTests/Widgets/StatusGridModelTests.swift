import XCTest
@testable import DevmachineCore

final class StatusGridModelTests: XCTestCase {
    private func view(_ change: (inout WidgetView) -> Void = { _ in }) -> WidgetView {
        var view = WidgetView(kind: MetricViews.grid)
        change(&view)
        return view
    }

    private func item(_ name: String, _ state: WidgetValue) -> WidgetValue {
        .object(["name": .string(name), "state": state])
    }

    func testEachItemIsACellReadByTheUsualWords() throws {
        let answer = SourceOutput.json(.list([
            item("api", .string("running")), item("worker", .string("degraded")), item("mail", .string("exited")),
            item("cache", .bool(true)), item("queue", .int(0)),
        ]))
        let model = try StatusGridModel.make(output: answer, view: view())
        XCTAssertEqual(model.cells.map(\.name), ["api", "worker", "mail", "cache", "queue"])
        XCTAssertEqual(model.cells.map(\.level), [.ok, .warn, .bad, .ok, .bad])
        XCTAssertEqual([model.ok, model.warn, model.down], [2, 1, 2])
        XCTAssertEqual(model.cells[1].spoken, "worker: degraded")
        XCTAssertEqual(model.spoken, "2 up, 1 warning, 2 down")
        XCTAssertEqual(model.countsWidth, 83)
    }

    func testRulesJudgeTheStateAndWhatNoRulePassesIsDown() throws {
        let answer = SourceOutput.json(.list([
            .object(["host": .string("alpha"), "ms": .int(40)]), .object(["host": .string("beta"), "ms": .int(400)]),
            .object(["host": .string("gamma"), "ms": .int(4000)]), .object(["host": .string("delta")]),
            .object(["host": .string("epsilon"), "ms": .string("slow")]),
        ]))
        let ruled = view {
            $0.nameTemplate = "{{item.host}}"
            $0.stateTemplate = "{{item.ms}}"
            $0.okRule = StatusRule.parse("< 100")
            $0.warnRule = StatusRule.parse("< 1000")
        }
        let model = try StatusGridModel.make(output: answer, view: ruled)
        XCTAssertEqual(model.cells.map(\.level), [.ok, .warn, .bad, .bad, .bad])
        XCTAssertEqual(model.cells[0].spoken, "alpha: 40")
        XCTAssertEqual(model.cells[3].spoken, "delta", "a state the item does not have says nothing")
    }

    func testTheListCanSitInsideTheAnswer() throws {
        let answer = SourceOutput.json(.object(["services": .list([item("api", .string("up"))]), "count": .int(1)]))
        XCTAssertEqual(try StatusGridModel.make(output: answer, view: view { $0.items = "{{json.services}}" }).cells.count, 1)
        XCTAssertThrowsError(try StatusGridModel.make(output: answer, view: view())) {
            XCTAssertEqual("\($0)", "the answer is not a JSON array: name the list with items, such as \"{{json.services}}\"")
        }
        XCTAssertThrowsError(try StatusGridModel.make(output: answer, view: view { $0.items = "{{json.count}}" })) {
            XCTAssertEqual("\($0)", "{{json.count}} is not a JSON array")
        }
        XCTAssertThrowsError(try StatusGridModel.make(output: answer, view: view { $0.items = "{{json.hosts}}" })) {
            XCTAssertEqual("\($0)", "{{json.hosts}} found nothing in the answer")
        }
        XCTAssertThrowsError(try StatusGridModel.make(output: .text("up"), view: view()))
    }

    func testAnEmptyListAndItemsThatAreNotObjectsStillDraw() throws {
        let empty = try StatusGridModel.make(output: .json(.list([])), view: view())
        XCTAssertTrue(empty.cells.isEmpty)
        XCTAssertEqual([empty.ok, empty.warn, empty.down], [0, 0, 0])
        let words = SourceOutput.json(.list([.string("up"), .string("down"), .int(3)]))
        let plain = try StatusGridModel.make(output: words, view: view { $0.nameTemplate = "{{item}}"; $0.stateTemplate = "{{item}}" })
        XCTAssertEqual(plain.cells.map(\.level), [.ok, .bad, .ok])
        XCTAssertEqual(plain.cells[0].spoken, "up", "a name that is the state is said once")
        let nameless = try StatusGridModel.make(output: words, view: view())
        XCTAssertEqual(nameless.cells.map(\.name), ["Item 1", "Item 2", "Item 3"])
        XCTAssertEqual(nameless.down, 3, "no state field means no item showed it was up")
    }

    func testATemplateWithTextAroundItIsText() {
        let element = item("api", .int(3))
        XCTAssertEqual(ItemList.value("{{item.state}}", of: element), .int(3))
        XCTAssertEqual(ItemList.value("{{item.name}} ({{item.state}})", of: element), .string("api (3)"))
        XCTAssertEqual(ItemList.value("{{item.missing}}", of: element), .string(""))
        XCTAssertEqual(ItemList.value("{{item}}", of: .string("up")), .string("up"))
    }

    func testWideCellsCarryTheirNames() {
        let layout = StatusGridLayout.of(count: 6, width: 288, height: 100)
        XCTAssertTrue(layout.named)
        XCTAssertEqual(layout.columns, 3)
        XCTAssertEqual(layout.cellWidth, (288 - 8) / 3, accuracy: 0.001)
        XCTAssertEqual(layout.cellHeight, 44, "a named cell stops at a touch target's height")
        XCTAssertEqual(layout.rows, 2)
        XCTAssertEqual([layout.shown, layout.more], [6, 0])
    }

    func testCellsBecomeSquaresWhenTheNamesDoNotFit() {
        let layout = StatusGridLayout.of(count: 40, width: 288, height: 100)
        XCTAssertFalse(layout.named)
        XCTAssertEqual([layout.shown, layout.more], [40, 0])
        XCTAssertGreaterThanOrEqual(layout.cellWidth, StatusGridLayout.smallest)
        XCTAssertLessThanOrEqual(Double(layout.columns) * layout.cellWidth + Double(layout.columns - 1) * layout.gap, 288.001)
        XCTAssertLessThanOrEqual(Double(layout.rows) * layout.cellHeight + Double(layout.rows - 1) * layout.gap, 100.001)
        let few = StatusGridLayout.of(count: 2, width: 128, height: 300)
        XCTAssertTrue(few.named, "one named column of two rows fits a narrow tall frame")
        XCTAssertEqual(few.columns, 1)
    }

    func testMoreItemsThanFitEndInACellThatCountsTheRest() {
        let layout = StatusGridLayout.of(count: 500, width: 128, height: 40)
        XCTAssertFalse(layout.named)
        XCTAssertEqual(layout.cellWidth, 10)
        XCTAssertEqual(layout.columns, 10)
        XCTAssertEqual(layout.rows, 3)
        XCTAssertEqual(layout.shown, 27, "the count takes the place of three cells")
        XCTAssertEqual(layout.more, 473)
        XCTAssertEqual(layout.moreWidth, 34)
        XCTAssertEqual(layout.shown + layout.more, 500)
    }

    func testATinyRowAndNoItemsNeverDivideByZero() {
        let row = StatusGridLayout.of(count: 5, width: 44, height: 16)
        XCTAssertEqual(row.rows, 1)
        XCTAssertEqual([row.shown, row.more], [0, 5], "three cells of 10 points fit, and the count of the rest needs them")
        let squeezed = StatusGridLayout.of(count: 50, width: 44, height: 8)
        XCTAssertEqual(squeezed.cellHeight, 8)
        XCTAssertEqual(squeezed.shown + squeezed.more, 50)
        let sliver = StatusGridLayout.of(count: 900, width: 6, height: 16)
        XCTAssertEqual([sliver.shown, sliver.rows], [0, 0], "no room for the count either: the counts line carries it")
        XCTAssertEqual(StatusGridLayout.of(count: 0, width: 100, height: 100).shown, 0)
        XCTAssertEqual(StatusGridLayout.of(count: 9, width: 0, height: 0).more, 9)
        XCTAssertEqual(StatusGridLayout.of(count: 9, width: -5, height: 20).rows, 0)
    }
}
