import SwiftUI
import AppKit
import DevmachineCore

/// The pane beside the terminal, for a preview the person chose to split
/// off: the way an editor keeps a browser next to a shell. Its tab is in
/// the strip over the terminal, with the sessions and files.
struct DocumentPane: View {
    @ObservedObject private var previews = PreviewStore.shared

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.dmSidebarBg)
            .dmThemed()
    }

    @ViewBuilder
    private var content: some View {
        if let tab = previews.shownTab {
            PreviewPaneView(tab: tab)
                .id(tab.id)
        }
    }
}

/// The close mark sits beside the part that selects, not inside it, so the
/// tap that selects never competes with the button that closes.
struct DocumentTabChip: View {
    @Environment(\.dmMetrics) private var m
    let systemImage: String
    let title: String
    let selected: Bool
    let closeHelp: String
    let select: () -> Void
    let close: () -> Void
    /// A harness's own icon in place of the symbol, as the sidebar draws it.
    var image: NSImage? = nil
    var imageIsTemplate = false
    var iconColor = Color.dmLink
    @State private var hovering = false
    @Environment(\.floatingPanels) private var floats

    static let maxTitleLength = 36

    static func shortened(_ title: String) -> String {
        title.count > maxTitleLength ? String(title.prefix(maxTitleLength - 1)) + "…" : title
    }

    var body: some View {
        HStack(spacing: m.space.xxs) {
            HStack(spacing: m.space.sm) {
                icon
                Text(verbatim: Self.shortened(title))
                    .font(.dm(11.5))
                    .foregroundStyle(Color.dmInk.opacity(selected ? 0.9 : 0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.leading, m.pt(10))
            .padding(.vertical, m.pt(7))
            .contentShape(Rectangle())
            // The strip runs under the toolbar band, where a SwiftUI tap never
            // fires: an AppKit target takes the click (`TitlebarClickTarget`).
            .titlebarClick(menu: [(closeHelp, close)], perform: select)
            DMIconButton(
                systemImage: "xmark", size: 9, weight: .semibold, tint: Color.dmInk.opacity(0.45),
                hitSize: DMHitSize.compact, action: close)
                .titlebarClick(perform: close)
                .help(closeHelp)
                .padding(.trailing, m.space.xs)
        }
        // With floating panels the tabs sit in a rounded group: a square
        // fill under the pointer ran past the group's corner.
        .background(
            selected ? Color.dmContentBg : (hovering ? Color.dmHover : Color.clear),
            in: RoundedRectangle(cornerRadius: floats ? max(m.radius.pill - m.pt(3), 0) : 0, style: .continuous))
        .onHover { hovering = $0 }
        .onMiddleClick(while: hovering, perform: close)
    }

    @ViewBuilder
    private var icon: some View {
        if let image {
            Image(nsImage: image)
                .renderingMode(imageIsTemplate ? .template : .original)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .foregroundStyle(iconColor)
                .frame(width: m.pt(DMIconSize.sessionGlyph), height: m.pt(DMIconSize.sessionGlyph))
        } else {
            Image(systemName: systemImage)
                .font(.dm(10))
                .foregroundStyle(iconColor)
        }
    }
}

private extension View {
    /// A middle click closes a tab, as in a browser. A local event monitor
    /// that acts only while the pointer is over the chip, so nothing is laid
    /// over the close mark to take its clicks.
    func onMiddleClick(while active: Bool, perform action: @escaping () -> Void) -> some View {
        modifier(MiddleClickModifier(active: active, action: action))
    }
}

private struct MiddleClickModifier: ViewModifier {
    let active: Bool
    let action: () -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onChange(of: active) { _, isActive in isActive ? install() : remove() }
            .onDisappear(perform: remove)
    }

    private func install() {
        remove()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseUp) { event in
            guard event.buttonNumber == 2 else { return event }
            action()
            return nil
        }
    }

    private func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
