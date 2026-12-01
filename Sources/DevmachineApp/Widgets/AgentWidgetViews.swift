import SwiftUI
import DevmachineCore

private struct WidgetIsMeasureCopyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True for the unseen copy the canvas draws only to measure a widget's
    /// natural height: it must start nothing.
    var widgetIsMeasureCopy: Bool {
        get { self[WidgetIsMeasureCopyKey.self] }
        set { self[WidgetIsMeasureCopyKey.self] = newValue }
    }
}

/// One widget's hold on `FocusStore`'s viewer count. The view tells it what
/// it sees; it calls `begin` and `end` only when the hold changes, so a
/// widget that hides, turns its page or is minimized always gives back the
/// one viewer it took.
@MainActor
final class FocusViewerHold {
    private var lease = ViewerLease()
    private var isShown = false
    private var isCurrentPage = true
    private var isMeasureCopy = false

    func appeared(isCurrentPage: Bool, isMeasureCopy: Bool, begin: () -> Void, end: () -> Void) {
        isShown = true
        self.isCurrentPage = isCurrentPage
        self.isMeasureCopy = isMeasureCopy
        apply(begin: begin, end: end)
    }

    func pageChanged(isCurrent: Bool, begin: () -> Void, end: () -> Void) {
        isCurrentPage = isCurrent
        apply(begin: begin, end: end)
    }

    func disappeared(begin: () -> Void, end: () -> Void) {
        isShown = false
        apply(begin: begin, end: end)
    }

    private func apply(begin: () -> Void, end: () -> Void) {
        let wanted = ViewerLease.wants(isCurrentPage: isCurrentPage, isShown: isShown, isMeasureCopy: isMeasureCopy)
        switch lease.set(wanted) {
        case .begin?: begin()
        case .end?: end()
        case nil: break
        }
    }
}

private struct FocusViewerModifier: ViewModifier {
    let store: FocusStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.homePageIsCurrent) private var isCurrentPage
    @Environment(\.widgetIsMeasureCopy) private var isMeasureCopy
    @State private var hold = FocusViewerHold()

    func body(content: Content) -> some View {
        content
            .onAppear {
                hold.appeared(
                    isCurrentPage: isCurrentPage, isMeasureCopy: isMeasureCopy,
                    begin: { store.begin(model: model) }, end: { store.end() })
            }
            .onChange(of: isCurrentPage) { _, current in
                hold.pageChanged(isCurrent: current, begin: { store.begin(model: model) }, end: { store.end() })
            }
            .onDisappear { hold.disappeared(begin: { store.begin(model: model) }, end: { store.end() }) }
    }
}

extension View {
    /// Counts this widget as a viewer of the agent screens while it is drawn
    /// on the Home page in front, and at no other time.
    func focusViewer(_ store: FocusStore) -> some View {
        modifier(FocusViewerModifier(store: store))
    }
}

/// Where a press on an agent widget lands. A detached Home is a panel that
/// never takes key, so the main window is brought forward by hand.
@MainActor
enum AgentWidgetOpen {
    static func session(_ session: FocusSession, in model: AppModel, detached: Bool) {
        if detached { MainWindowOpener.open() }
        FocusPage.open(session, in: model)
    }

    static func page(_ page: AppPage, in model: AppModel, detached: Bool) {
        if detached, !(page == .focus && DetachedPlaces.shared.isDetached(.focus)) { MainWindowOpener.open() }
        model.showPage(page)
    }
}

enum AgentWidgetMetrics {
    /// Home also runs on a touch display: nothing to press is under 44 pt.
    static let touch: CGFloat = CGFloat(ControlTileLayout.touchTarget)
    static let sessionRow: CGFloat = 44
    static let moreLine: CGFloat = 20
}

/// The card every agent widget draws in: a title row, a short detail at its
/// end, and the content under it.
struct AgentWidgetCard<Content: View>: View {
    let icon: String
    let title: String
    var detail: String?
    var hugs = false
    var onTitle: (() -> Void)?
    @ViewBuilder let content: () -> Content
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            header
            content()
        }
        .padding(m.space.md)
        .frame(maxWidth: .infinity, maxHeight: hugs ? nil : .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: m.radius.card))
        .dmGlass(radius: DMRadius.card, stroke: Color.dmInk.opacity(0.15))
    }

    private var header: some View {
        HStack(spacing: m.space.sm) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: icon)
            }
            .font(.dm(12, weight: .semibold))
            .foregroundStyle(Color.dmInk)
            .lineLimit(1)
            Spacer(minLength: m.space.xs)
            if let detail {
                Text(verbatim: detail)
                    .font(.dm(11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTitle?() }
    }
}

/// A button a finger can hit: at least 44 pt high, as wide as its row.
struct AgentTouchButton: View {
    enum Look { case plain, primary, quiet }

    let title: String
    var badge: String?
    var detail: String?
    var look: Look = .plain
    let action: () -> Void
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
                if let badge {
                    Text(verbatim: badge)
                        .font(.dm(11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(foreground.opacity(0.7))
                }
                VStack(alignment: .leading, spacing: m.space.xxs) {
                    Text(verbatim: title)
                        .font(.dm(12, weight: .medium))
                        .foregroundStyle(foreground)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let detail, !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.dm(11))
                            .foregroundStyle(foreground.opacity(0.7))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, m.space.md)
            .padding(.vertical, m.space.xs)
            .frame(maxWidth: .infinity, minHeight: max(AgentWidgetMetrics.touch, m.pt(AgentWidgetMetrics.touch)), alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var foreground: Color {
        switch look {
        case .plain: return Color.dmInk
        case .primary: return Color.dmOnAccent
        case .quiet: return Color.dmMuted
        }
    }

    private var fill: Color {
        switch look {
        case .plain: return Color.dmActive
        case .primary: return Color.dmAccent
        case .quiet: return Color.dmHover
        }
    }
}

// MARK: - Approvals

struct AgentApprovalsWidgetView: View {
    let size: CGSize
    var hugs = false
    @ObservedObject private var store = FocusStore.shared
    @EnvironmentObject private var model: AppModel
    @Environment(\.isDetachedWindow) private var detached
    @State private var armed: ArmedAnswer?

    var body: some View {
        let cards = store.cards
        AgentApprovalsContent(
            cards: cards, hasRead: store.hasRead || DemoMode.isActive,
            since: Dictionary(uniqueKeysWithValues: cards.compactMap { card in store.waitingSince(card).map { (card.id, $0) } }),
            errors: store.sendErrors, armed: armed, size: size, hugs: hugs,
            onOption: { option, card in tapped(option, on: card) },
            onConfirm: { card in confirm(card) },
            onCancel: { armed = nil },
            onOpen: { AgentWidgetOpen.session($0.session, in: model, detached: detached) },
            onTitle: { AgentWidgetOpen.page(.focus, in: model, detached: detached) })
        .focusViewer(store)
        .task(id: armed) {
            guard armed != nil else { return }
            try? await Task.sleep(for: .seconds(ArmedAnswer.expires))
            if !Task.isCancelled { armed = nil }
        }
    }

    private func tapped(_ option: AgentAsk.Option, on card: FocusCard) {
        switch AnswerTap.option(option, card: card.id, ask: card.ask, armed: armed, at: Date()) {
        case .send:
            armed = nil
            store.choose(option, on: card)
        case let .arm(next):
            armed = next
        }
    }

    private func confirm(_ card: FocusCard) {
        guard let armed, armed.confirms(card: card.id, option: armed.option, at: Date()),
              let option = card.ask.options.first(where: { $0.number == armed.option })
        else { return }
        self.armed = nil
        store.choose(option, on: card)
    }
}

struct AgentApprovalsContent: View {
    let cards: [FocusCard]
    let hasRead: Bool
    var since: [String: Date] = [:]
    var errors: [String: String] = [:]
    var armed: ArmedAnswer?
    let size: CGSize
    var hugs = false
    var onOption: (AgentAsk.Option, FocusCard) -> Void = { _, _ in }
    var onConfirm: (FocusCard) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onOpen: (FocusCard) -> Void = { _ in }
    var onTitle: () -> Void = {}
    @Environment(\.dmMetrics) private var m

    static let title = "Waiting for you"

    static func summary(_ card: FocusCard) -> String {
        "\(card.session.name): \(AgentAskCopy.asked(card.ask))"
    }

    static func confirmLine(_ option: AgentAsk.Option, card: FocusCard) -> String {
        "Send “\(option.label)” to \(card.session.name)?"
    }

    var body: some View {
        AgentWidgetCard(
            icon: "hand.raised", title: Self.title, detail: cards.isEmpty ? nil : "\(cards.count)", hugs: hugs,
            onTitle: onTitle
        ) {
            if cards.isEmpty {
                Text(verbatim: hasRead ? "Nothing waits for you" : "Reading the sessions…")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(2)
            } else if !AgentWidgetDensity.showsRows(width: size.width / m.pt(1), height: size.height / m.pt(1), hugs: hugs) {
                compact(cards[0])
            } else if hugs {
                rows
            } else {
                ScrollView(.vertical) { rows }
            }
        }
    }

    /// Too small for a button a finger can hit: the card says who asks, and
    /// a press opens that session.
    private func compact(_ card: FocusCard) -> some View {
        Text(verbatim: Self.summary(card))
            .font(.dm(11))
            .foregroundStyle(Color.dmRowText)
            .lineLimit(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { onOpen(card) }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            ForEach(cards) { card in row(card) }
        }
    }

    private func row(_ card: FocusCard) -> some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            VStack(alignment: .leading, spacing: m.space.xs) {
                HStack(spacing: m.space.sm) {
                    DMPill(text: card.ask.kind.title, color: card.ask.kind.color)
                    Text(verbatim: card.session.name)
                        .font(.dm(12, weight: .semibold))
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                    Text(verbatim: card.session.workspace)
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                    Spacer(minLength: m.space.xs)
                    if let start = since[card.id] {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(verbatim: AgentAge.short(since: start, now: context.date))
                                .font(.dm(11))
                                .monospacedDigit()
                                .foregroundStyle(Color.dmMuted)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.dm(10, weight: .semibold))
                        .foregroundStyle(Color.dmMuted)
                }
                Text(verbatim: AgentAskCopy.asked(card.ask))
                    .font(.dm(12))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: max(AgentWidgetMetrics.touch, m.pt(AgentWidgetMetrics.touch)), alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onOpen(card) }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(verbatim: "Open \(card.session.name)"))

            ForEach(card.ask.options) { option in
                AgentTouchButton(
                    title: option.label, badge: "\(option.number)", detail: option.detail,
                    look: isArmed(option, card) ? .quiet : .plain
                ) { onOption(option, card) }
            }
            if let armed, armed.card == card.id, let option = card.ask.options.first(where: { $0.number == armed.option }) {
                confirmBar(option, card: card)
            }
            if let error = errors[card.session.id] {
                Text(verbatim: "The answer did not reach the session: \(error)")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmDanger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(m.space.sm)
        .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
    }

    private func isArmed(_ option: AgentAsk.Option, _ card: FocusCard) -> Bool {
        armed?.card == card.id && armed?.option == option.number
    }

    private func confirmBar(_ option: AgentAsk.Option, card: FocusCard) -> some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            Label {
                Text(verbatim: Self.confirmLine(option, card: card))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.dm(11, weight: .semibold))
            .foregroundStyle(Color.dmWarning)
            HStack(spacing: m.space.sm) {
                AgentTouchButton(title: "Cancel", look: .quiet, action: onCancel)
                AgentTouchButton(title: "Confirm", look: .primary) { onConfirm(card) }
            }
        }
    }
}

// MARK: - Sessions by state

struct AgentSessionsWidgetView: View {
    let size: CGSize
    var hugs = false
    @ObservedObject private var store = FocusStore.shared
    @EnvironmentObject private var model: AppModel
    @Environment(\.isDetachedWindow) private var detached

    var body: some View {
        AgentSessionsContent(
            sessions: store.sessions, hasRead: store.hasRead || DemoMode.isActive, size: size, hugs: hugs,
            onOpen: { AgentWidgetOpen.session($0, in: model, detached: detached) },
            onTitle: { AgentWidgetOpen.page(.focus, in: model, detached: detached) })
        .focusViewer(store)
    }
}

extension AgentStateKind {
    var color: Color {
        switch self {
        case .waiting: return Color.dmWarning
        case .working: return Color.dmInfo
        case .ended: return Color.dmSuccess
        case .idle: return Color.dmMuted
        }
    }

    /// A shape per state, so a row reads without its colour.
    var symbol: String {
        switch self {
        case .waiting: return "exclamationmark.bubble.fill"
        case .working: return "bolt.fill"
        case .ended: return "checkmark.circle.fill"
        case .idle: return "moon.zzz.fill"
        }
    }
}

struct AgentSessionsContent: View {
    let sessions: [FocusSession]
    let hasRead: Bool
    let size: CGSize
    var hugs = false
    var onOpen: (FocusSession) -> Void = { _ in }
    var onTitle: () -> Void = {}
    @Environment(\.dmMetrics) private var m

    static let title = "Agent sessions"
    static let rowSpacing: CGFloat = 4
    /// The card's padding, its title row and the counts above the rows, in
    /// points at 100%: what a capped frame has left is for rows.
    static let chromeHeight: CGFloat = 60

    /// Waiting first, then working, ended and idle; the store's order within one state.
    static func ordered(_ sessions: [FocusSession]) -> [FocusSession] {
        sessions.enumerated()
            .sorted { (AgentStateKind($0.element.state), $0.offset) < (AgentStateKind($1.element.state), $1.offset) }
            .map(\.element)
    }

    static func shown(of count: Int, boardHeight: CGFloat) -> Int {
        AgentRowFit.shown(
            of: count, rowHeight: Double(AgentWidgetMetrics.sessionRow), spacing: Double(rowSpacing),
            in: Double(boardHeight - chromeHeight), moreLine: Double(AgentWidgetMetrics.moreLine))
    }

    var body: some View {
        let counts = AgentStateCounts(sessions.map(\.state))
        let rows = AgentWidgetDensity.showsRows(width: size.width / m.pt(1), height: size.height / m.pt(1), hugs: hugs)
        AgentWidgetCard(
            icon: "rectangle.stack.person.crop", title: Self.title,
            detail: sessions.isEmpty || rows ? nil : "\(sessions.count)", hugs: hugs, onTitle: onTitle
        ) {
            if sessions.isEmpty {
                Text(verbatim: hasRead ? "No coding agent session is open" : "Reading the sessions…")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(2)
            } else if !rows {
                Text(verbatim: counts.line)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTitle)
            } else {
                countsRow(counts)
                list
            }
        }
    }

    private func countsRow(_ counts: AgentStateCounts) -> some View {
        HStack(spacing: m.space.md) {
            ForEach(counts.shown, id: \.self) { kind in
                HStack(spacing: m.space.xs) {
                    Image(systemName: kind.symbol)
                        .font(.dm(10))
                        .foregroundStyle(kind.color)
                    Text(verbatim: "\(counts.count(kind)) \(kind.countWord)")
                        .font(.dm(11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.dmRowText)
                        .lineLimit(1)
                }
            }
        }
        .minimumScaleFactor(0.8)
    }

    @ViewBuilder private var list: some View {
        let ordered = Self.ordered(sessions)
        let shown = hugs ? ordered.count : Self.shown(of: ordered.count, boardHeight: size.height / m.pt(1))
        VStack(alignment: .leading, spacing: m.pt(Self.rowSpacing)) {
            ForEach(ordered.prefix(shown)) { session in row(session) }
            if shown < ordered.count {
                Text(verbatim: "+\(ordered.count - shown) more")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .frame(maxWidth: .infinity, minHeight: m.pt(AgentWidgetMetrics.moreLine), alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTitle)
            }
        }
    }

    private func row(_ session: FocusSession) -> some View {
        let kind = AgentStateKind(session.state)
        return Button {
            onOpen(session)
        } label: {
            HStack(spacing: m.space.sm) {
                Image(systemName: kind.symbol)
                    .font(.dm(12))
                    .foregroundStyle(kind.color)
                    .frame(width: m.pt(18))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: m.space.sm) {
                        Text(verbatim: session.name)
                            .font(.dm(12, weight: .semibold))
                            .foregroundStyle(Color.dmInk)
                            .lineLimit(1)
                        Text(verbatim: session.workspace)
                            .font(.dm(11))
                            .foregroundStyle(Color.dmMuted)
                            .lineLimit(1)
                    }
                    Text(verbatim: AgentStateCounts.detail(of: session.state))
                        .font(.dm(11))
                        .foregroundStyle(kind == .idle ? Color.dmMuted : Color.dmRowText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, m.space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: m.pt(AgentWidgetMetrics.sessionRow))
            .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(session.name), \(AgentStateCounts.detail(of: session.state))"))
    }
}
