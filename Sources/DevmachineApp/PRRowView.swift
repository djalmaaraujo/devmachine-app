import SwiftUI
import AppKit
import DevmachineCore

// Model + pure logic live in DevmachineCore. Colors/glyphs are UI-only, so
// they live here rather than in Core.

extension CIState {
    var glyph: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.circle.fill"
        case .pending: return "circle.dotted"
        case .none: return "minus.circle"
        }
    }

    var color: Color {
        switch self {
        case .success: return Color.dmSuccess
        case .failure: return Color.dmDanger
        case .pending: return Color.dmCaution
        case .none: return .secondary
        }
    }

    var help: String {
        switch self {
        case .success: return "Checks passing"
        case .failure: return "Checks failing"
        case .pending: return "Checks running"
        case .none: return "No checks"
        }
    }
}

/// A pull request's checks as one mark at the end of its row, on floating
/// panels: passed, failed, running, or nothing when it has none.
struct PRCheckMark: View {
    let ci: CIState
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Group {
            switch ci {
            case .success:
                Image(systemName: "checkmark").foregroundStyle(Color.dmSuccess)
            case .failure:
                Image(systemName: "xmark").foregroundStyle(Color.dmDanger)
            case .pending:
                ProgressView().controlSize(.small).scaleEffect(0.7)
            case .none:
                Color.clear
            }
        }
        .font(.dm(12, weight: .heavy))
        .frame(width: m.pt(18), height: m.pt(18))
        .help(ci.help)
        .accessibilityLabel(ci.help)
    }
}

struct PRRowView: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    let pr: PullRequest
    let depth: Int
    @State private var hovering = false

    var body: some View {
        if floats { floating } else { joined }
    }

    /// Two lines: the title, then the number and the repository; the checks
    /// are one mark at the end.
    private var floating: some View {
        HStack(spacing: 0) {
            if depth > 0 { indent.padding(.trailing, m.space.sm) }
            Button(action: open) {
                HStack(spacing: m.pt(10)) {
                    DMPRStateIcon(state: pr.rowState.kind, size: 14)
                        .frame(width: m.pt(22))
                    VStack(alignment: .leading, spacing: m.pt(2)) {
                        Text(verbatim: pr.title)
                            .font(.dm(13, weight: .medium))
                            .foregroundStyle(Color.dmInk)
                            .lineLimit(1)
                        HStack(spacing: m.pt(5)) {
                            Text(verbatim: "#\(pr.number)")
                                .font(.dm(11.5, design: .monospaced))
                            Text(verbatim: "·")
                            Text(verbatim: pr.repo)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .font(.dm(11.5))
                        .foregroundStyle(Color.dmMuted)
                    }
                    Spacer(minLength: 0)
                    PRCheckMark(ci: pr.ci)
                }
                .padding(m.pt(10))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    hovering ? Color.dmHover : Color.clear,
                    in: RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .help(pr.rowState.help)
        }
    }

    private var joined: some View {
        HStack(spacing: 0) {
            if depth > 0 { indent }
            DMRow(
                leading: AnyView(DMPRStateIcon(state: pr.rowState.kind, size: 12)),
                title: pr.title,
                trailing: AnyView(trailing),
                tap: open
            )
            .help(pr.rowState.help)
        }
    }

    private var trailing: some View {
        HStack(spacing: m.space.md) {
            VStack(alignment: .leading, spacing: m.space.xxs) {
                HStack(spacing: m.space.sm) {
                    Text(verbatim: "#\(pr.number)")
                        .font(.dm(11, design: .monospaced))
                        .foregroundStyle(pr.ci.color.opacity(0.9))
                    Text(pr.repo)
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                }
            }
            Image(systemName: pr.ci.glyph)
                .font(.dm(12, weight: .semibold))
                .foregroundColor(pr.ci.color)
                .frame(width: m.pt(24), height: m.pt(24))
                .background(pr.ci.color.opacity(0.12))
                .clipShape(Circle())
                .help(pr.ci.help)
        }
    }

    private var indent: some View {
        HStack(spacing: 0) {
            ForEach(0..<depth, id: \.self) { _ in
                Rectangle().fill(Color.dmMuted.opacity(0.25))
                    .frame(width: m.pt(1.5))
                    .frame(maxHeight: .infinity)
                    .frame(width: m.pt(13), alignment: .center)
            }
            Image(systemName: "arrow.turn.down.right")
                .font(.dm(10))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func open() {
        guard let url = URL(string: pr.url) else { return }
        NSWorkspace.shared.open(url)
    }
}
