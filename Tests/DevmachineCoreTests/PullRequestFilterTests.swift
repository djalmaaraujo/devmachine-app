import XCTest
@testable import DevmachineCore

final class PullRequestFilterTests: XCTestCase {
    private func pr(
        _ number: Int, _ title: String = "Title", repo: String = "acme/dash", draft: Bool = false,
        review: String = "REVIEW_REQUIRED", branch: String = "work", ci: CIState = .success
    ) -> PullRequest {
        PullRequest(
            number: number, title: title, repo: repo, url: "https://example.com/\(number)", isDraft: draft,
            reviewDecision: review, headRefName: branch, baseRefName: "main", ci: ci)
    }

    private func numbers(_ all: [PullRequest], _ filter: PullRequestFilter, _ query: String = "") -> [Int] {
        PullRequestFilter.rows(all, filter: filter, query: query).map(\.number)
    }

    func testOpenLeavesDraftsOut() {
        let all = [pr(1), pr(2, draft: true), pr(3, review: "APPROVED")]
        XCTAssertEqual(numbers(all, .open), [1, 3])
    }

    func testDraftsListsOnlyDrafts() {
        let all = [pr(1), pr(2, draft: true), pr(3, draft: true, ci: .failure)]
        XCTAssertEqual(numbers(all, .drafts), [2, 3])
    }

    func testNeedsReviewIsWhatNobodyDecidedOn() {
        let all = [
            pr(1, review: "REVIEW_REQUIRED"), pr(2, review: ""), pr(3, review: "APPROVED"),
            pr(4, review: "CHANGES_REQUESTED"), pr(5, draft: true, review: "REVIEW_REQUIRED"),
        ]
        XCTAssertEqual(numbers(all, .needsReview), [1, 2])
    }

    func testFailingChecksCountsDraftsAndLeavesRunningOnesOut() {
        let all = [pr(1, ci: .failure), pr(2, ci: .pending), pr(3, draft: true, ci: .failure), pr(4, ci: .none)]
        XCTAssertEqual(numbers(all, .failing), [1, 3])
    }

    func testTheQueryReadsTitleRepositoryBranchAndNumber() {
        let all = [
            pr(412, "Fix double-charge", repo: "acme/api", branch: "fix-charge-retry"),
            pr(89, "Lazy-load the hero video", repo: "acme/web", branch: "hero-lazy-load"),
            pr(41, "Bump the key rotation", repo: "beta/api", branch: "rotate"),
        ]
        XCTAssertEqual(numbers(all, .open, "HERO"), [89])
        XCTAssertEqual(numbers(all, .open, "acme/"), [412, 89])
        XCTAssertEqual(numbers(all, .open, "retry"), [412])
        XCTAssertEqual(numbers(all, .open, "#41"), [412, 41])
        XCTAssertEqual(numbers(all, .open, "#412"), [412])
        XCTAssertEqual(numbers(all, .open, "nothing here"), [])
    }

    func testABlankQueryFindsAllAndTheQueryStaysInsideTheFilter() {
        let all = [pr(1, "Alpha"), pr(2, "Alpha draft", draft: true)]
        XCTAssertEqual(numbers(all, .open, "  \n"), [1])
        XCTAssertEqual(numbers(all, .open, " alpha "), [1])
        XCTAssertEqual(numbers(all, .drafts, "alpha"), [2])
    }

    func testTheOrderGivenIsKept() {
        let all = [pr(3), pr(1), pr(2)]
        XCTAssertEqual(numbers(all, .open), [3, 1, 2])
    }
}
