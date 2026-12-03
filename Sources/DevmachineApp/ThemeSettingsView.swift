import SwiftUI
import DevmachineCore

/// Settings → Appearance → Theme: the app's own themes and the ones the
/// installed packages carry. Picking one draws it at once; Save keeps it.
struct ThemeSettingsView: View {
    @Binding var selected: String
    @ObservedObject var store: ThemeStore
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @State private var showsProblems = false

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            LazyVGrid(
                columns: floats ? Self.floatingColumns(m) : Self.columns(m), alignment: .leading,
                spacing: floats ? m.pt(12) : m.space.md
            ) {
                ForEach(store.themes) { theme in
                    DMPictureChoice(
                        title: theme.title, detail: Self.detail(of: theme), selected: selected == theme.id,
                        pictureHeight: 96,
                        action: { pick(theme) }
                    ) {
                        ThemeSwatch(theme: theme)
                    }
                    .accessibilityLabel(Text(verbatim: "\(theme.title) theme"))
                }
            }
            if let missing = Self.missingNote(selected: selected, store: store) {
                note(missing, tint: Color.dmWarning, symbol: "exclamationmark.triangle")
            }
            HStack(spacing: m.space.md) {
                Text(verbatim: Self.sourceHint)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: m.space.md)
                // On floating panels Reload sits in the page's header.
                if !floats {
                    DMButton("Reload", variant: .ghost, size: .small, isLoading: store.isReading) {
                        store.reloadSoon()
                    }
                } else if store.isReading {
                    ProgressView().controlSize(.small)
                }
            }
            if !store.problems.isEmpty { problems }
        }
        .onAppear { store.reloadSoon() }
    }

    private func pick(_ theme: DMTheme) {
        selected = theme.id
        store.preview(theme.id)
    }

    private var problems: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            DMButton(
                Self.problemsTitle(store.problems.count), variant: .link, size: .small
            ) { showsProblems.toggle() }
            if showsProblems {
                ForEach(Array(store.problems.enumerated()), id: \.offset) { _, problem in
                    Text(verbatim: problem.text)
                        .font(.dm(11, design: .monospaced))
                        .foregroundStyle(Color.dmMuted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func note(_ text: String, tint: Color, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
            Image(systemName: symbol).font(.dm(11)).foregroundStyle(tint)
            Text(verbatim: text)
                .font(.dm(11))
                .foregroundStyle(Color.dmRowText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func columns(_ m: DMMetrics) -> [GridItem] {
        [GridItem(.adaptive(minimum: m.pt(170), maximum: m.pt(260)), spacing: m.space.md, alignment: .top)]
    }

    /// Four themes to a row, each as wide as the next.
    static func floatingColumns(_ m: DMMetrics) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: m.pt(12), alignment: .top), count: 4)
    }

    static let sourceHint =
        "A package can carry themes: put one in themes/<name>.yml of your own package and check it with "
        + "`devmachine themes validate`."

    static func detail(of theme: DMTheme) -> String {
        let from = theme.isBuiltIn ? "Built in" : "From \(theme.package)"
        return theme.summary.isEmpty ? from : "\(from). \(theme.summary)"
    }

    static func problemsTitle(_ count: Int) -> String {
        count == 1 ? "1 theme could not be read" : "\(count) themes could not be read"
    }

    /// Said while the saved theme is gone and the default stands in for it.
    static func missingNote(selected: String, store: ThemeStore) -> String? {
        guard store.selectionIsMissing, selected == store.selectedID else { return nil }
        return "The theme \(selected) is not installed any more, so the default is drawn. "
            + "It comes back with its package."
    }
}

/// A theme in miniature, painted with its own colours whatever theme the
/// app is drawn with: a sidebar, a card, text and the accent.
struct ThemeSwatch: View {
    let theme: DMTheme
    @Environment(\.dmMetrics) private var m

    private func color(_ token: ThemeColorToken) -> Color { Color(theme.color(token)) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: m.space.sm) {
                bar(.text, width: 34)
                bar(.muted, width: 26)
                bar(.muted, width: 30)
            }
            .padding(m.space.md)
            .frame(maxHeight: .infinity, alignment: .top)
            .frame(width: m.pt(58), alignment: .leading)
            .background(color(.sidebar))
            VStack(alignment: .leading, spacing: m.space.sm) {
                bar(.ink, width: 60)
                bar(.muted, width: 84)
                HStack(spacing: m.space.xs) {
                    ForEach([ThemeColorToken.success, .warning, .danger, .info, .special], id: \.self) { token in
                        Circle().fill(color(token)).frame(width: m.pt(7), height: m.pt(7))
                    }
                }
                Spacer(minLength: 0)
                Text(verbatim: "Aa")
                    .font(.dm(10, weight: .semibold))
                    .foregroundStyle(color(.onAccent))
                    .padding(.horizontal, m.space.md)
                    .padding(.vertical, m.space.xxs)
                    .background(
                        color(.accent),
                        in: RoundedRectangle(cornerRadius: m.pt(theme.radius(.control)), style: .continuous))
            }
            .padding(m.space.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                color(.surface),
                in: RoundedRectangle(cornerRadius: m.pt(theme.radius(.tile)), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: m.pt(theme.radius(.tile)), style: .continuous)
                    .stroke(color(.stroke), lineWidth: 0.5))
            .padding(m.space.md)
        }
        .background(color(.content))
    }

    private func bar(_ token: ThemeColorToken, width: CGFloat) -> some View {
        Capsule().fill(color(token)).frame(width: m.pt(width), height: m.pt(4))
    }
}
