import SwiftUI

/// Rounded selection/hover background shared by list rows across the app.
/// `cornerRadius` is points at 100%.
struct DMRowBackground: View {
    let selected: Bool
    var hovering: Bool = false
    var cornerRadius: CGFloat = DMRadius.row
    var style: RoundedCornerStyle = .circular
    var selectedColor: Color = .dmSelection
    /// The edge of a row that says something on its own, such as a session
    /// whose agent works or waits: drawn only with floating panels.
    var tone: Color?
    /// A quiet light crossing the row and its bottom edge, for something
    /// at work. Still with Reduce Motion.
    var working = false
    /// What a toned row is filled with; the band colour when nil.
    var toneFill: Color?
    /// The toned edge breathes, for a row that waits for the person.
    /// Still with Reduce Motion.
    var pulses = false
    /// With floating panels, the selected row takes the theme's accent, as
    /// a soft fill and a hairline, so the open session stands out in a
    /// list where other rows carry a state.
    var accentSelection = false
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    /// Where a light that crosses once every `period` seconds is at
    /// `time`: 0 before the leading edge, 1 past the trailing one.
    static func phase(at time: TimeInterval, period: TimeInterval) -> Double {
        guard period > 0 else { return 0 }
        return time.truncatingRemainder(dividingBy: period) / period
    }

    @ViewBuilder
    private func workingLight(_ shape: RoundedRectangle) -> some View {
        if working, floats, !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                GeometryReader { proxy in
                    let sweep = Self.phase(at: time, period: 2.2)
                    let scan = Self.phase(at: time, period: 1.6)
                    let eased = scan * scan * (3 - 2 * scan)
                    let sweepWidth = proxy.size.width * 0.9
                    let scanWidth = proxy.size.width / 2
                    ZStack(alignment: .bottomLeading) {
                        LinearGradient(
                            colors: [.clear, Color.dmInfo.opacity(0.08), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: sweepWidth)
                            .offset(x: proxy.size.width * (1.4 - 2.6 * sweep))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        LinearGradient(
                            colors: [.clear, Color.dmInfo.opacity(0.4), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: scanWidth, height: m.pt(1.5))
                            .offset(x: proxy.size.width * (-0.5 + 1.5 * eased))
                    }
                }
            }
            .clipShape(shape)
            .allowsHitTesting(false)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.pt(cornerRadius), style: style)
        let toned = floats && tone != nil
        let accented = floats && accentSelection && selected
        shape
            .fill(selected ? (accented ? Color.dmAccent.opacity(0.14) : selectedColor) : (hovering ? Color.dmHover : (toned ? toneFill ?? Color.dmBand : .clear)))
            // With floating panels a selected row carries a hairline edge too.
            .overlay { workingLight(shape) }
            .overlay {
                shape.strokeBorder(
                    accented ? Color.dmAccent.opacity(0.55) : (toned ? (tone ?? .dmDivider) : Color.dmDivider),
                    lineWidth: 1)
                    .opacity(floats && (selected || toned) ? (toned && dimmed ? 0.45 : 1) : 0)
            }
            .onChange(of: pulses && floats && !reduceMotion, initial: true) { _, breathes in
                if breathes {
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { dimmed = false }
                }
            }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.15), value: selected)
    }
}

/// A small square with a name's first letter, tinted by the name, so a
/// list of workspaces can be told apart at a glance.
struct DMInitialTile: View {
    let name: String
    /// A smaller tile, for a row that names its workspace beside its own marks.
    var compact = false
    @Environment(\.dmMetrics) private var m

    /// The tints a tile takes, in the order a name picks from.
    static var tints: [Color] {
        [Color.dmInfo, Color.dmSuccess, Color.dmWarning, Color.dmSpecial, Color.dmCaution, Color.dmLink, Color.dmDanger]
    }

    /// The same name always gets the same tint.
    static func tintIndex(for name: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 9973 } % count
    }

    var body: some View {
        let tint = Self.tints[Self.tintIndex(for: name, count: Self.tints.count)]
        let side = compact ? m.pt(DMIconSize.sessionGlyphLine) : m.size(DMHitSize.compact).width
        Text(verbatim: String(name.prefix(1)).uppercased())
            .font(.dm(compact ? 9 : 10, weight: .bold))
            .foregroundStyle(Color.dmInk.opacity(0.9))
            .frame(width: side, height: compact ? side : m.size(DMHitSize.compact).height)
            .background(tint.opacity(0.28), in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A leading-glyph, title, optional-trailing list row with selection/hover background.
/// Mirrors `SidebarView`'s session/footer rows exactly. Sizes are points at 100%.
struct DMRow: View {
    /// No glyph at all when nil: a row that is fine has nothing to say, and a
    /// column of dots down the sidebar says nothing while looking like an alarm.
    var systemImage: String?
    var iconColor: Color = .dmMuted
    var iconSize: CGFloat = DMIconSize.dot
    /// Drawn in place of `systemImage` when the glyph needs more than a name
    /// and a colour, such as a spoken label.
    var leading: AnyView?
    let title: String
    var subtitle: String?
    var titleColor: Color = .dmRowText
    var selected: Bool = false
    var outerHorizontalPadding: CGFloat = DMRowInset.outer
    /// Replaces the inner leading padding, so a row's glyph can line up with
    /// a header above it.
    var contentLeading: CGFloat?
    /// Pushes trailing to the right and makes the background fill the full width.
    /// List rows (default). The ops footer passes false to hug the text.
    var fillWidth: Bool = true
    var trailing: AnyView?
    /// Shown before `trailing`, and only while the pointer is on the row.
    var trailingHover: AnyView?
    var tap: (() -> Void)?
    /// With a subtitle, keeps `leading` on the title's line instead of
    /// between the two lines, as an editor's file icon sits by the name.
    var leadingOnTitleLine = false
    /// See `DMRowBackground.tone`.
    var tone: Color?
    /// See `DMRowBackground.working`.
    var working = false
    /// See `DMRowBackground.toneFill`.
    var toneFill: Color?
    /// See `DMRowBackground.pulses`.
    var pulses = false
    /// See `DMRowBackground.accentSelection`.
    var accentSelection = false
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    static func stackAlignment(leadingOnTitleLine: Bool, hasSubtitle: Bool) -> VerticalAlignment {
        leadingOnTitleLine && hasSubtitle ? .top : .center
    }

    var body: some View {
        let onTitleLine = Self.stackAlignment(leadingOnTitleLine: leadingOnTitleLine, hasSubtitle: subtitle != nil) == .top
        let content = HStack(alignment: onTitleLine ? .top : .center, spacing: m.space.md) {
            if let leading {
                leading
                    .frame(height: onTitleLine ? m.pt(DMIconSize.sessionGlyphLine) : nil)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.dm(iconSize))
                    .foregroundStyle(iconColor)
            }
            if let subtitle {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.dm(DMMetrics.baseFontSize))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                    Text(verbatim: subtitle)
                        .font(.dm(10.5))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                Text(title)
                    .font(.dm(DMMetrics.baseFontSize))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
            }
            if fillWidth { Spacer() }
            if hovering, let trailingHover { trailingHover }
            if let trailing { trailing }
        }
        .padding(.leading, contentLeading.map { m.pt($0) } ?? m.row.horizontal)
        .padding(.trailing, m.row.horizontal)
        .padding(.vertical, m.row.vertical)
        .background(DMRowBackground(
            selected: selected, hovering: hovering, tone: tone, working: working, toneFill: toneFill, pulses: pulses,
            accentSelection: accentSelection))
        .padding(.horizontal, m.pt(outerHorizontalPadding))
        .contentShape(Rectangle())
        // Hover on the whole row shape, not on the background: children (text,
        // count) sit on top and would otherwise steal the hover from the background.
        .onHover { hovering = $0 }

        // Only attach a tap recognizer when this row owns its tap. Rows wrapped in
        // a Button pass tap == nil, so the Button (not a competing gesture) handles clicks.
        if let tap {
            content.onTapGesture { tap() }
        } else {
            content
        }
    }
}

/// The app's one line. Areas are told apart by spacing and tint first; this
/// is for the rare place where nothing else says where one ends.
struct DMHairline: View {
    var axis: Axis = .horizontal

    var body: some View {
        Rectangle()
            .fill(Color.dmDivider)
            .frame(width: axis == .vertical ? 1 : nil, height: axis == .horizontal ? 1 : nil)
    }
}

/// A table row without a separator: every other row carries a faint tint
/// and the row under the pointer a stronger one.
struct DMTableRow<Content: View>: View {
    let index: Int
    @ViewBuilder var content: () -> Content
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: m.radius.row, style: .continuous)
                    .fill(fill))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }

    private var fill: Color {
        if hovering { return .dmHover }
        return index.isMultiple(of: 2) ? .clear : .dmStripe
    }
}

/// Uppercase-ish muted section title + optional trailing (count/button) + content below.
/// Mirrors `SidebarView`'s group headers/top bar and `ContextPanel`'s sections.
/// Spacing and padding are points at 100% (`DMSectionInset`).
struct DMSection<Label: View, Trailing: View, Content: View>: View {
    var headerSpacing: CGFloat = DMSpace.xs
    var contentSpacing: CGFloat = 0
    var padding: EdgeInsets
    @ViewBuilder var label: () -> Label
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(contentSpacing)) {
            HStack(spacing: m.pt(headerSpacing)) {
                label()
                Spacer()
                trailing()
            }
            content()
        }
        .padding(m.insets(padding))
    }
}

extension DMSection where Trailing == EmptyView {
    init(
        headerSpacing: CGFloat = DMSpace.xs,
        contentSpacing: CGFloat = 0,
        padding: EdgeInsets,
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            headerSpacing: headerSpacing,
            contentSpacing: contentSpacing,
            padding: padding,
            label: label,
            trailing: { EmptyView() },
            content: content
        )
    }
}

extension DMSection where Content == EmptyView {
    init(
        headerSpacing: CGFloat = DMSpace.xs,
        padding: EdgeInsets,
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.init(
            headerSpacing: headerSpacing,
            contentSpacing: 0,
            padding: padding,
            label: label,
            trailing: trailing,
            content: { EmptyView() }
        )
    }
}

/// Muted bold title for a `DMSection` header, e.g. AGENTS, HISTORY.
struct DMSectionLabel: View {
    let text: String
    /// The title of a whole panel rather than of one section in it.
    var panelTitle = false
    @Environment(\.floatingPanels) private var floats

    /// A title written in capitals, as a sentence: floating panels title
    /// their sections in ink, not in small capitals.
    static func sentence(_ text: String) -> String {
        guard text == text.uppercased(), text != text.lowercased() else { return text }
        return text.prefix(1) + text.dropFirst().lowercased()
    }

    @Environment(\.dmSectionTile) private var tile
    @Environment(\.dmMetrics) private var m

    var body: some View {
        HStack(spacing: m.space.md) {
            if floats, let tile { DMSectionTileView(tile: tile) }
            Text(floats ? Self.sentence(text) : text)
                .font(.dm(floats ? (panelTitle ? 15 : 12.5) : 10, weight: floats && !panelTitle ? .semibold : .bold))
                .kerning(floats ? 0 : 0.5)
                .foregroundStyle(floats ? Color.dmInk : Color.dmMuted)
        }
    }
}

/// The small tinted icon before a card's title in a floating context panel.
struct DMSectionTile: Equatable {
    let systemImage: String
    let tint: Color

    /// The tile of one of the app's own context widgets; nil for the rest,
    /// which keep a bare title.
    static func forWidget(type: String) -> DMSectionTile? {
        switch type.split(separator: "/").last.map(String.init) ?? type {
        case "shortcuts": return DMSectionTile(systemImage: "bolt.fill", tint: .dmAccent)
        case "pull-requests": return DMSectionTile(systemImage: "arrow.triangle.pull", tint: .dmSuccess)
        case "ask": return DMSectionTile(systemImage: "text.bubble", tint: .dmLink)
        case "links": return DMSectionTile(systemImage: "link", tint: .dmSpecial)
        case "monitors": return DMSectionTile(systemImage: "eye", tint: .dmInfo)
        case "shells": return DMSectionTile(systemImage: "terminal", tint: .dmInfo)
        case "sub-agents": return DMSectionTile(systemImage: "person.2", tint: .dmInfo)
        case "todo": return DMSectionTile(systemImage: "checklist", tint: .dmCaution)
        default: return nil
        }
    }
}

private struct DMSectionTileKey: EnvironmentKey {
    static var defaultValue: DMSectionTile? { nil }
}

extension EnvironmentValues {
    var dmSectionTile: DMSectionTile? {
        get { self[DMSectionTileKey.self] }
        set { self[DMSectionTileKey.self] = newValue }
    }
}

/// Drawn by `DMSectionLabel`; on its own before a title that is not a
/// section's name, such as a branch.
struct DMSectionTileView: View {
    let tile: DMSectionTile
    @Environment(\.dmMetrics) private var m

    var body: some View {
        let side = m.pt(22)
        Image(systemName: tile.systemImage)
            .font(.dm(11, weight: .semibold))
            .foregroundStyle(tile.tint)
            .frame(width: side, height: side)
            .background(tile.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Muted bold value on the trailing edge of a `DMSection` header, e.g. a count.
struct DMSectionValue: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.dm(10, weight: .bold))
            .foregroundStyle(Color.dmMuted)
    }
}

/// Small capsule label, e.g. CI status or a source badge. Mirrors `ContextPanel`'s pills.
/// Paddings are points at 100%.
struct DMPill: View {
    let text: String
    let color: Color
    var font: Font = .dm(10, weight: .semibold)
    var backgroundOpacity: Double = 0.15
    var horizontalPadding: CGFloat = DMSpace.sm
    var verticalPadding: CGFloat = 1
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, m.pt(horizontalPadding))
            .padding(.vertical, m.pt(verticalPadding))
            .background(color.opacity(backgroundOpacity), in: Capsule())
    }
}

/// Thin rounded progress bar, e.g. plan done/total. Mirrors `ContextPanel.progressBar`.
/// `barHeight` and `cornerRadius` are points at 100%.
struct DMProgressBar: View {
    let done: Int
    let total: Int
    var fillColor: Color = Color.dmSuccess
    var trackColor: Color = .dmDivider
    var barHeight: CGFloat = 5
    var cornerRadius: CGFloat = 3
    @Environment(\.dmMetrics) private var m

    /// How full the bar is, from 0 to 1. A zero or negative total reads as
    /// "nothing to do", not as division by zero.
    static func fraction(done: Int, total: Int) -> Double {
        guard total > 0 else { return 0 }
        return min(max(Double(done) / Double(total), 0), 1)
    }

    var body: some View {
        // The fill is scaled, not measured: a `GeometryReader` here reported the
        // width of a container the bar was not drawn in, so the track spanned
        // the window while the fill stopped at the sidebar's edge.
        RoundedRectangle(cornerRadius: m.pt(cornerRadius))
            .fill(trackColor)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: m.pt(cornerRadius))
                    .fill(fillColor)
                    .scaleEffect(
                        x: Self.fraction(done: done, total: total), y: 1, anchor: .leading)
            }
            .frame(maxWidth: .infinity)
            .frame(height: m.pt(barHeight))
    }
}

/// String-valued stat bubble, e.g. "14.8 / 31 GB". Mirrors `HomeView`'s private `StatBubble`.
struct DMStatBubble: View {
    let value: String
    let label: String
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(spacing: m.pt(3)) {
            Text(verbatim: value)
                .font(.dm(24, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.dm(12, weight: .medium))
                .foregroundStyle(Color.dmInk.opacity(0.75))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, m.pt(14))
        .padding(.horizontal, m.space.xl)
        .dmGlass(radius: DMRadius.bubble, stroke: Color.dmInk.opacity(0.15))
    }
}

/// Floating background-task toast. Moved verbatim from `ContentView.ToastCard`.
struct DMToastCard: View {
    let task: BGTask

    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            HStack(spacing: m.row.horizontal) {
                Text(task.label)
                    .font(.dm(12, weight: .semibold))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: m.space.sm)
                if task.isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.dmSuccess)
                        .font(.dm(12))
                } else if let detail = task.detail {
                    Text(verbatim: detail)
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                } else if task.showsCount {
                    // `Text("\(int)")` localizes: pt-BR renders 5182 as 5.182.
                    Text(verbatim: "\(task.completed) of \(task.total)")
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                }
            }
            // The app's own bar, not the system one: the native linear
            // ProgressView drew its track across the window while the fill
            // stopped short.
            DMProgressBar(done: task.completed, total: task.total, fillColor: Color.dmAccent)
        }
        // The card is as wide as its bar, and no wider. The `Spacer` that pushes
        // the count to the right would otherwise take every point on offer, and the
        // card stretched to the window's edge with a short bar sitting in it.
        .frame(width: m.card.toast, alignment: .leading)
        .dmToastChrome()
    }
}
