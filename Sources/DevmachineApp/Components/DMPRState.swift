import SwiftUI
import DevmachineCore

/// GitHub's own scheme, in the theme's colours: green open, grey draft,
/// purple merged, red closed, so a merged PR never passes for an open one.
extension PRStateKind {
    var symbol: String {
        switch self {
        case .open, .draft: return "arrow.triangle.pull"
        case .merged: return "arrow.triangle.merge"
        case .closed: return "xmark.octagon"
        }
    }

    var colorToken: ThemeColorToken {
        switch self {
        case .open: return .success
        case .draft: return .muted
        case .merged: return .special
        case .closed: return .danger
        }
    }

    var color: Color { Color.dm(colorToken) }
}

/// A pull request's state glyph, the same in every list that shows one.
struct DMPRStateIcon: View {
    let state: PRStateKind
    var size: CGFloat = 12
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Image(systemName: state.symbol)
            .font(.dm(size, weight: .semibold))
            .foregroundStyle(state.color)
            .frame(width: m.pt(size + 4))
            .accessibilityLabel(Text(state.accessibilityLabel))
    }
}
