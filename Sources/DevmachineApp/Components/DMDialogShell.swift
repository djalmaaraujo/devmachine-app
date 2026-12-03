import SwiftUI

/// Whether a dialog, a palette or a corner card draws the floating panels
/// look. `ContentView` sets `\.floatingPanels` on its columns only: a sheet's
/// root, the overlays laid over the window and a demo frame are mounted
/// outside that subtree and read the default. So they also ask the saved
/// setting, which `DMFont.usesGeist` mirrors; the tree is rebuilt when it
/// changes, the same as for the font.
@propertyWrapper
struct DMFloatingLook: DynamicProperty {
    @Environment(\.floatingPanels) private var inherited

    var wrappedValue: Bool { inherited || DMFont.usesGeist }
}

/// Widths of a floating dialog, in points at 100%.
enum DMDialogWidth {
    static let confirm: CGFloat = 420
    static let small: CGFloat = 500
    static let regular: CGFloat = 560
    static let large: CGFloat = 820
}

/// What a dialog is about, which tints its glyph and its notes.
enum DMDialogTone {
    case accent, success, warning, caution, danger, neutral

    var color: Color {
        switch self {
        case .accent: return .dmAccent
        case .success: return .dmSuccess
        case .warning: return .dmWarning
        case .caution: return .dmCaution
        case .danger: return .dmDanger
        case .neutral: return .dmMuted
        }
    }
}

/// The tinted tile that opens a dialog's header.
struct DMDialogGlyph: View {
    let systemImage: String
    var tone: DMDialogTone = .accent
    var big = false
    @Environment(\.dmMetrics) private var m

    var body: some View {
        let side = m.pt(big ? 52 : 34)
        Image(systemName: systemImage)
            .font(.dm(big ? 22 : 15, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: side, height: side)
            .background(
                tone.color.opacity(0.12),
                in: RoundedRectangle(cornerRadius: big ? m.radius.card : m.radius.pill, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A floating dialog: a glyph, a title and one line under it, the body, and
/// a footer bar with what is secondary on the left and Cancel then the one
/// action on the right. A sheet draws this only while panels float.
struct DMDialogShell<Content: View, Leading: View, Trailing: View>: View {
    var systemImage: String?
    var tone: DMDialogTone = .accent
    let title: String
    var subtitle: String?
    /// The subtitle is a path or a name to read letter by letter.
    var monospacedSubtitle = false
    /// In points at 100% (`DMDialogWidth`).
    var width: CGFloat = DMDialogWidth.regular
    /// A fixed height, in points at 100%: the body then scrolls between the
    /// header and the footer. Without one the dialog is as tall as its body.
    var height: CGFloat?
    var showsFooter = true
    var onClose: (() -> Void)?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footerLeading: () -> Leading
    @ViewBuilder var footerTrailing: () -> Trailing
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if height != nil {
                ScrollView { main }
            } else {
                main
            }
            if showsFooter { footer }
        }
        .frame(height: height.map(m.pt))
        .dmDialogSurface(width: width)
    }

    private var header: some View {
        HStack(alignment: subtitle == nil ? .center : .top, spacing: m.pt(12)) {
            if let systemImage { DMDialogGlyph(systemImage: systemImage, tone: tone) }
            VStack(alignment: .leading, spacing: m.pt(3)) {
                Text(verbatim: title)
                    .font(.dm(17, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.dm(12.5, design: monospacedSubtitle ? .monospaced : .default))
                        .foregroundStyle(Color.dmMuted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: m.space.md)
            if let onClose {
                DMIconButton(systemImage: "xmark", size: 11, weight: .semibold, hitSize: DMHitSize.footer, action: onClose)
                    .dmHelp("Close")
            }
        }
        .padding(EdgeInsets(top: m.pt(18), leading: m.pt(20), bottom: m.pt(12), trailing: m.pt(18)))
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: m.pt(14)) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: m.space.xs, leading: m.pt(20), bottom: m.pt(16), trailing: m.pt(20)))
    }

    private var footer: some View {
        HStack(spacing: m.space.md) {
            HStack(spacing: m.space.md) { footerLeading() }
            Spacer(minLength: m.space.md)
            HStack(spacing: m.space.md) { footerTrailing() }
        }
        .padding(EdgeInsets(top: m.pt(12), leading: m.pt(20), bottom: m.pt(12), trailing: m.pt(16)))
        .background(Color.dmStripe)
        .overlay(alignment: .top) { DMHairline() }
    }
}

extension DMDialogShell where Leading == EmptyView {
    init(
        systemImage: String? = nil, tone: DMDialogTone = .accent, title: String, subtitle: String? = nil,
        monospacedSubtitle: Bool = false, width: CGFloat = DMDialogWidth.regular, height: CGFloat? = nil,
        showsFooter: Bool = true, onClose: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footerTrailing: @escaping () -> Trailing
    ) {
        self.init(
            systemImage: systemImage, tone: tone, title: title, subtitle: subtitle,
            monospacedSubtitle: monospacedSubtitle, width: width, height: height, showsFooter: showsFooter,
            onClose: onClose,
            content: content, footerLeading: { EmptyView() }, footerTrailing: footerTrailing)
    }
}

/// A floating confirmation: everything centred, no header bar and no footer
/// bar, Cancel and the action side by side at the same width.
struct DMConfirmShell<Chips: View, Actions: View>: View {
    let systemImage: String
    var tone: DMDialogTone = .danger
    let title: String
    let message: String
    @ViewBuilder var chips: () -> Chips
    /// Two buttons that fill their width (`fillsWidth: true`).
    @ViewBuilder var actions: () -> Actions
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(spacing: m.pt(10)) {
            DMDialogGlyph(systemImage: systemImage, tone: tone)
            Text(verbatim: title)
                .font(.dm(18, weight: .bold))
                .foregroundStyle(Color.dmInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, m.space.xs)
            Text(verbatim: message)
                .font(.dm(13))
                .foregroundStyle(Color.dmMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            chips()
            HStack(spacing: m.space.md) { actions() }
                .padding(.top, m.space.md)
        }
        .frame(maxWidth: .infinity)
        .padding(EdgeInsets(top: m.pt(26), leading: m.pt(24), bottom: m.pt(20), trailing: m.pt(24)))
        .dmDialogSurface(width: DMDialogWidth.confirm)
    }
}

extension DMConfirmShell where Chips == EmptyView {
    init(
        systemImage: String, tone: DMDialogTone = .danger, title: String, message: String,
        @ViewBuilder actions: @escaping () -> Actions
    ) {
        self.init(
            systemImage: systemImage, tone: tone, title: title, message: message,
            chips: { EmptyView() }, actions: actions)
    }
}

/// One fact about what a confirmation acts on.
struct DMDialogChip: View {
    let text: String
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Text(verbatim: text)
            .font(.dm(12))
            .foregroundStyle(Color.dmRowText)
            .lineLimit(1)
            .padding(.horizontal, m.pt(9))
            .frame(height: m.pt(26))
            .background(Color.dmContentBg, in: RoundedRectangle(cornerRadius: m.radius.row, style: .continuous))
    }
}

/// A labelled control in a dialog, with an optional line under it.
struct DMDialogField<Control: View>: View {
    let label: String
    var hint: String?
    @ViewBuilder var control: () -> Control
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(6)) {
            Text(verbatim: label)
                .font(.dm(12.5, weight: .semibold))
                .foregroundStyle(Color.dmRowText)
            control()
            if let hint { DMDialogHint(text: hint) }
        }
    }
}

/// A quiet line of explanation in a dialog.
struct DMDialogHint: View {
    let text: String
    var tone: DMDialogTone?

    var body: some View {
        Text(verbatim: text)
            .font(.dm(12))
            .foregroundStyle(tone?.color ?? Color.dmMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The small capitals over a group of rows in a dialog.
struct DMDialogGroupLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text.uppercased())
            .font(.dm(11, weight: .semibold))
            .kerning(0.4)
            .foregroundStyle(Color.dmMuted.opacity(0.8))
    }
}

/// One checked fact, or one warning, on its own tinted row.
struct DMDialogCheckRow: View {
    let systemImage: String
    let text: String
    var tone: DMDialogTone = .success
    @Environment(\.dmMetrics) private var m

    var body: some View {
        HStack(spacing: m.pt(10)) {
            Image(systemName: systemImage)
                .font(.dm(12, weight: .semibold))
                .foregroundStyle(tone.color)
                .frame(width: m.pt(16))
            Text(verbatim: text)
                .font(.dm(12.5))
                .foregroundStyle(Color.dmRowText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, m.pt(12))
        .padding(.vertical, m.space.sm)
        .frame(minHeight: m.pt(34))
        .background(tone.color.opacity(0.08), in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
    }
}

/// A paragraph the person must not skip, on a tinted box.
struct DMDialogAlert: View {
    let text: String
    var tone: DMDialogTone = .warning
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Text(verbatim: text)
            .font(.dm(12.5))
            .lineSpacing(m.pt(2))
            .foregroundStyle(Color.dmRowText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, m.pt(13))
            .padding(.vertical, m.pt(11))
            .background(tone.color.opacity(0.1), in: RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous))
    }
}

private struct DMDialogSurface: ViewModifier {
    let width: CGFloat
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        content
            .frame(width: m.pt(width))
            .background(Color.dmRaised)
            .environment(\.floatingPanels, true)
            .presentationBackground(Color.dmRaised)
            .presentationCornerRadius(m.radius.card)
    }
}

/// A sheet that keeps its own layout takes only the dialog's fill and corner
/// radius while panels float, and nothing otherwise.
private struct DMDialogPresentation: ViewModifier {
    @DMFloatingLook private var floats
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        if floats {
            content
                .background(Color.dmRaised)
                .environment(\.floatingPanels, true)
                .presentationBackground(Color.dmRaised)
                .presentationCornerRadius(m.radius.card)
        } else {
            content
        }
    }
}

/// A box inside a dialog that holds values to read: one step back from the
/// dialog's own surface, with a hairline edge.
private struct DMDialogWell: ViewModifier {
    let stroke: Color
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous)
        content
            .padding(.horizontal, m.pt(12))
            .padding(.vertical, m.pt(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.dmContentBg, in: shape)
            .overlay { shape.strokeBorder(stroke, lineWidth: 1) }
    }
}

/// The surface of a palette laid over the window. Floating, it is an opaque
/// raised card with a deep shadow; otherwise the frosted card it always was.
private struct DMPaletteSurface: ViewModifier {
    @DMFloatingLook private var floats
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        if floats {
            let shape = RoundedRectangle(cornerRadius: m.radius.card, style: .continuous)
            content
                .background(Color.dmRaised, in: shape)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.dmStroke, lineWidth: 1).allowsHitTesting(false) }
                .shadow(color: Color.dmShade.opacity(0.55), radius: m.pt(36), y: m.pt(24))
                .environment(\.floatingPanels, true)
        } else {
            content
                .dmGlass(radius: DMRadius.panel)
                .shadow(radius: m.pt(30), y: m.pt(12))
        }
    }
}

/// The key hints under a palette's list.
struct DMPaletteFooter<Trailing: View>: View {
    /// Each hint is its keys, then what they do.
    let hints: [(keys: String, action: String)]
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dmMetrics) private var m

    var body: some View {
        HStack(spacing: m.pt(14)) {
            ForEach(hints, id: \.action) { hint in
                HStack(spacing: m.space.xs) {
                    Text(verbatim: hint.keys).foregroundStyle(Color.dmRowText)
                    Text(verbatim: hint.action)
                }
            }
            Spacer(minLength: m.space.md)
            trailing()
        }
        .font(.dm(11.5))
        .foregroundStyle(Color.dmMuted.opacity(0.8))
        .padding(.horizontal, m.pt(14))
        .frame(height: m.pt(38))
        .overlay(alignment: .top) { DMHairline() }
    }
}

/// The tile a palette row's icon sits on; the accent once the row is selected.
struct DMPaletteIconTile<Icon: View>: View {
    let selected: Bool
    @ViewBuilder var icon: () -> Icon
    @Environment(\.dmMetrics) private var m

    var body: some View {
        icon()
            .foregroundStyle(selected ? Color.dmOnAccent : Color.dmMuted)
            .frame(width: m.pt(26), height: m.pt(26))
            .background(
                selected ? Color.dmAccent : Color.dmActive,
                in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
    }
}

extension View {
    /// A floating dialog's surface at `width` points (at 100%). In a sheet
    /// the sheet itself takes the fill and the dialog's corner radius.
    func dmDialogSurface(width: CGFloat) -> some View {
        modifier(DMDialogSurface(width: width))
    }

    func dmDialogPresentation() -> some View {
        modifier(DMDialogPresentation())
    }

    func dmDialogWell(stroke: Color = .dmDivider) -> some View {
        modifier(DMDialogWell(stroke: stroke))
    }

    func dmPaletteSurface() -> some View {
        modifier(DMPaletteSurface())
    }
}
