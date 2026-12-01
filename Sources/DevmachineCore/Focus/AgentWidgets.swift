import Foundation

/// Whether an answer to a coding agent's menu goes out on one tap. Home also
/// lives on a touch display, where a stray touch must never let an agent run
/// something: only an option that plainly refuses, or the one that opens a
/// text input, is sent at once. Everything else needs a second tap on
/// Confirm, because the screen's text cannot prove an option is harmless.
public enum AnswerConfirm {
    public enum Need: Equatable, Sendable {
        case none
        /// `grants` is true when the option reads as letting the agent go on.
        case confirm(grants: Bool)
    }

    static let refusals = [
        "no", "cancel", "deny", "reject", "decline", "don't", "do not", "stop", "skip", "keep planning", "not now",
        "abort", "dismiss", "never",
    ]
    /// A refusal that still names something to do ("No, delete it anyway")
    /// is not a plain refusal.
    static let actions = [
        "yes", "allow", "approve", "accept", "always", "proceed", "run", "execute", "delete", "remove", "force",
        "overwrite", "push", "deploy", "install", "anyway", "continue", "grant", "trust",
    ]
    static let grants = [
        "yes", "allow", "approve", "accept", "always", "proceed", "run", "continue", "ok", "okay", "trust", "grant",
        "confirm", "go ahead", "execute",
    ]
    static let permissionWords = [
        "do you want to", "allow", "permission", "proceed", "approve", "run this", "bash command", "make this edit",
        "would you like to",
    ]

    public static func need(for option: AgentAsk.Option, in ask: AgentAsk) -> Need {
        if ask.freeTextOption == option { return .none }
        let label = normalized(option.label)
        if starts(label, withAnyOf: refusals), !containsWord(label, anyOf: actions) { return .none }
        let asked = normalized(ask.question + " " + ask.context)
        let grants = starts(label, withAnyOf: Self.grants) || permissionWords.contains { asked.contains($0) }
        return .confirm(grants: grants)
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The label starts with the phrase as whole words: "no" matches "No,
    /// keep it" and never "Node 22".
    private static func starts(_ label: String, withAnyOf phrases: [String]) -> Bool {
        phrases.contains { phrase in
            guard label.hasPrefix(phrase) else { return false }
            guard let next = label.dropFirst(phrase.count).first else { return true }
            return !next.isLetter && !next.isNumber
        }
    }

    private static func containsWord(_ label: String, anyOf words: [String]) -> Bool {
        let found = Set(label.split { !$0.isLetter && $0 != "'" }.map(String.init))
        return words.contains { found.contains($0) }
    }
}

/// An answer that waits for its Confirm tap. It names the card by its id,
/// which carries the screen's text: once the session asks something else the
/// armed answer matches nothing.
public struct ArmedAnswer: Equatable, Sendable {
    /// A second touch this soon is the same touch bouncing, not a decision.
    public static let settle: TimeInterval = 0.6
    public static let expires: TimeInterval = 8

    public let card: String
    public let option: Int
    public let at: Date

    public init(card: String, option: Int, at: Date) {
        self.card = card
        self.option = option
        self.at = at
    }

    public func isLive(at date: Date) -> Bool {
        date.timeIntervalSince(at) <= Self.expires
    }

    public func confirms(card: String, option: Int, at date: Date) -> Bool {
        let age = date.timeIntervalSince(at)
        return card == self.card && option == self.option && age >= Self.settle && age <= Self.expires
    }
}

public enum AnswerTap {
    public enum Outcome: Equatable, Sendable {
        case send
        case arm(ArmedAnswer)
    }

    /// The first tap on an option: sent when it needs no confirm, armed
    /// otherwise. A tap on the option already armed keeps it armed from its
    /// first tap, so tapping the same spot twice never confirms.
    public static func option(
        _ option: AgentAsk.Option, card: String, ask: AgentAsk, armed: ArmedAnswer?, at date: Date
    ) -> Outcome {
        guard case .confirm = AnswerConfirm.need(for: option, in: ask) else { return .send }
        if let armed, armed.card == card, armed.option == option.number, armed.isLive(at: date) { return .arm(armed) }
        return .arm(ArmedAnswer(card: card, option: option.number, at: date))
    }
}

/// One widget's hold on a reader that counts its viewers. `set` answers what
/// to do only when the hold changes, so every begin has exactly one end
/// however often the view appears, hides or turns its page.
public struct ViewerLease: Equatable, Sendable {
    public enum Change: Equatable, Sendable { case begin, end }

    public private(set) var isHeld = false

    public init() {}

    public mutating func set(_ wanted: Bool) -> Change? {
        guard wanted != isHeld else { return nil }
        isHeld = wanted
        return wanted ? .begin : .end
    }

    /// A widget reads only while it is drawn on the Home page in front. The
    /// unseen copy the canvas keeps to measure a widget never reads.
    public static func wants(isCurrentPage: Bool, isShown: Bool, isMeasureCopy: Bool) -> Bool {
        isCurrentPage && isShown && !isMeasureCopy
    }
}

/// A session's state as the agent widgets name it.
public enum AgentStateKind: Int, CaseIterable, Comparable, Sendable {
    case waiting, working, ended, idle

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(_ state: AgentScreenState) {
        switch state {
        case let .asking(ask): self = ask.needsPerson ? .waiting : .ended
        case .working: self = .working
        case .idle: self = .idle
        }
    }

    public var title: String {
        switch self {
        case .waiting: return "Waiting for you"
        case .working: return "Working"
        case .ended: return "Turn ended"
        case .idle: return "Idle"
        }
    }

    public var countWord: String {
        switch self {
        case .waiting: return "waiting"
        case .working: return "working"
        case .ended: return "ended"
        case .idle: return "idle"
        }
    }
}

public struct AgentStateCounts: Equatable, Sendable {
    public private(set) var byKind: [AgentStateKind: Int] = [:]

    public init(_ states: [AgentScreenState]) {
        for state in states { byKind[AgentStateKind(state), default: 0] += 1 }
    }

    public func count(_ kind: AgentStateKind) -> Int { byKind[kind] ?? 0 }

    public var total: Int { byKind.values.reduce(0, +) }

    /// The kinds that have a session, in the order the rows are listed.
    public var shown: [AgentStateKind] { AgentStateKind.allCases.filter { count($0) > 0 } }

    /// "2 waiting · 1 working", for the one line a small frame has.
    public var line: String {
        shown.map { "\(count($0)) \($0.countWord)" }.joined(separator: " · ")
    }

    /// What a session row says under its name: the spinner's own words while
    /// it works, the state's name otherwise.
    public static func detail(of state: AgentScreenState) -> String {
        if case let .working(status) = state, !status.trimmingCharacters(in: .whitespaces).isEmpty { return status }
        return AgentStateKind(state).title
    }
}

/// How many rows of a fixed height a capped widget draws, keeping one line
/// for "+N more" when some are left out.
public enum AgentRowFit {
    public static func shown(of count: Int, rowHeight: Double, spacing: Double, in height: Double, moreLine: Double) -> Int {
        guard count > 0, rowHeight > 0 else { return 0 }
        let all = Double(count) * rowHeight + Double(count - 1) * spacing
        if all <= height { return count }
        let room = height - moreLine - spacing
        return max(0, min(count, Int(((room + spacing) / (rowHeight + spacing)).rounded(.down))))
    }
}

/// How long something has waited, in the few characters a row has.
public enum AgentAge {
    public static func short(since start: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(seconds / 60)m"
        case ..<86_400: return "\(seconds / 3600)h"
        default: return "\(seconds / 86_400)d"
        }
    }
}

/// What an approvals row says a session asks: the question of a menu, or
/// the last paragraph of a turn that ended on a question.
public enum AgentAskCopy {
    public static func asked(_ ask: AgentAsk) -> String {
        let question = ask.question.trimmingCharacters(in: .whitespacesAndNewlines)
        if !question.isEmpty { return question }
        let paragraphs = ask.context.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return paragraphs.last ?? ""
    }
}

/// Under these sizes (points at 100%) an agent widget says one line instead
/// of listing rows: a row with its 44 pt targets does not fit.
public enum AgentWidgetDensity {
    public static let rowsMinHeight: Double = 132
    public static let rowsMinWidth: Double = 200

    public static func showsRows(width: Double, height: Double, hugs: Bool) -> Bool {
        width >= rowsMinWidth && (hugs || height >= rowsMinHeight)
    }
}
