import SwiftUI
import DevmachineCore

/// One screen for every coding agent. The page lists what waits for the
/// person and every session; the first thing that waits opens over it as a
/// dialog, and answering it brings the next one.
struct FocusPage: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var windowFloats
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: FocusStore = .shared
    @ObservedObject var island: FocusIslandController = .shared
    @ObservedObject private var settings = SettingsStore.shared
    @State private var chosenID: String?
    @State private var showsDialog = true
    @State private var openedSessionID: String?

    /// The page's own window is not under the main window's root, which is
    /// what sets `floatingPanels`, so the setting itself counts too.
    private var floats: Bool { windowFloats || (settings.settings?.floatingPanels ?? AppSettings.floatingPanelsDefault) }

    var body: some View {
        let cards = store.cards
        let front = openedSessionID.flatMap(store.card(forSession:))
            ?? cards.first { $0.id == chosenID } ?? cards.first
        ZStack {
            if floats {
                FocusBoard(
                    cards: cards, sessions: store.sessions.sorted { $0.rank < $1.rank }, hasRead: store.hasRead,
                    islandOn: island.isEnabled, toggleIsland: { island.setEnabled(!island.isEnabled) },
                    choose: { card in
                        openedSessionID = nil
                        chosenID = card.id
                        showsDialog = true
                    },
                    open: open, tapped: tapped)
            } else {
                overview(cards: cards)
                    .padding(m.space.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if showsDialog, let front {
                Color.dmShade.opacity(0.6)
                    .contentShape(Rectangle())
                    .onTapGesture { closeDialog() }
                    .transition(.opacity)
                FocusDialog(
                    card: front, position: (cards.firstIndex(of: front) ?? 0) + 1,
                    total: cards.contains(front) ? cards.count : 1,
                    store: store, open: open, step: { step($0, from: front, in: cards) },
                    close: closeDialog)
                    .id(front.id)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.96).combined(with: .opacity),
                        removal: .opacity))
                    .padding(m.space.xl)
            }
        }
        .animation(.easeOut(duration: 0.18), value: front?.id)
        .animation(.easeOut(duration: 0.18), value: showsDialog)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.dmContentBg)
        .environment(\.floatingPanels, floats)
        .onAppear { store.begin(model: model) }
        .task(id: FocusHooksInstaller.machines(of: store.sessions)) {
            guard !DemoMode.isActive, NSClassFromString("XCTestCase") == nil else { return }
            await FocusHooksInstaller.shared.check(FocusHooksInstaller.machines(of: store.sessions))
        }
        .onDisappear { store.end() }
        .onChange(of: cards.isEmpty) { _, empty in if empty { showsDialog = true } }
        .onChange(of: front?.session.id) { _, id in if id != openedSessionID { openedSessionID = nil } }
        .onExitCommand(perform: closeDialog)
    }

    private func closeDialog() {
        showsDialog = false
        openedSessionID = nil
    }

    private func tapped(_ session: FocusSession) {
        // With floating panels a tile that waits says "Answer", so a menu
        // opens the dialog too; otherwise only a turn that ended does.
        guard case let .asking(ask) = session.state else { return open(session) }
        let answers = ask.kind == .finished
            || (floats && ask.needsPerson && store.card(forSession: session.id) != nil)
        guard answers else { return open(session) }
        openedSessionID = session.id
        showsDialog = true
    }

    private func step(_ offset: Int, from front: FocusCard, in cards: [FocusCard]) {
        guard let index = cards.firstIndex(of: front), !cards.isEmpty else { return }
        chosenID = cards[(index + offset + cards.count) % cards.count].id
    }

    static func counts(waiting: Int, working: Int, sessions: Int) -> String {
        guard sessions > 0 else { return "" }
        return "\(waiting) waiting · \(working) working · \(sessions) sessions"
    }

    private func overview(cards: [FocusCard]) -> some View {
        VStack(alignment: .leading, spacing: m.space.xl) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                Text(verbatim: SidebarNav.allInOneTitle)
                    .font(.dm(26, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                Text(verbatim: FocusPage.counts(
                    waiting: cards.count, working: store.workingCount, sessions: store.sessions.count))
                    .font(.dm(14))
                    .foregroundStyle(Color.dmMuted)
                Spacer(minLength: m.space.md)
                DetachButton(place: .focus)
                DMButton(
                    island.isEnabled ? "Island on" : "Island off",
                    systemImage: island.isEnabled ? "bell.fill" : "bell.slash", variant: .ghost
                ) { island.setEnabled(!island.isEnabled) }
            }
            FocusHooksRow(machines: FocusHooksInstaller.machines(of: store.sessions))
            if store.sessions.isEmpty {
                Text(verbatim: store.hasRead
                    ? "No coding agent is running. A session that runs Claude Code shows here."
                    : "Reading your sessions…")
                    .font(.dm(15))
                    .foregroundStyle(Color.dmMuted)
            }
            if !cards.isEmpty {
                section("Waiting for you") {
                    ForEach(cards) { card in
                        FocusWaitingTile(card: card)
                            .onTapGesture {
                                openedSessionID = nil
                                chosenID = card.id
                                showsDialog = true
                            }
                    }
                }
            }
            if !store.sessions.isEmpty {
                sessionGrid(store.sessions.sorted { $0.rank < $1.rank })
            }
        }
    }

    /// Every session at once: the fewest columns that still fit all of them
    /// in the height there is, side by side from two sessions on. Only when
    /// the tiles would get too short does the grid scroll.
    static func gridShape(count: Int, width: CGFloat, height: CGFloat, gap: CGFloat, minWidth: CGFloat, minHeight: CGFloat)
        -> (columns: Int, tileHeight: CGFloat) {
        let widest = max(1, Int((width + gap) / (minWidth + gap)))
        let most = max(1, min(count, widest))
        for columns in min(2, most)...most {
            let rows = CGFloat((count + columns - 1) / columns)
            let tileHeight = (height - gap * (rows - 1)) / rows
            if tileHeight >= minHeight { return (columns, tileHeight.rounded(.down)) }
        }
        return (most, minHeight)
    }

    private func sessionGrid(_ sessions: [FocusSession]) -> some View {
        GeometryReader { proxy in
            let shape = FocusPage.gridShape(
                count: sessions.count, width: proxy.size.width, height: proxy.size.height,
                gap: m.space.md, minWidth: m.pt(340), minHeight: m.pt(210))
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: m.space.md), count: shape.columns),
                    spacing: m.space.md
                ) {
                    ForEach(sessions) { session in
                        FocusSessionTile(session: session) { open(session) }
                            .frame(height: shape.tileHeight)
                            .onTapGesture { tapped(session) }
                    }
                }
            }
        }
    }

    private func section<Content: View>(
        _ title: String, minimum: CGFloat = 340, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            Text(verbatim: title.uppercased())
                .font(.dm(12, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(Color.dmMuted)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: m.pt(minimum)), spacing: m.space.md, alignment: .top)],
                alignment: .leading, spacing: m.space.md, content: content)
        }
    }

    private func open(_ session: FocusSession) {
        FocusPage.open(session, in: model)
    }

    /// `clickSession` on the session already open goes back home, so that
    /// one only leaves the page.
    static func open(_ session: FocusSession, in model: AppModel) {
        if model.selection == session.item {
            model.activePage = nil
        } else if case let .session(alias, name) = session.item {
            model.clickSession(SessionRef(alias: alias, name: name))
        } else {
            model.selection = session.item
        }
    }
}

extension AgentAsk.Kind {
    var title: String { self == .choice ? "Question" : "Turn ended" }
    var color: Color { self == .choice ? Color.dmWarning : Color.dmSuccess }
}

struct FocusDialog: View {
    let card: FocusCard
    let position: Int
    let total: Int
    @ObservedObject var store: FocusStore
    let open: (FocusSession) -> Void
    let step: (Int) -> Void
    let close: () -> Void
    var closeTitle = "See all"
    @Environment(\.dmMetrics) private var m
    @EnvironmentObject private var model: AppModel
    @State private var draft = ""
    @State private var draftHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleBar
            VStack(alignment: .leading, spacing: m.space.lg) {
                if !card.ask.context.isEmpty { context }
                if !card.ask.question.isEmpty {
                    Text(verbatim: card.ask.question)
                        .font(.dm(17, weight: .semibold))
                        .foregroundStyle(Color.dmInk)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !card.ask.options.isEmpty {
                    VStack(spacing: m.space.sm) {
                        ForEach(card.ask.options) { option in
                            FocusOptionRow(option: option) { store.choose(option, on: card) }
                        }
                    }
                }
                if card.ask.kind == .finished {
                    FlowLayout {
                        ForEach(store.suggestions[card.id] ?? [], id: \.self) { reply in
                            DMButton(reply, systemImage: "sparkles", variant: .outline, size: .large) {
                                store.reply(reply, to: card)
                            }
                        }
                        ForEach(store.quickReplies, id: \.self) { reply in
                            DMButton(reply, variant: .ghost, size: .large) { store.reply(reply, to: card) }
                                .contextMenu { Button("Remove") { store.removeQuickReply(reply) } }
                        }
                    }
                    if store.suggesting.contains(card.id) {
                        HStack(spacing: m.space.sm) {
                            ProgressView().controlSize(.small)
                            Text(verbatim: "Thinking of answers…")
                                .font(.dm(13))
                                .foregroundStyle(Color.dmMuted)
                        }
                    }
                }
                answer
                if let error = store.sendErrors[card.session.id] {
                    Text(verbatim: "The answer did not reach the session: \(error)")
                        .font(.dm(13))
                        .foregroundStyle(Color.dmDanger)
                        .textSelection(.enabled)
                }
            }
            .padding(m.space.xl)
        }
        .frame(maxWidth: m.pt(900), alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: m.radius.card, style: .continuous))
        .dmSurface(Color.dmRaised, radius: DMRadius.card, style: .continuous)
        .background(alignment: .bottom) { FocusStackEdges(count: total - 1) }
        .onAppear {
            store.suggest(for: card)
        }
    }

    private var titleBar: some View {
        HStack(spacing: m.space.md) {
            DMPill(text: card.ask.kind.title, color: card.ask.kind.color, font: .dm(12, weight: .semibold))
            Text(verbatim: card.session.name)
                .font(.dm(16, weight: .semibold))
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
            Text(verbatim: card.session.workspace)
                .font(.dm(14))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
            Spacer(minLength: m.space.md)
            if total > 1 {
                DMButton(icon: "chevron.left", label: "Previous", size: .regular) { step(-1) }
                Text(verbatim: "\(position) of \(total)")
                    .font(.dm(13, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.dmMuted)
                DMButton(icon: "chevron.right", label: "Next", size: .regular) { step(1) }
            }
            DMButton(closeTitle, variant: .ghost, action: close)
            DMButton("Open session", variant: .ghost) { open(card.session) }
            DMButton("Skip", variant: .outline) { store.dismiss(card) }
        }
        .padding(.horizontal, m.space.xl)
        .padding(.vertical, m.space.md)
        .background(Color.dmBand)
    }

    private var context: some View {
        ScrollView {
            Text(verbatim: card.ask.context)
                .font(.dm(14))
                .foregroundStyle(Color.dmRowText)
                .lineSpacing(m.pt(4))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .frame(maxHeight: m.pt(460))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var answer: some View {
        HStack(alignment: .bottom, spacing: m.space.md) {
            FocusAnswerEditor(
                text: $draft, contentHeight: $draftHeight, fontSize: DMFont.size(16), onSubmit: send,
                onAttach: { attachments in
                    store.attach(
                        attachments, to: card,
                        policy: model.uploadStoragePolicy(for: card.session.item.terminalKind)
                    ) { draft += (draft.isEmpty || draft.hasSuffix(" ") || draft.hasSuffix("\n") ? "" : " ") + $0 }
                })
                .frame(height: min(max(draftHeight, m.pt(84)), m.pt(260)))
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text(verbatim: store.attaching.contains(card.session.id)
                            ? "Sending the file…"
                            : "Answer in your own words. Shift-Return for a new line, ⌘V for a file or image.")
                            .font(.dm(16))
                            .foregroundStyle(Color.dmMuted)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, m.space.lg)
                .padding(.vertical, m.space.md)
                .dmSurface(Color.dmSelection, radius: DMRadius.tile, style: .continuous)
            if card.ask.kind == .finished {
                DMButton(icon: "plus", label: "Keep this answer as a button") { store.addQuickReply(draft) }
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            DMButton("Send", size: .large, action: send)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func send() {
        store.reply(draft, to: card)
        draft = ""
    }
}

/// The edges of the cards behind the dialog, the way stacked notifications
/// show there is more.
private struct FocusStackEdges: View {
    let count: Int
    @Environment(\.dmMetrics) private var m

    var body: some View {
        ZStack(alignment: .bottom) {
            if count > 1 { edge(depth: 2) }
            if count > 0 { edge(depth: 1) }
        }
        .allowsHitTesting(false)
    }

    private func edge(depth: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: m.radius.card, style: .continuous)
            .fill(Color.dmRaised.opacity(1.0 - 0.3 * Double(depth)))
            .frame(height: m.pt(40))
            .padding(.horizontal, m.pt(18) * depth)
            .offset(y: m.pt(9) * depth)
    }
}

private struct FocusOptionRow: View {
    let option: AgentAsk.Option
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                DMKeyCap(key: String(option.number))
                VStack(alignment: .leading, spacing: m.pt(2)) {
                    Text(verbatim: option.label)
                        .font(.dm(16, weight: .medium))
                        .foregroundStyle(Color.dmInk)
                    if let detail = option.detail {
                        Text(verbatim: detail)
                            .font(.dm(13))
                            .foregroundStyle(Color.dmMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, m.space.lg)
            .padding(.vertical, m.space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                hovered ? Color.dmActive : Color.clear,
                in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous)
                    .strokeBorder(hovered ? Color.dmInk.opacity(0.45) : Color.dmInk.opacity(0.2), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct FocusTile<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dmMetrics) private var m
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.sm, content: content)
            .padding(m.space.lg)
            .frame(maxWidth: .infinity, minHeight: m.pt(110), alignment: .topLeading)
            .background(
                hovered ? Color.dmActive : Color.dmHover,
                in: RoundedRectangle(cornerRadius: m.radius.toast, style: .continuous))
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

private struct FocusWaitingTile: View {
    let card: FocusCard
    @Environment(\.dmMetrics) private var m

    var body: some View {
        FocusTile {
            HStack(spacing: m.space.sm) {
                DMPill(text: card.ask.kind.title, color: card.ask.kind.color, font: .dm(12, weight: .semibold))
                Text(verbatim: card.session.name)
                    .font(.dm(15, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                Text(verbatim: card.session.workspace)
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
            Text(verbatim: card.ask.question.isEmpty ? card.ask.context : card.ask.question)
                .font(.dm(14))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(3)
        }
    }
}

struct FocusSessionTile: View {
    let session: FocusSession
    let open: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovered = false

    static let shownLines = 40

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            HStack(spacing: m.space.md) {
                stateLabel
                Text(verbatim: session.name)
                    .font(.dm(16, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                Text(verbatim: session.workspace)
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
                Spacer(minLength: m.space.sm)
                DMButton("Open session", variant: .ghost, size: .small, action: open)
            }
            if let footer = session.footer {
                Text(verbatim: footer)
                    .font(.dm(12, design: .monospaced))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
            if let prompt = session.lastPrompt {
                HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
                    Text(verbatim: "You")
                        .font(.dm(12, weight: .semibold))
                        .foregroundStyle(Color.dmMuted)
                    Text(verbatim: prompt)
                        .font(.dm(14))
                        .foregroundStyle(Color.dmRowText)
                        .lineLimit(1)
                }
            }
            // The lines are an overlay so they never size the tile: as a
            // child they asked for their full height and spilled over the
            // tiles around them.
            Color.dmBand
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomLeading) { transcript.padding(m.space.md) }
                .clipShape(RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
                .allowsHitTesting(false)
        }
        .padding(m.space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            hovered ? Color.dmActive : Color.dmHover,
            in: RoundedRectangle(cornerRadius: m.radius.toast, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: m.radius.toast, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: m.pt(2)) {
            let lines = session.transcript.suffix(Self.shownLines)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line.isEmpty ? " " : line)
                    .font(.dm(12, design: .monospaced))
                    .foregroundStyle(Color.dmRowText.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if lines.isEmpty {
                Text(verbatim: "Nothing on screen yet")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var stateLabel: some View {
        let font = Font.dm(12, weight: .semibold)
        switch session.state {
        case let .working(status):
            HStack(spacing: m.space.sm) {
                ProgressView().controlSize(.small)
                DMPill(text: status, color: Color.dmInfo, font: font)
            }
        case let .asking(ask) where ask.needsPerson:
            DMPill(text: "Waiting for you", color: Color.dmWarning, font: font)
        case .asking:
            DMPill(text: "Turn ended", color: Color.dmSuccess, font: font)
        case .idle:
            DMPill(text: "Idle", color: Color.dmMuted, font: font)
        }
    }
}
