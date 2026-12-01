import Foundation

/// Tokens across every coding agent with usage data: today, the last seven
/// days, per agent and per model. The usage store holds tokens and no
/// prices, so there is no cost here.
public struct AgentUsageSummary: Equatable, Sendable {
    /// What one coding agent's usage snapshot holds, as plain values.
    public struct Source: Equatable, Sendable {
        public let name: String
        public let today: Int64
        /// `yyyy-MM-dd` to tokens, however many days the agent reports.
        public let days: [String: Int64]
        public let models: [String: Int64]

        public init(name: String, today: Int64, days: [String: Int64], models: [String: Int64] = [:]) {
            self.name = name
            self.today = today
            self.days = days
            self.models = models
        }
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let name: String
        public let tokens: Int64
        public var id: String { name }
    }

    public static let windowDays = 7

    public let today: Int64
    public let week: Int64
    /// One row per agent, by its seven days, largest first.
    public let harnesses: [Row]
    /// One row per model over the same seven days, largest first; only the
    /// agents that report models are in it.
    public let models: [Row]

    /// The first of the seven days that end today, as a day key.
    public static func weekStart(today: Date, calendar: Calendar = .current) -> String {
        let start = calendar.date(byAdding: .day, value: -(windowDays - 1), to: calendar.startOfDay(for: today)) ?? today
        let parts = calendar.dateComponents([.year, .month, .day], from: start)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A day key sorts as its date, so the week is every key from
    /// `weekStart` on: an agent that reports a month still counts seven days.
    public static func make(_ sources: [Source], weekStart: String) -> AgentUsageSummary {
        var harnesses: [Row] = []
        var models: [String: Int64] = [:]
        for source in sources {
            let week = source.days.filter { $0.key >= weekStart }.values.reduce(0, +)
            harnesses.append(Row(name: source.name, tokens: week))
            for (model, tokens) in source.models { models[model, default: 0] += tokens }
        }
        return AgentUsageSummary(
            today: sources.map(\.today).reduce(0, +), week: harnesses.map(\.tokens).reduce(0, +),
            harnesses: sorted(harnesses),
            models: sorted(models.map { Row(name: $0.key, tokens: $0.value) }).filter { $0.tokens > 0 })
    }

    private static func sorted(_ rows: [Row]) -> [Row] {
        rows.sorted { ($1.tokens, $0.name) < ($0.tokens, $1.name) }
    }

    /// The rows under the two totals: agents when there is more than one,
    /// then models, cut to what the frame has room for.
    public func rows(limit: Int) -> [Row] {
        Array(((harnesses.count > 1 ? harnesses : []) + models).prefix(max(0, limit)))
    }
}
