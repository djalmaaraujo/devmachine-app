import SwiftUI

enum FloatingCardLayout {
    /// Space between a card and the pane edge (single session and session grid).
    static let margin: CGFloat = 8
    /// Space between two cards in a session grid.
    static let gap: CGFloat = 8
    /// How far the single terminal or file is set in from its panel on
    /// floating panels, beyond `margin`, in points at 100%.
    static let inset: CGFloat = 10
}

struct FloatingTerminalCard: ViewModifier {
    func body(content: Content) -> some View {
        // No stroke around the card: with a translucent pane it read as a second
        // border, next to the ring of padding, and the pane is meant to look
        // like one surface.
        content
            .clipShape(RoundedRectangle(cornerRadius: DMRadius.terminal, style: .continuous))
    }
}

/// On floating panels the centre's terminal or file reads as a card set
/// into its panel: a hairline edge and more room around it. Off, it adds
/// nothing.
struct FloatingInsetCard: ViewModifier {
    /// The sides with nothing of the pane's own beside them.
    let edges: Edge.Set
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    // One chain for both looks, never an `if`: a branch would give the
    // terminal a new identity when the setting changes and connect it
    // again. The edge is an overlay, so the terminal's AppKit view gets no
    // mask from it.
    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: DMRadius.terminal, style: .continuous)
                    .strokeBorder(Color.dmDivider, lineWidth: 1)
                    .opacity(floats ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .padding(edges, floats ? m.pt(FloatingCardLayout.inset) : 0)
    }
}

extension View {
    func floatingCard() -> some View {
        modifier(FloatingTerminalCard())
    }

    /// After `floatingCard()`, whose shape the edge follows.
    func floatingInsetCard(edges: Edge.Set) -> some View {
        modifier(FloatingInsetCard(edges: edges))
    }
}
