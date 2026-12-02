import XCTest
@testable import DevmachineCore

final class PullRequestChecksTests: XCTestCase {
    private func pr(_ number: Int, _ ci: CIState, draft: Bool = false) -> PullRequest {
        PullRequest(
            number: number, title: "Change \(number)", repo: "acme/dash", url: "https://example.com/acme/dash/pull/\(number)",
            isDraft: draft, reviewDecision: "", headRefName: "da-\(number)", baseRefName: "main", ci: ci)
    }

    func testFailingComesFirstThenRunningThenNoneThenPassing() {
        let checks = PullRequestChecks([pr(1, .success), pr(2, .none), pr(3, .pending), pr(4, .failure), pr(5, .success), pr(6, .failure)])
        XCTAssertEqual(checks.rows.map(\.number), [4, 6, 3, 2, 1, 5], "the list's own order holds inside a state")
        XCTAssertEqual([checks.failing, checks.running, checks.without, checks.passing], [2, 1, 1, 2])
        XCTAssertEqual(checks.counts, "2 failing · 1 running · 1 no checks · 2 passing")
        XCTAssertEqual(checks.summary, "2 of 6 failing")
        XCTAssertEqual(checks.worst, .failure)
    }

    func testTheSummarySaysWhatNeedsALookOrThatNothingDoes() {
        XCTAssertEqual(PullRequestChecks([]).summary, "No open pull request")
        XCTAssertEqual(PullRequestChecks([]).counts, "")
        XCTAssertEqual(PullRequestChecks([]).worst, .none)
        XCTAssertEqual(PullRequestChecks([pr(1, .success)]).summary, "1 pull request passing")
        XCTAssertEqual(PullRequestChecks([pr(1, .success), pr(2, .success)]).summary, "All 2 passing")
        XCTAssertEqual(PullRequestChecks([pr(1, .success), pr(2, .success)]).worst, .success)
        XCTAssertEqual(PullRequestChecks([pr(1, .success), pr(2, .pending)]).summary, "1 of 2 running")
        XCTAssertEqual(PullRequestChecks([pr(1, .success), pr(2, .pending)]).worst, .pending)
        let unchecked = PullRequestChecks([pr(1, .success), pr(2, .none)])
        XCTAssertEqual(unchecked.summary, "1 no checks · 1 passing", "no checks is not passing")
        XCTAssertEqual(unchecked.worst, .none)
    }

    func testARowCarriesWhatAPressOpens() {
        let row = PullRequestChecks([pr(7, .failure, draft: true)]).rows[0]
        XCTAssertEqual(row.id, "acme/dash#7")
        XCTAssertEqual(row.url, "https://example.com/acme/dash/pull/7")
        XCTAssertTrue(row.isDraft)
        XCTAssertEqual(PullRequestChecks.words(row.checks), "Failing")
        XCTAssertEqual([CIState.pending, .success, .none].map(PullRequestChecks.words), ["Running", "Passing", "No checks"])
    }
}
