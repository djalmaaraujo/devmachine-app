import XCTest
import SwiftUI
import DevmachineCore
import HarnessUsageKit
@testable import DevmachineApp

@MainActor
final class PullRequestChecksWidgetTests: XCTestCase {
    private static func pr(_ number: Int, _ ci: CIState, _ title: String = "Change") -> PullRequest {
        PullRequest(
            number: number, title: "\(title) \(number)", repo: "acme/dash", url: "https://example.com/acme/dash/pull/\(number)",
            isDraft: number % 5 == 0, reviewDecision: "", headRefName: "da-\(number)", baseRefName: "main", ci: ci)
    }

    private static var mixed: PullRequestChecks {
        PullRequestChecks([
            pr(412, .success, "Fix the double charge on a gateway timeout, with a long title"), pr(89, .pending),
            pr(27, .none), pr(3, .failure),
        ])
    }

    private func card(_ checks: PullRequestChecks, size: CGSize, hugs: Bool = false, error: String? = nil) -> some View {
        PullRequestChecksContent(checks: checks, hasLoaded: true, error: error, size: size, hugs: hugs)
    }

    func testItFitsEveryPresetAndTheMinimum() {
        let many = PullRequestChecks((0..<14).map { Self.pr($0, $0 % 3 == 0 ? .failure : .success) })
        let cases: [(PullRequestChecks, String?)] = [
            (Self.mixed, nil), (many, nil), (PullRequestChecks([]), nil), (PullRequestChecks([]), "gh: not logged in to any host"),
        ]
        for (checks, error) in cases {
            for (name, size) in AgentWidgetSamples.sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) {
                    card(checks, size: size, error: error).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(checks.rows.count) pull requests spill out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(checks.rows.count) pull requests in \(name)")
            }
        }
    }

    func testItFitsAtEveryTextSize() {
        for scale in DMFitCheck.scales {
            for base in [CGSize(width: 160, height: 80), CGSize(width: 320, height: 320)] {
                let size = CGSize(width: base.width * scale, height: base.height * scale)
                let result = DMFitCheck.render(width: base.width, scale: scale) {
                    card(Self.mixed, size: size).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "spills out of \(base) at \(scale)")
            }
        }
    }

    func testItHugsOneRowPerPullRequestAndACapKeepsWhatFits() {
        func height(_ count: Int) -> CGFloat {
            let checks = PullRequestChecks((0..<count).map { Self.pr($0, .success) })
            let result = DMFitCheck.render(width: 360, scale: 1) { card(checks, size: CGSize(width: 360, height: 0), hugs: true) }
            XCTAssertEqual(result.spilledPixels, 0)
            return result.size.height
        }
        XCTAssertEqual(height(4) - height(1), 3 * (AgentWidgetMetrics.sessionRow + PullRequestChecksContent.rowSpacing), accuracy: 2)
        XCTAssertEqual(height(4), PullRequestChecksContent.chromeHeight + 4 * 44 + 3 * 4, accuracy: 6, "the reserved chrome is the drawn one")
        XCTAssertEqual(PullRequestChecksContent.shown(of: 4, boardHeight: 320), 4)
        XCTAssertEqual(PullRequestChecksContent.shown(of: 14, boardHeight: 320), 5)
        XCTAssertEqual(PullRequestChecksContent.shown(of: 14, boardHeight: 160), 1)
    }

    func testAPressOpensOnlyAWebAddress() {
        // Nothing to assert on the browser; the guard is what is checked.
        let odd = PullRequestChecks([PullRequest(
            number: 1, title: "Odd", repo: "acme/dash", url: "file:///etc/hosts", isDraft: false, reviewDecision: "",
            headRefName: "x", baseRefName: "main", ci: .failure)]).rows[0]
        XCTAssertFalse(URL(string: odd.url).map(PreviewURLPolicy.isWeb) ?? true)
        PullRequestChecksWidgetView.open(odd)
    }

    func testItsProviderOnlyNudgesTheStoreTheAppAlreadyKeeps() {
        let providers = AppWidgetProviders(
            usage: HarnessUsageStore(providers: []),
            stats: StatsStore(cli: { throw CancellationError() }, cache: nil, tickInterval: nil))
        XCTAssertNil(providers.prs)
        providers.refresh(WidgetRefreshKey(provider: "app/pull-request-checks", args: [:]), force: true)
        XCTAssertNotNil(AppHomeWidgets.catalogWidget("pull-request-checks"))
    }

    func testItRendersInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("pull-request-checks") {
            HStack(alignment: .top, spacing: 12) {
                card(Self.mixed, size: CGSize(width: 160, height: 80)).frame(width: 160, height: 80)
                card(PullRequestChecks([]), size: CGSize(width: 320, height: 160), error: "gh: not logged in").frame(width: 320, height: 160)
                card(Self.mixed, size: CGSize(width: 320, height: 160)).frame(width: 320, height: 160)
                card(Self.mixed, size: CGSize(width: 420, height: 0), hugs: true).frame(width: 420)
            }
        }
    }
}
