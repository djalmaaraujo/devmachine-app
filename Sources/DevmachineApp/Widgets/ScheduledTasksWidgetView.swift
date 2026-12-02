import SwiftUI
import DevmachineCore

/// One task of the scheduled-tasks widget, as plain values.
struct ScheduledWidgetRow: Identifiable, Equatable {
    let id: String
    let name: String
    let workspace: String
    let line: ScheduledTaskLine

    @MainActor
    static func rows(_ store: ScheduledStore, now: Date = Date()) -> [ScheduledWidgetRow] {
        store.rows.map { row in
            ScheduledWidgetRow(
                id: row.id, name: row.task.name, workspace: row.workspace.name,
                line: ScheduledTaskLine.make(row.task, lastRun: store.lastRun(row), now: now))
        }
    }
}

struct ScheduledTasksWidgetView: View {
    let size: CGSize
    var hugs = false
    @ObservedObject private var store = ScheduledStore.shared
    @EnvironmentObject private var model: AppModel
    @Environment(\.isDetachedWindow) private var detached

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ScheduledTasksContent(
                rows: ScheduledWidgetRow.rows(store, now: context.date),
                hasLoaded: store.hasLoaded, error: store.loadError, size: size, hugs: hugs,
                onOpen: { id in open(id) })
        }
    }

    private func open(_ id: String?) {
        if let id { store.selectedID = id }
        AgentWidgetOpen.page(.scheduled, in: model, detached: detached)
    }
}

extension ScheduledTaskLine.Level {
    var color: Color {
        switch self {
        case .ok: return Color.dmSuccess
        case .warn: return Color.dmWarning
        case .bad: return Color.dmDanger
        case .running: return Color.dmInfo
        case .none: return Color.dmMuted
        }
    }

    /// A shape per result, so a row reads without its colour.
    var symbol: String {
        switch self {
        case .ok: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .bad: return "xmark.octagon.fill"
        case .running: return "bolt.fill"
        case .none: return "circle.dashed"
        }
    }
}

struct ScheduledTasksContent: View {
    let rows: [ScheduledWidgetRow]
    let hasLoaded: Bool
    var error: String?
    let size: CGSize
    var hugs = false
    /// A task's id, or nil for Schedule itself.
    var onOpen: (String?) -> Void = { _ in }
    @Environment(\.dmMetrics) private var m

    static let title = "Scheduled tasks"
    static let rowSpacing: CGFloat = 4
    /// The card's padding and its title row, in points at 100%.
    static let chromeHeight: CGFloat = 40

    static func shown(of count: Int, boardHeight: CGFloat) -> Int {
        AgentRowFit.shown(
            of: count, rowHeight: Double(AgentWidgetMetrics.sessionRow), spacing: Double(rowSpacing),
            in: Double(boardHeight - chromeHeight), moreLine: Double(AgentWidgetMetrics.moreLine))
    }

    static func summary(_ rows: [ScheduledWidgetRow]) -> String {
        guard let first = rows.first else { return "" }
        return "\(first.name): \(first.line.next.prefix(1).lowercased() + first.line.next.dropFirst())"
    }

    var body: some View {
        let showsRows = AgentWidgetDensity.showsRows(width: size.width / m.pt(1), height: size.height / m.pt(1), hugs: hugs)
        AgentWidgetCard(
            icon: "calendar.badge.clock", title: Self.title, detail: rows.isEmpty ? nil : "\(rows.count)", hugs: hugs,
            onTitle: { onOpen(nil) }
        ) {
            if rows.isEmpty {
                message
            } else if !showsRows {
                Text(verbatim: Self.summary(rows))
                    .font(.dm(11))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { onOpen(nil) }
            } else {
                list
            }
        }
    }

    @ViewBuilder private var message: some View {
        if let error {
            Text(verbatim: "Could not read the tasks: \(error)")
                .font(.dm(11))
                .foregroundStyle(Color.dmDanger)
                .lineLimit(hugs ? 4 : 2)
        } else {
            Text(verbatim: hasLoaded ? "No scheduled task" : "Reading the tasks…")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(2)
        }
    }

    @ViewBuilder private var list: some View {
        let shown = hugs ? rows.count : Self.shown(of: rows.count, boardHeight: size.height / m.pt(1))
        VStack(alignment: .leading, spacing: m.pt(Self.rowSpacing)) {
            ForEach(rows.prefix(shown)) { row in line(row) }
            if shown < rows.count {
                Text(verbatim: "+\(rows.count - shown) more")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .frame(maxWidth: .infinity, minHeight: m.pt(AgentWidgetMetrics.moreLine), alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { onOpen(nil) }
            }
        }
    }

    private func line(_ row: ScheduledWidgetRow) -> some View {
        Button {
            onOpen(row.id)
        } label: {
            HStack(spacing: m.space.sm) {
                Image(systemName: row.line.level.symbol)
                    .font(.dm(12))
                    .foregroundStyle(row.line.level.color)
                    .frame(width: m.pt(18))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: m.space.sm) {
                        Text(verbatim: row.name)
                            .font(.dm(12, weight: .semibold))
                            .foregroundStyle(Color.dmInk)
                            .lineLimit(1)
                        Text(verbatim: row.workspace)
                            .font(.dm(11))
                            .foregroundStyle(Color.dmMuted)
                            .lineLimit(1)
                    }
                    Text(verbatim: row.line.last)
                        .font(.dm(11))
                        .foregroundStyle(Color.dmRowText)
                        .lineLimit(1)
                }
                Spacer(minLength: m.space.xs)
                Text(verbatim: row.line.next)
                    .font(.dm(11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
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
        .accessibilityLabel(Text(verbatim: "\(row.name), \(row.line.next), \(row.line.last)"))
    }
}
