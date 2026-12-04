import Foundation

/// The lists the Pull requests page offers over the open pull requests.
public enum PullRequestFilter: String, CaseIterable, Sendable {
    case open, needsReview, drafts, failing

    public var title: String {
        switch self {
        case .open: return "Open"
        case .needsReview: return "Needs review"
        case .drafts: return "Drafts"
        case .failing: return "Failing checks"
        }
    }

    /// A draft is not ready to merge or to review, so only Drafts and
    /// Failing checks list it. Needs review is what nobody has decided on
    /// yet: approved and changes requested have their answer.
    public func includes(_ pr: PullRequest) -> Bool {
        switch self {
        case .open: return !pr.isDraft
        case .needsReview:
            guard !pr.isDraft else { return false }
            switch ReviewState(decision: pr.reviewDecision) {
            case .required, .none: return true
            case .approved, .changesRequested: return false
            }
        case .drafts: return pr.isDraft
        case .failing: return pr.ci == .failure
        }
    }

    /// The pull requests of `filter` that `query` finds, in the order given.
    /// The query is read in the title, the repository, the branch and the
    /// number (`412` or `#412`), with no regard to case; an empty one finds all.
    public static func rows(_ all: [PullRequest], filter: PullRequestFilter, query: String = "") -> [PullRequest] {
        let listed = all.filter(filter.includes)
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return listed }
        return listed.filter { pr in
            [pr.title, pr.repo, pr.headRefName, "#\(pr.number)"]
                .contains { $0.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}
