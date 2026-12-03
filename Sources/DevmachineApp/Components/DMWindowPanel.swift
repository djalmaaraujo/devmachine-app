import SwiftUI

/// Whether the window's columns are drawn as separate panels
/// (Settings → Appearance → Panels). The window root sets it.
private struct FloatingPanelsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var floatingPanels: Bool {
        get { self[FloatingPanelsKey.self] }
        set { self[FloatingPanelsKey.self] = newValue }
    }
}

enum DMWindowPanel {
    /// The space between two panels and around them, in points at 100%.
    static let gap: CGFloat = 8
}

extension Color {
    /// What shows between the panels: the most recessed surface a theme has.
    static var dmWindowBg: Color { Color.dmInset }
}

/// One column of the window. Joined, it is only its fill; floating, the
/// fill is a rounded panel with a hairline edge, set in from `edges`.
private struct WindowPanelModifier: ViewModifier {
    let fill: Color
    let edges: Edge.Set
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    // One chain for both looks, never an `if`: a branch would give the
    // column a new identity when the setting changes, and a terminal in it
    // would be torn down and connected again.
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.toast, style: .continuous)
        // The corners are painted over, not clipped: a clip puts a mask on
        // the terminal's AppKit view.
        content
            .background(fill)
            .overlay {
                PanelCorners(radius: m.radius.toast)
                    .fill(Color.dmWindowBg, style: FillStyle(eoFill: true))
                    .opacity(floats ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1).opacity(floats ? 1 : 0).allowsHitTesting(false) }
            .padding(edges, floats ? m.pt(DMWindowPanel.gap) : 0)
    }
}

/// A column whose content stays below the title bar while its panel is
/// drawn behind it up to the window's top edge.
private struct WindowPanelBackdrop: ViewModifier {
    let fill: Color
    let edges: Edge.Set
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        let gap = floats ? m.pt(DMWindowPanel.gap) : 0
        let shape = RoundedRectangle(cornerRadius: floats ? m.radius.toast : 0, style: .continuous)
        content
            .padding(edges.subtracting(.top), gap)
            .background {
                shape.fill(fill)
                    .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1).opacity(floats ? 1 : 0) }
                    .padding(edges, gap)
                    .ignoresSafeArea(edges: .top)
            }
    }
}

/// The strip between the sidebar and the centre in Chats and Schedule.
struct DMWindowPanelGap: View {
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    var body: some View {
        (floats ? Color.dmWindowBg : Color.dmSidebarBg).frame(width: m.pt(ResizeHandle.width))
    }
}

/// The window's own colour: what shows between floating panels.
struct DMWindowFill: View {
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        floats ? Color.dmWindowBg : Color.dmSidebarBg
    }
}

extension View {
    func dmWindowPanelBackdrop(_ fill: Color, edges: Edge.Set) -> some View {
        modifier(WindowPanelBackdrop(fill: fill, edges: edges))
    }


    /// Draws this column of the window on `fill`; `edges` are the sides that
    /// meet the window's edge, where a floating panel keeps its distance.
    func dmWindowPanel(_ fill: Color, edges: Edge.Set) -> some View {
        modifier(WindowPanelModifier(fill: fill, edges: edges))
    }
}

/// What lies outside a rounded panel's corners, to paint in the window's colour.
private struct PanelCorners: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        return path
    }
}
