import Foundation

/// What opening the Operator session does. With coding harnesses on this
/// Mac, every start asks which one to run, the last answer selected. A
/// session that already runs is only shown: a line typed into it would land
/// in whatever program it is running.
/// How a request made elsewhere in the app reaches the Operator.
public enum OperatorAsk: Equatable, Sendable {
    /// The Operator is up: the request is typed at its prompt, not sent, so
    /// nothing lands in the middle of what it is doing.
    case type
    /// It starts on the program saved for it, already asking.
    case start(SessionLaunchChoice)
    /// No program can take a first message: the request goes to the
    /// clipboard and the Operator opens the way it always does.
    case copy

    public static func plan(isRunning: Bool, saved: SessionLaunchChoice?, installed: [HarnessID]) -> OperatorAsk {
        if isRunning { return .type }
        if case let .harness(id)? = saved, installed.contains(id), HarnessPrompt.positional.contains(id) {
            return .start(.harness(id))
        }
        return .copy
    }
}

public enum OperatorLaunch: Equatable, Sendable {
    case attach
    case choose([HarnessID], last: SessionLaunchChoice?)
    case start(SessionLaunchChoice)

    /// `installed` is every harness whose CLI is on this Mac, turned on in
    /// Settings or not: the chooser is how people find out what they have.
    /// With none installed the terminal opens and nothing is remembered, so
    /// the chooser still shows once a harness is installed.
    public static func plan(
        isRunning: Bool, saved: SessionLaunchChoice?, installed: [HarnessID]
    ) -> OperatorLaunch {
        if isRunning { return .attach }
        return installed.isEmpty ? .start(.terminal) : .choose(installed, last: saved)
    }
}
