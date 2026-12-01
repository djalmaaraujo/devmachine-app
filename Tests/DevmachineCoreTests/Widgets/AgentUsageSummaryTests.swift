import XCTest
@testable import DevmachineCore

final class AgentUsageSummaryTests: XCTestCase {
    private let claude = AgentUsageSummary.Source(
        name: "Claude", today: 640_000,
        days: ["2026-03-04": 100_000, "2026-03-05": 260_000, "2026-03-10": 640_000],
        models: ["opus": 700_000, "sonnet": 300_000, "unused": 0])
    private let codex = AgentUsageSummary.Source(
        name: "Codex", today: 410_000,
        days: ["2026-02-01": 9_000_000, "2026-03-03": 5_000_000, "2026-03-09": 90_000, "2026-03-10": 410_000])

    func testTheWeekIsTheSevenDaysThatEndToday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 15))!
        XCTAssertEqual(AgentUsageSummary.weekStart(today: today, calendar: calendar), "2026-03-04")
    }

    func testTotalsAddEveryAgentAndLeaveOutOlderDays() {
        let summary = AgentUsageSummary.make([claude, codex], weekStart: "2026-03-04")
        XCTAssertEqual(summary.today, 1_050_000)
        XCTAssertEqual(summary.week, 1_500_000, "a month of Codex days still counts seven")
        XCTAssertEqual(summary.harnesses.map(\.name), ["Claude", "Codex"])
        XCTAssertEqual(summary.harnesses.map(\.tokens), [1_000_000, 500_000])
    }

    func testModelsAreSortedAndAModelWithNoTokensIsLeftOut() {
        let summary = AgentUsageSummary.make([claude, codex], weekStart: "2026-03-04")
        XCTAssertEqual(summary.models.map(\.name), ["opus", "sonnet"])
    }

    func testOneAgentShowsOnlyItsModelsAndTheFrameCutsTheRows() {
        let alone = AgentUsageSummary.make([claude], weekStart: "2026-03-04")
        XCTAssertEqual(alone.rows(limit: 5).map(\.name), ["opus", "sonnet"])
        let both = AgentUsageSummary.make([claude, codex], weekStart: "2026-03-04")
        XCTAssertEqual(both.rows(limit: 3).map(\.name), ["Claude", "Codex", "opus"])
        XCTAssertEqual(both.rows(limit: 0), [])
    }

    func testNoAgentIsZeroAndNoRows() {
        let none = AgentUsageSummary.make([], weekStart: "2026-03-04")
        XCTAssertEqual(none.today, 0)
        XCTAssertEqual(none.week, 0)
        XCTAssertEqual(none.rows(limit: 5), [])
    }
}
