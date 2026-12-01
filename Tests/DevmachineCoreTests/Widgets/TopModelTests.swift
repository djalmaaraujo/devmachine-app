import XCTest
@testable import DevmachineCore

final class TopModelTests: XCTestCase {
    private func view(_ change: (inout WidgetView) -> Void = { _ in }) -> WidgetView {
        var view = WidgetView(kind: MetricViews.top)
        view.value = "{{item.cpu}}"
        change(&view)
        return view
    }

    private func processes(_ values: [(String, WidgetValue)]) -> SourceOutput {
        .json(.list(values.map { .object(["name": .string($0.0), "cpu": $0.1]) }))
    }

    private let six: [(String, WidgetValue)] = [
        ("shell", .double(1.5)), ("editor", .int(40)), ("indexer", .int(80)), ("browser", .int(20)), ("mail", .int(5)),
        ("sync", .int(10)),
    ]

    func testTheLargestComeFirstAndTheBarIsTheShareOfTheLargest() throws {
        let model = try TopModel.make(output: processes(six), view: view { $0.unit = "%" })
        XCTAssertEqual(model.rows.map(\.name), ["indexer", "editor", "browser", "sync", "mail"])
        XCTAssertEqual(model.rows.map(\.fraction), [1, 0.5, 0.25, 0.125, 0.0625])
        XCTAssertEqual(model.rows.map(\.text), ["80 %", "40 %", "20 %", "10 %", "5 %"])
        XCTAssertEqual(model.more, 1)
        XCTAssertEqual(model.skipped, 0)
        XCTAssertEqual(model.rows.map(\.level), [.neutral, .neutral, .neutral, .neutral, .neutral])
    }

    func testTheOrderAndTheLimitComeFromTheView() throws {
        let smallest = try TopModel.make(output: processes(six), view: view { $0.sort = .asc; $0.limit = 2 })
        XCTAssertEqual(smallest.rows.map(\.name), ["shell", "mail"])
        XCTAssertEqual(smallest.rows.map(\.fraction), [0.3, 1], "the scale is the largest row drawn")
        XCTAssertEqual(smallest.more, 4)
        let listed = try TopModel.make(output: processes(six), view: view { $0.sort = .none; $0.limit = 50 })
        XCTAssertEqual(listed.rows.map(\.name), six.map(\.0))
        XCTAssertEqual(listed.more, 0)
    }

    func testEqualValuesKeepTheOrderOfTheList() throws {
        let tied: [(String, WidgetValue)] = [("b", .int(5)), ("a", .int(5)), ("c", .int(9)), ("d", .int(5))]
        XCTAssertEqual(try TopModel.make(output: processes(tied), view: view()).rows.map(\.name), ["c", "b", "a", "d"])
        XCTAssertEqual(try TopModel.make(output: processes(tied), view: view { $0.sort = .asc }).rows.map(\.name), ["b", "a", "d", "c"])
    }

    func testValuesThatAreNotNumbersAreLeftOutNeverDrawnAsZero() throws {
        let mixed: [(String, WidgetValue)] = [
            ("ok", .int(3)), ("words", .string("busy")), ("text number", .string("7.5")), ("flag", .bool(true)),
            ("nothing", .null), ("list", .list([])),
        ]
        let model = try TopModel.make(output: processes(mixed), view: view())
        XCTAssertEqual(model.rows.map(\.name), ["text number", "ok"])
        XCTAssertEqual(model.skipped, 4)
        XCTAssertEqual(model.more, 0)
        let none: [(String, WidgetValue)] = [("a", .string("busy")), ("b", .null)]
        XCTAssertThrowsError(try TopModel.make(output: processes(none), view: view())) {
            XCTAssertEqual("\($0)", "no item has a number at {{item.cpu}}")
        }
    }

    func testAnEmptyListDrawsNoRows() throws {
        let model = try TopModel.make(output: .json(.list([])), view: view())
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertEqual([model.more, model.skipped], [0, 0])
        XCTAssertThrowsError(try TopModel.make(output: .json(.object([:])), view: view()))
        XCTAssertThrowsError(try TopModel.make(output: .lines(["a 1"]), view: view()))
    }

    func testAFixedScaleAndValuesOutsideItStayInsideTheBar() throws {
        let values: [(String, WidgetValue)] = [("over", .int(150)), ("half", .int(50)), ("below", .int(-20))]
        let model = try TopModel.make(output: processes(values), view: view { $0.max = 100 })
        XCTAssertEqual(model.rows.map(\.fraction), [1, 0.5, 0])
        let zeros = try TopModel.make(output: processes([("a", .int(0)), ("b", .int(0))]), view: view())
        XCTAssertEqual(zeros.rows.map(\.fraction), [0, 0], "a scale of zero draws empty bars")
        let negative = try TopModel.make(output: processes([("a", .int(-1)), ("b", .int(-5))]), view: view())
        XCTAssertEqual(negative.rows.map(\.fraction), [0, 0])
    }

    func testThresholdsColourEachRowAndTheFormatWritesItsNumber() throws {
        let values: [(String, WidgetValue)] = [("big", .double(3_221_225_472)), ("small", .int(1024))]
        let model = try TopModel.make(output: processes(values), view: view {
            $0.format = .bytes
            $0.warn = 1_000_000
            $0.crit = 2_000_000_000
        })
        XCTAssertEqual(model.rows.map(\.text), ["3 GB", "1 KB"])
        XCTAssertEqual(model.rows.map(\.level), [.bad, .ok])
    }

    func testTheListCanSitInsideTheAnswerAndItemsCanBePlainNumbers() throws {
        let nested = SourceOutput.json(.object(["top": .list([.object(["name": .string("a"), "cpu": .int(2)])])]))
        XCTAssertEqual(try TopModel.make(output: nested, view: view { $0.items = "{{json.top}}" }).rows.map(\.name), ["a"])
        let numbers = SourceOutput.json(.list([.int(3), .int(9), .int(1)]))
        let model = try TopModel.make(output: numbers, view: view { $0.value = "{{item}}" })
        XCTAssertEqual(model.rows.map(\.value), [9, 3, 1])
        XCTAssertEqual(model.rows.map(\.name), ["Item 2", "Item 1", "Item 3"], "an item with no name is named by its place")
    }
}
