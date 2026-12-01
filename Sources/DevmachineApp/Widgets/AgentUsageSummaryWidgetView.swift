import SwiftUI
import DevmachineCore
import HarnessUsageKit

/// The numbers-only companion of the usage card: tokens today and over
/// seven days across every coding agent, then per agent and per model.
struct AgentUsageSummaryWidgetView: View {
    let size: CGSize
    @EnvironmentObject private var usage: HarnessUsageStore
    @Environment(\.harnessSettingsFacade) private var facade

    var body: some View {
        AgentUsageSummaryContent(state: Self.state(usage.states) { id in
            facade.descriptor(for: HarnessID(rawValue: id))?.shortTitle ?? id
        }, size: size)
    }

    static func state(_ states: [HarnessUsageState], now: Date = Date(), title: (String) -> String) -> AgentUsageSummaryContent.State {
        let sources = states.compactMap { state -> AgentUsageSummary.Source? in
            guard let stats = state.snapshot?.stats else { return nil }
            return AgentUsageSummary.Source(
                name: title(state.harnessID), today: stats.todayTokens,
                days: Dictionary(stats.dailyTotals.map { ($0.date, $0.tokens) }) { first, _ in first },
                models: Dictionary(stats.modelTotals.map { ($0.model, $0.tokens) }) { first, _ in first })
        }
        if !sources.isEmpty {
            return .summary(AgentUsageSummary.make(sources, weekStart: AgentUsageSummary.weekStart(today: now)))
        }
        if states.isEmpty { return .off }
        return states.contains { $0.showsSkeleton || $0.isLoading } ? .loading : .empty
    }
}

struct AgentUsageSummaryContent: View {
    enum State: Equatable {
        case summary(AgentUsageSummary)
        case loading
        /// The agents answered, and none reports tokens.
        case empty
        /// No coding agent with usage is turned on.
        case off
    }

    let state: State
    let size: CGSize
    @Environment(\.dmMetrics) private var m

    static let title = "Agent tokens"
    static let rowHeight: CGFloat = 18
    /// The card's padding, its title row and the two totals, in points at 100%.
    static let chromeHeight: CGFloat = 96

    static func rowLimit(boardHeight: CGFloat) -> Int {
        max(0, Int(((boardHeight - chromeHeight) / rowHeight).rounded(.down)))
    }

    static func message(_ state: State) -> String? {
        switch state {
        case .summary: return nil
        case .loading: return "Reading usage…"
        case .empty: return "No token counts yet"
        case .off: return "No coding agent with usage is on"
        }
    }

    var body: some View {
        AgentWidgetCard(icon: "sum", title: Self.title) {
            if case let .summary(summary) = state {
                totals(summary)
                let rows = summary.rows(limit: Self.rowLimit(boardHeight: size.height / m.pt(1)))
                if !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(rows) { row in line(row) }
                    }
                }
            } else {
                Text(verbatim: Self.message(state) ?? "")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(2)
            }
        }
    }

    private func totals(_ summary: AgentUsageSummary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: m.space.lg) {
            total("Today", summary.today)
            total("7 days", summary.week)
            Spacer(minLength: 0)
        }
    }

    private func total(_ label: String, _ tokens: Int64) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: UsageFormat.tokens(tokens))
                .font(.dm(17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(verbatim: label)
                .font(.dm(10, weight: .medium))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(label): \(UsageFormat.tokens(tokens)) tokens"))
    }

    private func line(_ row: AgentUsageSummary.Row) -> some View {
        HStack(spacing: m.space.sm) {
            Text(verbatim: row.name)
                .font(.dm(11))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: m.space.xs)
            Text(verbatim: UsageFormat.tokens(row.tokens))
                .font(.dm(11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.dmInk)
                .fixedSize()
        }
        .frame(height: m.pt(Self.rowHeight))
    }
}
