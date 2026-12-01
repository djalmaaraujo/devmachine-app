import XCTest
@testable import DevmachineCore

final class ProgressModelTests: XCTestCase {
    private func view(_ change: (inout WidgetView) -> Void = { _ in }) -> WidgetView {
        var view = WidgetView(kind: MetricViews.progress)
        change(&view)
        return view
    }

    func testTheShareOfTheGoalFillsTheRing() {
        let model = ProgressModel.make(value: 3, goal: 8, view: view { $0.unit = "km" })
        XCTAssertEqual(model.fraction, 0.375)
        XCTAssertEqual(model.percent, 37.5)
        XCTAssertEqual(model.percentText, "38%")
        XCTAssertEqual(model.caption, "3 km of 8 km")
        XCTAssertEqual(model.level, .neutral)
    }

    func testPastTheGoalTheRingIsFullAndThePercentIsReal() {
        let model = ProgressModel.make(value: 12, goal: 8, view: view())
        XCTAssertEqual(model.fraction, 1)
        XCTAssertEqual(model.percentText, "150%")
        let below = ProgressModel.make(value: -2, goal: 8, view: view())
        XCTAssertEqual(below.fraction, 0)
        XCTAssertEqual(below.percentText, "-25%")
    }

    func testAGoalOfZeroOrLessHasNoShare() {
        for goal in [0.0, -5, .infinity, .nan] {
            let model = ProgressModel.make(value: 3, goal: goal, view: view { $0.warn = 1 })
            XCTAssertEqual(model.fraction, 0, "\(goal)")
            XCTAssertNil(model.percent, "\(goal)")
            XCTAssertEqual(model.percentText, "–", "\(goal)")
            XCTAssertEqual(model.level, .neutral, "\(goal)")
        }
    }

    func testThresholdsJudgeThePercentInEitherDirection() {
        let filling = view { $0.warn = 80; $0.crit = 95 }
        XCTAssertEqual(ProgressModel.make(value: 79, goal: 100, view: filling).level, .ok)
        XCTAssertEqual(ProgressModel.make(value: 400, goal: 500, view: filling).level, .warn, "80% of 500")
        XCTAssertEqual(ProgressModel.make(value: 96, goal: 100, view: filling).level, .bad)
        let draining = view { $0.warn = 30; $0.crit = 10 }
        XCTAssertEqual(ProgressModel.make(value: 60, goal: 100, view: draining).level, .ok)
        XCTAssertEqual(ProgressModel.make(value: 25, goal: 100, view: draining).level, .warn)
        XCTAssertEqual(ProgressModel.make(value: 5, goal: 100, view: draining).level, .bad)
    }

    func testTheCaptionIsWrittenInTheViewsFormat() {
        let model = ProgressModel.make(value: 3_435_973_837, goal: 8_589_934_592, view: view { $0.format = .bytes })
        XCTAssertEqual(model.caption, "3.2 GB of 8 GB")
        XCTAssertEqual(model.percentText, "40%")
    }

    func testTheGoalIsANumberOrAFieldOfTheSameAnswer() throws {
        XCTAssertEqual(try ProgressModel.goal(from: .number(3), view: view()), 100)
        XCTAssertEqual(try ProgressModel.goal(from: .number(3), view: view { $0.goal = 8 }), 8)
        let answer = SourceOutput.json(.object(["used": .int(3), "total": .int(8), "name": .string("disk"), "on": .bool(true)]))
        XCTAssertEqual(try ProgressModel.goal(from: answer, view: view { $0.goalTemplate = "{{json.total}}" }), 8)
        XCTAssertThrowsError(try ProgressModel.goal(from: answer, view: view { $0.goalTemplate = "{{json.size}}" })) {
            XCTAssertEqual("\($0)", "{{json.size}} found nothing in the answer")
        }
        XCTAssertThrowsError(try ProgressModel.goal(from: answer, view: view { $0.goalTemplate = "{{json.name}}" })) {
            XCTAssertEqual("\($0)", "{{json.name}} is \"disk\", not a number")
        }
        XCTAssertThrowsError(try ProgressModel.goal(from: answer, view: view { $0.goalTemplate = "{{json.on}}" })) {
            XCTAssertEqual("\($0)", "{{json.on}} is true, not a number")
        }
        XCTAssertThrowsError(try ProgressModel.goal(from: .number(3), view: view { $0.goalTemplate = "{{json.total}}" }))
    }

    func testTheLayoutFollowsTheBox() {
        XCTAssertEqual(ProgressLayout.of(width: 128, height: 16), .bar)
        XCTAssertEqual(ProgressLayout.of(width: 30, height: 200), .bar)
        XCTAssertEqual(ProgressLayout.of(width: 128, height: 96), .ring(side: 96, captionBeside: false, captionInside: false))
        XCTAssertEqual(ProgressLayout.of(width: 288, height: 96), .ring(side: 96, captionBeside: true, captionInside: false))
        XCTAssertEqual(ProgressLayout.of(width: 288, height: 256), .ring(side: 256, captionBeside: false, captionInside: true))
    }
}
