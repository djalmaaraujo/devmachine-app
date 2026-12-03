import SwiftUI

/// One setting on a floating settings card: its name and a note on the
/// left, its control on the right at its own width. `leading` puts a glyph
/// before the name.
struct DMSettingRow<Leading: View, Control: View>: View {
    let title: String
    var hint: String?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var control: () -> Control
    @Environment(\.dmMetrics) private var m

    init(
        _ title: String, hint: String? = nil,
        @ViewBuilder leading: @escaping () -> Leading, @ViewBuilder control: @escaping () -> Control
    ) {
        self.title = title
        self.hint = hint
        self.leading = leading
        self.control = control
    }

    var body: some View {
        HStack(alignment: .center, spacing: m.pt(32)) {
            HStack(alignment: .center, spacing: m.pt(12)) {
                leading()
                VStack(alignment: .leading, spacing: m.pt(3)) {
                    Text(verbatim: title)
                        .font(.dm(13, weight: .medium))
                        .foregroundStyle(Color.dmInk)
                    if let hint, !hint.isEmpty {
                        Text(verbatim: hint)
                            .font(.dm(12))
                            .foregroundStyle(Color.dmMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
    }
}

extension DMSettingRow where Leading == EmptyView {
    init(_ title: String, hint: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.init(title, hint: hint, leading: { EmptyView() }, control: control)
    }
}

/// A switch as a floating settings row: the name and its note, then the
/// switch at the row's right edge.
struct DMSettingSwitchRow: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool

    init(_ title: String, hint: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.hint = hint
        _isOn = isOn
    }

    var body: some View {
        DMSettingRow(title, hint: hint) {
            Toggle(isOn: $isOn) { Text(verbatim: title) }
                .labelsHidden()
                .toggleStyle(DMSettingsSwitchStyle(bare: true))
                .fixedSize()
        }
    }
}

/// A titled group of settings: the title, then its rows on one card while
/// panels float. `carded: false` leaves the rows bare, for a grid of cards
/// that are each their own.
struct DMSettingsGroup<Content: View>: View {
    let title: String?
    var carded = true
    @ViewBuilder var content: () -> Content
    @Environment(\.dmMetrics) private var m

    init(_ title: String? = nil, carded: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.carded = carded
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(10)) {
            if let title {
                Text(verbatim: title)
                    .font(.dm(14, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
            }
            if carded {
                VStack(alignment: .leading, spacing: m.space.xl) { content() }
                    .dmSettingsCard()
            } else {
                content()
            }
        }
    }
}

/// The card a table of rows sits on while panels float: the same surface as
/// a settings card with a thin inset, so each row keeps its own rounded
/// stripe. Nothing otherwise.
private struct SettingsTableCard: ViewModifier {
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        content
            .padding(floats ? m.space.xs : 0)
            .background {
                let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
                shape.fill(Color.dmSidebarBg)
                    .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1) }
                    .opacity(floats ? 1 : 0)
            }
    }
}

extension View {
    func dmSettingsTableCard() -> some View { modifier(SettingsTableCard()) }
}
