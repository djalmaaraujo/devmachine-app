import SwiftUI

/// A switch in a settings page. With floating panels the label takes the
/// left of the row and the switch its right edge, in the accent colour;
/// without, it is the system's own switch.
struct DMSettingsSwitchStyle: ToggleStyle {
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: m.space.lg) {
            configuration.label
            Spacer(minLength: floats ? m.space.xl : 0)
                .frame(maxWidth: floats ? .infinity : 0)
            Toggle(isOn: configuration.$isOn) { EmptyView() }
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(floats ? Color.dmAccent : nil)
        }
    }
}

/// The card one group of settings sits on while panels float; nothing
/// otherwise.
private struct SettingsCard: ViewModifier {
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        content
            .padding(floats ? m.space.xl : 0)
            .frame(maxWidth: floats ? .infinity : nil, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
                shape.fill(Color.dmSidebarBg)
                    .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1) }
                    .opacity(floats ? 1 : 0)
            }
    }
}

extension View {
    func dmSettingsCard() -> some View { modifier(SettingsCard()) }
}

/// The top of a settings page while panels float: the section's glyph on
/// a tile, its name large, and one line on what it holds.
struct DMPageHeader: View {
    let systemImage: String
    let title: String
    let subtitle: String
    @Environment(\.dmMetrics) private var m

    var body: some View {
        HStack(alignment: .center, spacing: m.pt(14)) {
            Image(systemName: systemImage)
                .font(.dm(20, weight: .medium))
                .foregroundStyle(Color.dmAccent)
                .frame(width: m.pt(46), height: m.pt(46))
                .background {
                    let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
                    shape.fill(Color.dmAccent.opacity(0.12))
                        .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1) }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: m.pt(2)) {
                Text(verbatim: title)
                    .font(.dm(26, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                Text(verbatim: subtitle)
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
