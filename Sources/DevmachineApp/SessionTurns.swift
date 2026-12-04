import SwiftUI

/// Which sessions finished a turn the person has not looked at yet: the
/// agent was at work, stopped, and the session was not the open one. The
/// floating sidebar marks those rows Done until they are opened.
struct SessionTurns: Equatable {
    /// How long a session must stay quiet before its turn counts as over.
    /// A working agent reads idle between bursts of output, so a shorter
    /// wait flips the row between Running and Done on every poll.
    static let quietSeconds: TimeInterval = 12

    private var quietSince: [String: Date] = [:]
    private var selected: [String: Bool] = [:]
    /// Sessions at work, held through short pauses.
    private(set) var running: Set<String> = []
    private(set) var ended: Set<String> = []

    /// `key` names a session; `selected` is whether it is the open one.
    mutating func observe(_ key: String, busy now: Bool, selected isOpen: Bool, at date: Date = Date()) {
        selected[key] = isOpen
        if now {
            running.insert(key)
            quietSince[key] = nil
            ended.remove(key)
        } else if running.contains(key), quietSince[key] == nil {
            quietSince[key] = date
        }
        settle(at: date)
    }

    /// Ends the turn of every session that stayed quiet long enough.
    mutating func settle(at date: Date = Date()) {
        for (key, since) in quietSince where date.timeIntervalSince(since) >= Self.quietSeconds {
            quietSince[key] = nil
            running.remove(key)
            if selected[key] != true { ended.insert(key) }
        }
    }

    /// Whether a session is waiting out its quiet time.
    var hasPending: Bool { !quietSince.isEmpty }

    mutating func markSeen(_ key: String) {
        selected[key] = true
        ended.remove(key)
    }

    mutating func markLeft(_ key: String) {
        selected[key] = false
    }

    static func key(alias: String, session: String) -> String { "\(alias)/\(session)" }
}

@MainActor
@Observable
final class SessionTurnTracker {
    static let shared = SessionTurnTracker()

    private(set) var turns = SessionTurns()
    @ObservationIgnored private var settling: Task<Void, Never>?

    func observe(_ key: String, busy: Bool, selected: Bool) {
        var next = turns
        next.observe(key, busy: busy, selected: selected)
        // Rows report on every poll: publish only what changed.
        if next != turns { turns = next }
        scheduleSettle()
    }

    func markSeen(_ key: String) {
        var next = turns
        next.markSeen(key)
        if next != turns { turns = next }
    }

    func markLeft(_ key: String) {
        var next = turns
        next.markLeft(key)
        if next != turns { turns = next }
    }

    private func scheduleSettle() {
        guard turns.hasPending, settling == nil else { return }
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(SessionTurns.quietSeconds / 4))
            guard let self else { return }
            self.settling = nil
            var next = self.turns
            next.settle()
            if next != self.turns { self.turns = next }
            self.scheduleSettle()
        }
    }
}
