import XCTest
import SwiftUI
import DevmachineCore
import HarnessUsageKit
@testable import DevmachineApp

@MainActor
final class ScheduledTasksWidgetTests: XCTestCase {
    private static var rows: [ScheduledWidgetRow] {
        [
            ScheduledWidgetRow(
                id: "acme/t_1", name: "Nightly build of acme/dash with a long name", workspace: "acme",
                line: ScheduledTaskLine(next: "In 30m", last: "Succeeded 2h ago", level: .ok)),
            ScheduledWidgetRow(
                id: "acme/t_2", name: "Triage", workspace: "acme",
                line: ScheduledTaskLine(next: "In 5h", last: "Failed 3m ago", level: .bad)),
            ScheduledWidgetRow(
                id: "beta/t_1", name: "Report", workspace: "beta",
                line: ScheduledTaskLine(next: "Paused", last: "Missed 2d ago", level: .warn)),
            ScheduledWidgetRow(
                id: "beta/t_2", name: "Sweep", workspace: "beta",
                line: ScheduledTaskLine(next: "In 3d", last: "Never ran", level: .none)),
        ]
    }

    private func card(_ rows: [ScheduledWidgetRow], size: CGSize, hugs: Bool = false, error: String? = nil) -> some View {
        ScheduledTasksContent(rows: rows, hasLoaded: true, error: error, size: size, hugs: hugs)
    }

    func testItFitsEveryPresetAndTheMinimum() {
        let many = (0..<12).map { ScheduledWidgetRow(
            id: "acme/t_\($0)", name: "Task \($0)", workspace: "acme",
            line: ScheduledTaskLine(next: "In \($0)h", last: "Succeeded 1h ago", level: .ok)) }
        for (rows, error) in [(Self.rows, nil), (many, nil), ([], nil), ([], "acme did not answer: connection timed out")] as [([ScheduledWidgetRow], String?)] {
            for (name, size) in AgentWidgetSamples.sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) {
                    card(rows, size: size, error: error).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(rows.count) tasks spill out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(rows.count) tasks in \(name)")
            }
        }
    }

    func testItHugsOneRowPerTaskAndACapKeepsWhatFits() {
        func height(_ count: Int) -> CGFloat {
            let result = DMFitCheck.render(width: 320, scale: 1) {
                card(Array(Self.rows.prefix(count)), size: CGSize(width: 320, height: 0), hugs: true)
            }
            XCTAssertEqual(result.spilledPixels, 0)
            return result.size.height
        }
        XCTAssertEqual(height(4) - height(1), 3 * (AgentWidgetMetrics.sessionRow + ScheduledTasksContent.rowSpacing), accuracy: 2)
        XCTAssertEqual(height(4), ScheduledTasksContent.chromeHeight + 4 * 44 + 3 * 4, accuracy: 6, "the reserved chrome is the drawn one")
        XCTAssertEqual(ScheduledTasksContent.shown(of: 4, boardHeight: 320), 4)
        XCTAssertEqual(ScheduledTasksContent.shown(of: 12, boardHeight: 320), 5)
        XCTAssertEqual(ScheduledTasksContent.shown(of: 12, boardHeight: 160), 2)
    }

    func testItFitsAtEveryTextSize() {
        for scale in DMFitCheck.scales {
            for base in [CGSize(width: 160, height: 80), CGSize(width: 320, height: 320)] {
                let size = CGSize(width: base.width * scale, height: base.height * scale)
                let result = DMFitCheck.render(width: base.width, scale: scale) {
                    card(Self.rows, size: size).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "spills out of \(base) at \(scale)")
            }
        }
    }

    func testASmallFrameSaysTheNextTask() {
        XCTAssertEqual(ScheduledTasksContent.summary(Array(Self.rows.dropFirst())), "Triage: in 5h")
        XCTAssertEqual(ScheduledTasksContent.summary([]), "")
    }

    func testNothingIsReadUnderTests() {
        let providers = AppWidgetProviders(
            usage: HarnessUsageStore(providers: []),
            stats: StatsStore(cli: { throw CancellationError() }, cache: nil, tickInterval: nil))
        XCTAssertNil(providers.scheduled, "the read is the real CLI")
        providers.refreshScheduled(force: true)
    }

    func testItRendersInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("scheduled-tasks") {
            HStack(alignment: .top, spacing: 12) {
                card(Self.rows, size: CGSize(width: 160, height: 80)).frame(width: 160, height: 80)
                card([], size: CGSize(width: 320, height: 160), error: "acme did not answer").frame(width: 320, height: 160)
                card(Self.rows, size: CGSize(width: 320, height: 160)).frame(width: 320, height: 160)
                card(Self.rows, size: CGSize(width: 360, height: 0), hugs: true).frame(width: 360)
            }
        }
    }
}
