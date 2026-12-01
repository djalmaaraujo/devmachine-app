import XCTest
import SwiftUI
import DevmachineCore
import HarnessUsageKit
@testable import DevmachineApp

@MainActor
final class AgentUsageSummaryWidgetTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    private static var summary: AgentUsageSummary {
        AgentUsageSummary.make([
            AgentUsageSummary.Source(
                name: "Claude", today: 640_000, days: ["2026-03-10": 8_400_000],
                models: ["claude-opus-4-with-a-long-suffix": 6_000_000, "claude-sonnet-4": 2_000_000, "claude-haiku-4": 400_000]),
            AgentUsageSummary.Source(name: "Codex", today: 410_000, days: ["2026-03-10": 1_250_000_000]),
        ], weekStart: "2026-03-04")
    }

    private func card(_ state: AgentUsageSummaryContent.State, size: CGSize) -> some View {
        AgentUsageSummaryContent(state: state, size: size).frame(width: size.width, height: size.height)
    }

    func testItFitsEveryPresetAndTheMinimumInEveryState() {
        for state in [.summary(Self.summary), .loading, .empty, .off] as [AgentUsageSummaryContent.State] {
            for (name, size) in AgentWidgetSamples.sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) { card(state, size: size) }
                XCTAssertEqual(result.spilledPixels, 0, "\(state) spills out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(state) in \(name)")
            }
        }
    }

    func testItFitsTheMinimumAtEveryTextSize() {
        for scale in DMFitCheck.scales {
            for base in [CGSize(width: 160, height: 80), CGSize(width: 320, height: 160)] {
                let size = CGSize(width: base.width * scale, height: base.height * scale)
                let result = DMFitCheck.render(width: base.width, scale: scale) { card(.summary(Self.summary), size: size) }
                XCTAssertEqual(result.spilledPixels, 0, "spills out of \(base) at \(scale)")
            }
        }
    }

    func testTheFrameDecidesHowManyRowsShow() {
        XCTAssertEqual(AgentUsageSummaryContent.rowLimit(boardHeight: 80), 0, "the minimum is the two totals")
        XCTAssertEqual(AgentUsageSummaryContent.rowLimit(boardHeight: 160), 3)
        XCTAssertEqual(AgentUsageSummaryContent.rowLimit(boardHeight: 320), 12)
    }

    func testTheStateComesFromTheUsageStoresSnapshots() {
        let stats = UsageStats(
            dailyTotals: [DayTokens(date: "2023-11-14", tokens: 500), DayTokens(date: "2023-10-01", tokens: 9_000)],
            modelTotals: [ModelTokens(model: "opus", tokens: 500)], todayTokens: 500, mostUsedModel: "opus")
        let ready = HarnessUsageState(harnessID: "claude", snapshot: HarnessUsageSnapshot(stats: stats))
        let noStats = HarnessUsageState(harnessID: "codex", snapshot: HarnessUsageSnapshot())
        let title = { (id: String) in id.capitalized }

        guard case let .summary(summary) = AgentUsageSummaryWidgetView.state([ready, noStats], now: Self.now, title: title) else {
            return XCTFail("a snapshot with stats is a summary")
        }
        XCTAssertEqual(summary.today, 500)
        XCTAssertEqual(summary.week, 500, "a day outside the seven is left out")
        XCTAssertEqual(summary.harnesses.map(\.name), ["Claude"])
        XCTAssertEqual(AgentUsageSummaryWidgetView.state([], now: Self.now, title: title), .off)
        XCTAssertEqual(AgentUsageSummaryWidgetView.state([noStats], now: Self.now, title: title), .empty)
        XCTAssertEqual(
            AgentUsageSummaryWidgetView.state([HarnessUsageState(harnessID: "claude")], now: Self.now, title: title), .loading)
    }

    func testItRendersInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("agent-usage-summary") {
            HStack(alignment: .top, spacing: 12) {
                card(.summary(Self.summary), size: CGSize(width: 160, height: 80))
                card(.summary(Self.summary), size: CGSize(width: 320, height: 160))
                card(.summary(Self.summary), size: CGSize(width: 160, height: 320))
                card(.off, size: CGSize(width: 320, height: 160))
            }
        }
    }
}
