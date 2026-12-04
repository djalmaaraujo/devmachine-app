import SwiftUI

/// Which sessions finished a turn the person has not looked at yet: the
/// agent was at work, stopped, and the session was not the open one. The
/// floating sidebar marks those rows Done until they are opened.
struct SessionTurns: Equatable {
    private var busy: [String: Bool] = [:]
    private(set) var ended: Set<String> = []

    /// `key` names a session; `selected` is whether it is the open one.
    mutating func observe(_ key: String, busy now: Bool, selected: Bool) {
        let was = busy[key] ?? false
        busy[key] = now
        if now {
            ended.remove(key)
        } else if was && !selected {
            ended.insert(key)
        }
    }

    mutating func markSeen(_ key: String) {
        ended.remove(key)
    }

    static func key(alias: String, session: String) -> String { "\(alias)/\(session)" }
}

@MainActor
@Observable
final class SessionTurnTracker {
    static let shared = SessionTurnTracker()

    private(set) var turns = SessionTurns()

    func observe(_ key: String, busy: Bool, selected: Bool) {
        var next = turns
        next.observe(key, busy: busy, selected: selected)
        // Rows report on every poll: publish only what changed.
        if next != turns { turns = next }
    }

    func markSeen(_ key: String) {
        guard turns.ended.contains(key) else { return }
        turns.markSeen(key)
    }
}
