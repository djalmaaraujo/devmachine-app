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

struct PRRowView: View {
    @Environment(\.dmMetrics) private var m
    let pr: PullRequest
    let depth: Int

    var body: some View {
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
