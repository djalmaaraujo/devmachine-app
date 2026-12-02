import AppKit
import DevmachineCore
import SwiftUI

/// The open pull requests by the state of their checks. It reads `PRStore`,
/// which the menu bar already keeps fresh: the widget opens no connection.
struct PullRequestChecksWidgetView: View {
    let size: CGSize
    var hugs = false
    @EnvironmentObject private var store: PRStore

    var body: some View {
        PullRequestChecksContent(
            checks: PullRequestChecks(store.forest.map(\.pr)), hasLoaded: !store.showsSkeleton, error: store.errorText,
            size: size, hugs: hugs, onOpen: Self.open)
    }

    /// A pull request's page, in the default browser, and only a web address.
    static func open(_ row: PullRequestChecks.Row) {
        guard let url = URL(string: row.url), PreviewURLPolicy.isWeb(url) else { return }
        NSWorkspace.shared.open(url)
    }
}

enum PullRequestCheckLook {
    static func color(_ state: CIState) -> Color {
        switch state {
        case .failure: return Color.dmDanger
        case .pending: return Color.dmCaution
        case .success: return Color.dmSuccess
        case .none: return Color.dmMuted
        }
    }

    /// A shape per state, so a row reads without its colour.
    static func symbol(_ state: CIState) -> String {
        switch state {
        case .failure: return "xmark.octagon.fill"
        case .pending: return "clock.fill"
        case .success: return "checkmark.circle.fill"
        case .none: return "circle.dashed"
        }
    }
}

struct PullRequestChecksContent: View {
    let checks: PullRequestChecks
    let hasLoaded: Bool
    var error: String?
    let size: CGSize
    var hugs = false
    var onOpen: (PullRequestChecks.Row) -> Void = { _ in }
    @Environment(\.dmMetrics) private var m

    static let title = "Pull request checks"
    static let rowSpacing: CGFloat = 4
    /// The card's padding, its title row and the counts line, in points at 100%.
    static let chromeHeight: CGFloat = 60

    static func shown(of count: Int, boardHeight: CGFloat) -> Int {
        AgentRowFit.shown(
            of: count, rowHeight: Double(AgentWidgetMetrics.sessionRow), spacing: Double(rowSpacing),
            in: Double(boardHeight - chromeHeight), moreLine: Double(AgentWidgetMetrics.moreLine))
    }

    var body: some View {
        let showsRows = AgentWidgetDensity.showsRows(width: size.width / m.pt(1), height: size.height / m.pt(1), hugs: hugs)
        AgentWidgetCard(
            icon: "checklist", title: Self.title, detail: checks.rows.isEmpty ? nil : "\(checks.rows.count)", hugs: hugs
        ) {
            if checks.rows.isEmpty {
                message
            } else if !showsRows {
                summary
            } else {
                list
            }
        }
    }

    @ViewBuilder private var message: some View {
        if let error {
            Text(verbatim: "Could not read the pull requests: \(error)")
                .font(.dm(11))
                .foregroundStyle(Color.dmDanger)
                .lineLimit(hugs ? 4 : 2)
        } else {
            Text(verbatim: hasLoaded ? "No open pull request" : "Reading the pull requests…")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(2)
        }
    }

    /// One line in a frame too small for a row to be a touch target: a
    /// press opens the pull request that most needs a look.
    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
            Image(systemName: PullRequestCheckLook.symbol(checks.worst))
                .font(.dm(12))
                .foregroundStyle(PullRequestCheckLook.color(checks.worst))
                .accessibilityHidden(true)
            Text(verbatim: checks.summary)
                .font(.dm(11, weight: .medium))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { if let first = checks.rows.first { onOpen(first) } }
    }

    @ViewBuilder private var list: some View {
        let shown = hugs ? checks.rows.count : Self.shown(of: checks.rows.count, boardHeight: size.height / m.pt(1))
        VStack(alignment: .leading, spacing: m.pt(Self.rowSpacing)) {
            Text(verbatim: checks.counts)
                .font(.dm(11))
                .monospacedDigit()
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(height: m.pt(16), alignment: .leading)
            ForEach(checks.rows.prefix(shown)) { row in line(row) }
            if shown < checks.rows.count {
                Text(verbatim: "+\(checks.rows.count - shown) more")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .frame(maxWidth: .infinity, minHeight: m.pt(AgentWidgetMetrics.moreLine), alignment: .leading)
            }
        }
    }

    private func line(_ row: PullRequestChecks.Row) -> some View {
        Button {
            onOpen(row)
        } label: {
            HStack(spacing: m.space.sm) {
                Image(systemName: PullRequestCheckLook.symbol(row.checks))
                    .font(.dm(12))
                    .foregroundStyle(PullRequestCheckLook.color(row.checks))
                    .frame(width: m.pt(18))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: row.title)
                        .font(.dm(12, weight: .semibold))
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                    Text(verbatim: "\(row.repo) #\(row.number)\(row.isDraft ? " · draft" : "")")
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: m.space.xs)
                Text(verbatim: PullRequestChecks.words(row.checks))
                    .font(.dm(11, weight: .medium))
                    .foregroundStyle(row.checks == .none ? Color.dmMuted : Color.dmInk)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, m.space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: m.pt(AgentWidgetMetrics.sessionRow))
            .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(row.title), \(row.repo) number \(row.number), checks \(PullRequestChecks.words(row.checks).lowercased())"))
    }
}
