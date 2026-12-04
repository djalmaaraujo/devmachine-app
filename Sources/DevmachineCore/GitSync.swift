import Foundation

/// The three things the Git tab does to a branch: pull, push and commit.
/// Each command names the repository itself, so it needs no folder, and
/// none of them rewrites history: the pull only fast-forwards and the push
/// is never forced.
public enum GitSync {
    public enum Action: String, Equatable, Sendable {
        case pull, push, commit

        public var title: String {
            switch self {
            case .pull: return "Pull"
            case .push: return "Push"
            case .commit: return "Commit"
            }
        }
    }

    /// Why an action cannot run on this snapshot; nil when it can.
    public static func block(_ action: Action, in snapshot: GitSnapshot) -> String? {
        switch action {
        case .commit:
            return snapshot.isDirty ? nil : "Nothing to commit"
        case .pull:
            return snapshot.upstream == nil ? "This branch follows no remote branch" : nil
        case .push:
            if snapshot.branch == nil { return "No branch is checked out" }
            if snapshot.upstream == nil {
                return "This branch follows no remote branch. Push it once from the terminal with --set-upstream."
            }
            return snapshot.ahead > 0 ? nil : "Nothing to push"
        }
    }

    public static func pullCommand(root: String) -> String {
        "\(quiet) git -C \(quote(root)) pull --ff-only"
    }

    public static func pushCommand(root: String) -> String {
        "\(quiet) git -C \(quote(root)) push"
    }

    /// Stages every change in the working tree, new files included, then
    /// commits. Nil for a message with nothing in it.
    public static func commitCommand(root: String, message: String) -> String? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let git = "git -C \(quote(root))"
        return "\(git) add -A && \(git) commit -m \(quote(text))"
    }

    // No terminal is attached, so a remote that asks for a password must
    // fail at once instead of waiting for an answer nobody can type.
    private static let quiet = "GIT_TERMINAL_PROMPT=0"

    private static func quote(_ value: String) -> String {
        RemoteCommands.shellSingleQuoted(value)
    }
}
