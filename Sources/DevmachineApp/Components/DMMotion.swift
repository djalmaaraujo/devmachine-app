import SwiftUI

/// Motion that only floating panels have. Each piece stays still when the
/// Mac asks for reduced motion, and in demo mode, where a snapshot must
/// never catch a view half way in.
private struct DMRise: ViewModifier {
    @Environment(\.floatingPanels) private var floats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dmMetrics) private var m
    let order: Int
    let enabled: Bool
    @State private var shown = false

    private var lively: Bool { enabled && floats && !reduceMotion && !DemoMode.isActive }

    func body(content: Content) -> some View {
        content
            .opacity(lively && !shown ? 0 : 1)
            .offset(y: lively && !shown ? m.pt(10) : 0)
            .onAppear {
                guard lively, !shown else { return }
                withAnimation(.easeOut(duration: 0.45).delay(DMMotion.riseDelay(order))) { shown = true }
            }
    }
}

private struct DMHoverLift: ViewModifier {
    @Environment(\.floatingPanels) private var floats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dmMetrics) private var m
    let by: CGFloat
    @State private var hovering = false

    func body(content: Content) -> some View {
        let lifted = floats && !reduceMotion && hovering
        content
            .offset(y: lifted ? -m.pt(by) : 0)
            .shadow(color: Color.dmShade.opacity(lifted ? 0.5 : 0), radius: m.pt(12), y: m.pt(8))
            .animation(.easeOut(duration: 0.18), value: hovering)
            .onHover { hovering = $0 }
    }
}

enum DMMotion {
    /// The wait before the card at `order` rises: the first six follow one
    /// another, any later one comes in with the first.
    static func riseDelay(_ order: Int) -> Double {
        (0..<6).contains(order) ? Double(order) * 0.04 : 0
    }
}

extension View {
    /// Fades and rises into place the first time it shows, `order` setting
    /// its turn among its siblings.
    func dmRise(order: Int = 0, enabled: Bool = true) -> some View {
        modifier(DMRise(order: order, enabled: enabled))
    }

    /// Lifts by `by` points under the pointer.
    func dmHoverLift(_ by: CGFloat = 2) -> some View { modifier(DMHoverLift(by: by)) }
}
