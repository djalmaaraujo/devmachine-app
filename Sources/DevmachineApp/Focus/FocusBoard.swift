import SwiftUI
import DevmachineCore

/// What a session is doing, as the floating All in one page colours it.
enum FocusTone: Equatable {
    case ask, run, ended, idle

    var color: Color? {
        switch self {
        case .ask: return Color.dmWarning
        case .run: return Color.dmInfo
        case .ended: return Color.dmSuccess
        case .idle: return nil
        }
    }
}

extension FocusSession {
    var tone: FocusTone {
        switch state {
        case .working: return .run
        case let .asking(ask): return ask.needsPerson ? .ask : .ended
        case .idle: return .idle
        }
    }

    /// The words of the state badge.
    var stateTitle: String {
        switch state {
        case let .working(status): return status
        case let .asking(ask): return ask.needsPerson ? "Waiting for you" : "Turn ended"
        case .idle: return "Idle"
        }
    }
}

/// All in one with floating panels: the title beside a count for each
/// state, what waits for the person pulled out on top as full-width cards,
/// then a wall of equal session tiles whose edge says what each is doing.
struct FocusBoard: View {
    let cards: [FocusCard]
    /// Already in the order the wall shows them.
    let sessions: [FocusSession]
    let hasRead: Bool
    let islandOn: Bool
    let toggleIsland: () -> Void
    let choose: (FocusCard) -> Void
    let open: (FocusSession) -> Void
    let tapped: (FocusSession) -> Void
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.xl) {
            header
            FocusHooksRow(machines: FocusHooksInstaller.machines(of: sessions))
            if sessions.isEmpty {
                Text(verbatim: hasRead
                    ? "No coding agent is running. A session that runs Claude Code shows here."
                    : "Reading your sessions…")
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
            }
            if !cards.isEmpty { waiting }
            if !sessions.isEmpty { wall }
        }
        .padding(.horizontal, m.pt(26))
        .padding(.top, m.pt(26))
        .padding(.bottom, m.pt(20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: m.pt(20)) {
            VStack(alignment: .leading, spacing: m.pt(4)) {
                Text(verbatim: SidebarNav.allInOneTitle)
                    .font(.dm(26, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                Text(verbatim: "Every coding agent session on one screen.")
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
            }
            Spacer(minLength: m.space.md)
            HStack(spacing: m.space.sm) {
                FocusCountChip(count: cards.count, title: "waiting", tone: .ask)
                FocusCountChip(count: count(.run), title: "working", tone: .run)
                FocusCountChip(count: count(.ended), title: "ended", tone: .ended)
                FocusCountChip(count: sessions.count, title: sessions.count == 1 ? "session" : "sessions", tone: .idle)
                DetachButton(place: .focus)
                DMButton(
                    islandOn ? "Island on" : "Island off",
                    systemImage: islandOn ? "bell.fill" : "bell.slash", variant: .ghost, action: toggleIsland)
            }
        }
    }

    private func count(_ tone: FocusTone) -> Int { sessions.filter { $0.tone == tone }.count }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                Text(verbatim: "Waiting for you")
                    .font(.dm(13, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                Text(verbatim: "\(cards.count)")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted.opacity(0.75))
            }
            .padding(.horizontal, m.space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(cards) { card in
                FocusWaitingCard(card: card) { choose(card) }
            }
        }
    }

    private var wall: some View {
        let waitingIDs = Set(cards.map(\.session.id))
        return GeometryReader { proxy in
            let gap = m.pt(10)
            let shape = FocusPage.gridShape(
                count: sessions.count, width: proxy.size.width, height: proxy.size.height - m.pt(4),
                gap: gap, minWidth: m.pt(340), minHeight: m.pt(200))
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: shape.columns), spacing: gap
                ) {
                    ForEach(sessions) { session in
                        FocusBoardTile(
                            session: session,
                            answer: waitingIDs.contains(session.id) ? { tapped(session) } : nil,
                            open: { open(session) })
                            .frame(height: shape.tileHeight)
                            .onTapGesture { tapped(session) }
                    }
                }
                // Room for a tile to lift under the pointer without being cut.
                .padding(.vertical, m.pt(2))
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// "3 working": a number and what it counts, tinted while there is any.
private struct FocusCountChip: View {
    let count: Int
    let title: String
    let tone: FocusTone
    @Environment(\.dmMetrics) private var m

    var body: some View {
        let tint = count > 0 ? tone.color : nil
        let shape = RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
            Text(verbatim: "\(count)")
                .font(.dm(16, weight: .bold))
                .foregroundStyle(tint ?? Color.dmInk)
            Text(verbatim: title)
                .font(.dm(12))
                .foregroundStyle(tint?.opacity(0.85) ?? Color.dmMuted)
        }
        .padding(.horizontal, m.pt(12))
        .frame(height: m.pt(34))
        .background(tint?.opacity(0.12) ?? Color.dmSidebarBg, in: shape)
        .overlay { shape.strokeBorder(tint?.opacity(0.4) ?? Color.dmDivider, lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// One thing that waits for the person, across the page: which session,
/// what it asks, and a button that opens the answer.
private struct FocusWaitingCard: View {
    let card: FocusCard
    let answer: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    private var tint: Color { card.ask.kind.color }

    private var question: String {
        let text = card.ask.question.isEmpty ? card.ask.context : card.ask.question
        return text.split(whereSeparator: \.isNewline).last.map(String.init) ?? text
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
        Button(action: answer) {
            HStack(spacing: m.pt(14)) {
                Circle().fill(tint)
                    .frame(width: m.pt(8), height: m.pt(8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: m.pt(2)) {
                    Text(verbatim: question)
                        .font(.dm(14, weight: .semibold))
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                    Text(verbatim: "\(card.session.name) · \(card.session.workspace) · \(card.ask.kind.title)")
                        .font(.dm(12))
                        .foregroundStyle(tint.opacity(0.9))
                        .lineLimit(1)
                }
                Spacer(minLength: m.space.md)
                Text(verbatim: card.ask.kind == .choice ? "Answer" : "Reply")
                    .font(.dm(12.5, weight: .bold))
                    .foregroundStyle(Color.dmContentBg)
                    .padding(.horizontal, m.pt(14))
                    .frame(height: m.pt(30))
                    .background(tint, in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
            }
            .padding(.horizontal, m.pt(16))
            .padding(.vertical, m.pt(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [tint.opacity(0.2), tint.opacity(0.06)], startPoint: .leading, endPoint: .trailing),
                in: shape)
            .overlay { shape.strokeBorder(tint.opacity(pulsing ? 0.9 : 0.5), lineWidth: 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onAppear {
            guard !reduceMotion, !DemoMode.isActive, NSClassFromString("XCTestCase") == nil else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulsing = true }
        }
    }
}

/// One session on the wall: its name and state, the person's last message,
/// the end of its screen, and the way in.
struct FocusBoardTile: View {
    let session: FocusSession
    /// Set while the session waits in the queue: the tile then offers the answer.
    var answer: (() -> Void)?
    let open: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        let tone = session.tone
        let tint = tone.color
        let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
        VStack(alignment: .leading, spacing: m.space.md) {
            HStack(spacing: m.space.md) {
                Text(verbatim: session.name)
                    .font(.dm(13.5, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                Text(verbatim: session.workspace)
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted.opacity(0.75))
                    .lineLimit(1)
                Spacer(minLength: m.space.sm)
                badge(tone)
            }
            if let prompt = session.lastPrompt {
                HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
                    Text(verbatim: "YOU")
                        .font(.dm(10, weight: .semibold))
                        .kerning(0.6)
                        .foregroundStyle(Color.dmMuted.opacity(0.75))
                    Text(verbatim: prompt)
                        .font(.dm(12))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                }
            }
            // The lines are an overlay so they never size the tile.
            let well = RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous)
            Color.dmInset
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomLeading) {
                    transcript.padding(.horizontal, m.pt(12)).padding(.vertical, m.pt(10))
                }
                .clipShape(well)
                .overlay { well.strokeBorder(Color.dmDivider, lineWidth: 1) }
                .allowsHitTesting(false)
            HStack(spacing: m.space.md) {
                Text(verbatim: session.footer ?? "")
                    .font(.dm(11, design: .monospaced))
                    .foregroundStyle(Color.dmMuted.opacity(0.75))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: m.space.sm)
                if let answer {
                    DMButton("Answer", variant: .primary, size: .small, action: answer)
                } else {
                    DMButton("Open session", variant: .ghost, size: .small, action: open)
                }
            }
        }
        .padding(.horizontal, m.pt(14))
        .padding(.vertical, m.pt(12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            shape.fill(Color.dmSidebarBg)
            if let tint, tone != .ended {
                shape.fill(LinearGradient(
                    stops: [.init(color: tint.opacity(0.13), location: 0), .init(color: tint.opacity(0), location: 0.6)],
                    startPoint: .top, endPoint: .bottom))
            }
        }
        .overlay(alignment: .top) {
            if tone == .run { FocusScanLine().clipShape(shape) }
        }
        .overlay {
            shape.strokeBorder(
                tint?.opacity(tone == .ask ? 0.5 : 0.33) ?? (hovered ? Color.dmStroke : Color.dmDivider), lineWidth: 1)
        }
        .contentShape(shape)
        .opacity(tone == .idle && !hovered ? 0.72 : 1)
        .shadow(color: Color.dmShade.opacity(hovered ? 0.5 : 0), radius: m.pt(14), y: m.pt(10))
        .offset(y: hovered && !reduceMotion ? -m.pt(2) : 0)
        .animation(.easeOut(duration: 0.18), value: hovered)
        .onHover { hovered = $0 }
    }

    private func badge(_ tone: FocusTone) -> some View {
        let tint = tone.color
        return HStack(spacing: m.space.sm) {
            if tone == .run { FocusSpinner() }
            Text(verbatim: session.stateTitle)
                .font(.dm(11.5, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(tone == .ask ? Color.dmContentBg : (tint ?? Color.dmMuted))
        .padding(.horizontal, m.pt(8))
        .frame(height: m.pt(22))
        .background(
            tone == .ask ? (tint ?? Color.dmBand) : (tint?.opacity(0.16) ?? Color.dmBand),
            in: RoundedRectangle(cornerRadius: m.radius.terminal, style: .continuous))
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: m.pt(3)) {
            let lines = session.transcript.suffix(FocusSessionTile.shownLines)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line.isEmpty ? " " : line)
                    .font(.dm(11.5, design: .monospaced))
                    .foregroundStyle(Color.dmRowText.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if lines.isEmpty {
                Text(verbatim: "Nothing on screen yet")
                    .font(.dm(11.5))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The small turning arc in a working session's badge.
private struct FocusSpinner: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.dmInfo.opacity(0.25), lineWidth: m.pt(1.5))
            Circle().trim(from: 0, to: 0.3)
                .stroke(Color.dmInfo, style: StrokeStyle(lineWidth: m.pt(1.5), lineCap: .round))
                .rotationEffect(.degrees(turning ? 330 : -30))
        }
        .frame(width: m.pt(11), height: m.pt(11))
        .onAppear {
            guard !reduceMotion, !DemoMode.isActive, NSClassFromString("XCTestCase") == nil else { return }
            withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { turning = true }
        }
        .accessibilityHidden(true)
    }
}

/// A light that crosses the top edge of a working session's tile.
private struct FocusScanLine: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var across = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * 0.4
            LinearGradient(
                colors: [Color.dmInfo.opacity(0), Color.dmInfo, Color.dmInfo.opacity(0)],
                startPoint: .leading, endPoint: .trailing)
                .frame(width: width, height: m.pt(2))
                .offset(x: across ? proxy.size.width : -width)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion, !DemoMode.isActive, NSClassFromString("XCTestCase") == nil else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: false)) { across = true }
        }
        .accessibilityHidden(true)
    }
}
