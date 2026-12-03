import SwiftUI

/// Horizontal pill tab bar shared by the menubar popover and the context panel.
/// `grouped` sets the pills in one tinted track, a segmented control for a
/// second level of tabs under a first. Sizes are points at 100%.
struct DMTabStrip<Tab: Hashable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    var systemImage: (Tab) -> String? = { _ in nil }
    var fontSize: CGFloat = 13
    var horizontalPadding: CGFloat = 12
    var verticalPadding: CGFloat = 5
    var cornerRadius: CGFloat = DMRadius.control
    var spacing: CGFloat = 6
    var grouped = false
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @Namespace private var thumb

    var body: some View {
        // With floating panels every strip is one segmented control whose
        // mark slides to the tab that was picked.
        let boxed = grouped || floats
        HStack(spacing: 0) {
            buttons
                .padding(boxed ? m.pt(3) : 0)
                .background {
                    if boxed {
                        let shape = RoundedRectangle(cornerRadius: m.pt(cornerRadius + 3), style: .continuous)
                        shape.fill(Color.dmHover)
                            .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1).opacity(floats ? 1 : 0) }
                    }
                }
            Spacer(minLength: 0)
        }
        .animation(floats ? .spring(response: 0.32, dampingFraction: 0.82) : .easeInOut(duration: 0.15), value: selection)
    }

    private var buttons: some View {
        HStack(spacing: m.pt(spacing)) {
            ForEach(tabs, id: \.self) { tab in
                DMTabButton(
                    title: title(tab),
                    systemImage: systemImage(tab),
                    selected: tab == selection,
                    fontSize: fontSize,
                    horizontalPadding: horizontalPadding,
                    verticalPadding: verticalPadding,
                    cornerRadius: cornerRadius,
                    thumb: floats ? thumb : nil
                ) {
                    selection = tab
                }
                .demoClickTarget("tab:\(title(tab))")
            }
        }
    }
}

private struct DMTabButton: View {
    let title: String
    let systemImage: String?
    let selected: Bool
    let fontSize: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let cornerRadius: CGFloat
    var thumb: Namespace.ID?
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .font(.dm(fontSize, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.dmRowText : Color.dmMuted)
                .padding(.vertical, m.pt(verticalPadding))
                .padding(.horizontal, m.pt(horizontalPadding))
                .background {
                    let shape = RoundedRectangle(cornerRadius: m.pt(cornerRadius), style: .continuous)
                    if let thumb {
                        shape.fill(hovering && !selected ? Color.dmInk.opacity(0.05) : Color.clear)
                        if selected {
                            shape.fill(Color.dmRaised)
                                .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1) }
                                .matchedGeometryEffect(id: "thumb", in: thumb)
                        }
                    } else {
                        shape.fill(backgroundFill)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: selected)
    }

    @ViewBuilder
    private var label: some View {
        if let systemImage {
            Label { Text(verbatim: title) } icon: { Image(systemName: systemImage) }
        } else {
            Text(verbatim: title)
        }
    }

    private var backgroundFill: Color {
        if selected {
            return Color.dmActive
        }
        return hovering ? Color.dmInk.opacity(0.05) : Color.clear
    }
}
