import Foundation

/// One scheduled task as a widget row says it: when it runs next and how
/// its last run ended. Only what `scheduled list` answers is in it.
public struct ScheduledTaskLine: Equatable, Sendable {
    public enum Level: Equatable, Sendable { case ok, warn, bad, running, none }

    public let next: String
    public let last: String
    public let level: Level

    public init(next: String, last: String, level: Level) {
        self.next = next
        self.last = last
        self.level = level
    }

    public static func make(_ task: ScheduledTask, lastRun: ScheduledRun?, now: Date) -> ScheduledTaskLine {
        ScheduledTaskLine(
            next: next(task, now: now), last: last(lastRun, now: now), level: level(lastRun?.status))
    }

    static func next(_ task: ScheduledTask, now: Date) -> String {
        if task.done { return "Done" }
        if task.paused { return "Paused" }
        guard let date = task.nextRunAt else { return "Not scheduled" }
        let seconds = Int(date.timeIntervalSince(now))
        switch seconds {
        case ..<0: return "Due"
        case ..<60: return "In under a minute"
        case ..<3600: return "In \(seconds / 60)m"
        case ..<86_400: return "In \(seconds / 3600)h"
        default: return "In \(seconds / 86_400)d"
        }
    }

    static func last(_ run: ScheduledRun?, now: Date) -> String {
        guard let run else { return "Never ran" }
        let word = run.status.text.prefix(1).uppercased() + run.status.text.dropFirst()
        if run.status == .running { return word }
        let age = AgentAge.short(since: run.endedAt ?? run.startedAt, now: now)
        return age == "now" ? "\(word) just now" : "\(word) \(age) ago"
    }

    static func level(_ status: ScheduledRunStatus?) -> Level {
        switch status {
        case .succeeded?: return .ok
        case .failed?, .timeout?, .error?: return .bad
        case .missed?, .skipped?: return .warn
        case .running?: return .running
        case .other?, nil: return .none
        }
    }
}

/// When a scheduled-tasks widget may ask the store to read again. The read
/// is `devmachine scheduled list`, one login per workspace, so a timer never
/// asks more than once a minute, whatever the widget's `every` says.
public enum ScheduledWidgetRefresh {
    public static let floor: TimeInterval = 60

    public static func isDue(attemptedAt: Date?, now: Date, force: Bool, anyMachineHeld: Bool) -> Bool {
        if force { return true }
        if anyMachineHeld { return false }
        guard let attemptedAt else { return true }
        return now.timeIntervalSince(attemptedAt) >= floor
    }
}
