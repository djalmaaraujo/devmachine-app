import Foundation

/// The open pull requests as the checks widget draws them: by the state of
/// their checks, the ones that need a look first.
public struct PullRequestChecks: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String
        public let number: Int
        public let title: String
        public let repo: String
        public let url: String
        public let checks: CIState
        public let isDraft: Bool
    }

    public let rows: [Row]
    public let failing: Int
    public let running: Int
    public let passing: Int
    public let without: Int

    /// Failing, then running, then none, then passing. A pull request with
    /// no checks is not a passing one, so it comes before them.
    static func order(_ state: CIState) -> Int {
        switch state {
        case .failure: return 0
        case .pending: return 1
        case .none: return 2
        case .success: return 3
        }
    }

    /// The list's own order holds inside a state.
    public init(_ pullRequests: [PullRequest]) {
        rows = pullRequests.enumerated()
            .sorted { first, second in
                let one = Self.order(first.element.ci)
                let two = Self.order(second.element.ci)
                return one != two ? one < two : first.offset < second.offset
            }
            .map { _, pr in
                Row(id: pr.id, number: pr.number, title: pr.title, repo: pr.repo, url: pr.url, checks: pr.ci, isDraft: pr.isDraft)
            }
        failing = pullRequests.filter { $0.ci == .failure }.count
        running = pullRequests.filter { $0.ci == .pending }.count
        passing = pullRequests.filter { $0.ci == .success }.count
        without = pullRequests.filter { $0.ci == .none }.count
    }

    public static func words(_ state: CIState) -> String {
        switch state {
        case .failure: return "Failing"
        case .pending: return "Running"
        case .success: return "Passing"
        case .none: return "No checks"
        }
    }

    /// "2 failing · 1 running · 5 passing": only the states some pull
    /// request is in, the worst first.
    public var counts: String {
        [(failing, "failing"), (running, "running"), (without, "no checks"), (passing, "passing")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    /// One line for a frame too small for rows: what needs a look, or that
    /// nothing does.
    public var summary: String {
        if rows.isEmpty { return "No open pull request" }
        if failing > 0 { return "\(failing) of \(rows.count) failing" }
        if running > 0 { return "\(running) of \(rows.count) running" }
        if passing == rows.count { return rows.count == 1 ? "1 pull request passing" : "All \(rows.count) passing" }
        return counts
    }

    /// The state the small frame is about, for its symbol.
    public var worst: CIState {
        if failing > 0 { return .failure }
        if running > 0 { return .pending }
        if !rows.isEmpty, passing == rows.count { return .success }
        return .none
    }
}
