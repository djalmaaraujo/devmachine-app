import XCTest
import SwiftUI
import PainelKit
import DevmachineCore
@testable import DevmachineApp

private struct NoScreens: FocusScreenSource {
    func localScreen(session: String) throws -> AgentCapture { AgentCapture(screen: "") }
    func remoteScreens(alias: String, sessions: [String]) throws -> [String: AgentCapture] { [:] }
}

private final class RecordingInput: FocusInput, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var calls: [String] { lock.withLock { recorded } }

    func type(_ text: String, into target: CommandTarget) throws { lock.withLock { recorded.append("type \(text)") } }
    func submit(_ text: String, into target: CommandTarget) throws { lock.withLock { recorded.append("send \(text)") } }
    func pressEscape(in target: CommandTarget) throws { lock.withLock { recorded.append("escape") } }
}

/// Invented sessions for the agent widgets' tests.
enum AgentWidgetSamples {
    static func session(_ name: String, state: AgentScreenState = .idle, workspace: String = "acme") -> FocusSession {
        FocusSession(
            item: .session(alias: workspace, name: name), target: .remote(alias: workspace, session: name),
            workspace: workspace, name: name, harnesses: [.claude], state: state)
    }

    static let permission = AgentAsk(
        kind: .choice, context: "Bash command\n\n  swift test", question: "Do you want to proceed?",
        options: [
            AgentAsk.Option(number: 1, label: "Yes"),
            AgentAsk.Option(number: 2, label: "Yes, and don't ask again for swift test commands in /Users/alice/dev/dash"),
            AgentAsk.Option(number: 3, label: "No, and tell Claude what to do differently (esc)"),
        ])
    static let question = AgentAsk(
        kind: .choice, context: "", question: "Which database should acme/dash use?",
        options: [
            AgentAsk.Option(number: 1, label: "PostgreSQL", detail: "What production runs"),
            AgentAsk.Option(number: 2, label: "SQLite"),
            AgentAsk.Option(number: 3, label: "Type something."),
        ])
    static let finished = AgentAsk(kind: .finished, context: "The migration is ready.\n\nShould I commit it?", question: "")

    static func card(_ name: String, _ ask: AgentAsk) -> FocusCard {
        FocusCard(session: session(name, state: .asking(ask)), ask: ask)
    }

    static var cards: [FocusCard] { [card("api", permission), card("dash", question), card("docs", finished)] }

    static var sessions: [FocusSession] {
        [
            session("api", state: .asking(permission)),
            session("dash", state: .working("Brewing… (42s · esc to interrupt)")),
            session("docs", state: .asking(AgentAsk(kind: .finished, context: "All done.", question: ""))),
            session("infra", state: .idle, workspace: "beta"),
            session("site", state: .working("Reading… (3s)"), workspace: "beta"),
        ]
    }

    static let sizes: [(String, CGSize)] = {
        var sizes = WidgetContract.presetOrder.map { preset -> (String, CGSize) in
            let size = CanvasLayout.presetSize(preset)!
            return (preset, CGSize(width: size.w, height: size.h))
        }
        sizes.append(("the minimum", CGSize(width: 160, height: 80)))
        sizes.append(("a large frame", CGSize(width: 960, height: 640)))
        return sizes
    }()

    /// `DEVMACHINE_RENDER=1` writes `/tmp/devmachine-<name>-<theme>.png`.
    @MainActor
    static func renderInEveryTheme(_ name: String, @ViewBuilder _ content: () -> some View) throws {
        defer { ThemeRuntime.shared.apply(BuiltInThemes.fallback) }
        for theme in BuiltInThemes.all {
            ThemeRuntime.shared.apply(theme)
            let gallery = content()
                .padding(16)
                .background(Color.dmContentBg)
                .environment(\.dmMetrics, DMMetrics(scale: 1))
                .dmThemed()
                .painelStill()
            let renderer = ImageRenderer(content: gallery)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.nsImage)
            XCTAssertGreaterThan(image.size.height, 0, theme.name)
            if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil,
               let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
               let png = bitmap.representation(using: .png, properties: [:]) {
                try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-\(name)-\(theme.name).png"))
            }
        }
    }
}

@MainActor
final class AgentWidgetViewsTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: Reading only while on screen

    private func store(input: RecordingInput = RecordingInput()) -> FocusStore {
        FocusStore(source: NoScreens(), input: input, suggester: nil, defaults: nil)
    }

    func testAWidgetIsAViewerOnlyWhileDrawnOnThePageInFront() {
        let store = store()
        let hold = FocusViewerHold()
        var begins = 0
        let begin = { begins += 1 }
        let end = { store.end() }
        func take() { store.beginForTests(); begin() }

        hold.appeared(isCurrentPage: true, isMeasureCopy: false, begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 1)
        hold.appeared(isCurrentPage: true, isMeasureCopy: false, begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 1, "appearing again takes no second viewer")
        hold.pageChanged(isCurrent: false, begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 0, "a page kept off screen reads nothing")
        hold.pageChanged(isCurrent: true, begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 1)
        hold.disappeared(begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 0, "minimized or removed: the content is gone")
        hold.disappeared(begin: take, end: end)
        hold.pageChanged(isCurrent: false, begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 0, "an end is never sent twice")
        hold.pageChanged(isCurrent: true, begin: take, end: end)
        XCTAssertEqual(store.viewerCount, 0, "a hidden widget stays out when its page comes back")
        XCTAssertEqual(begins, 2)
    }

    func testAPageThatIsNotCurrentNeverBegins() {
        let store = store()
        let hold = FocusViewerHold()
        hold.appeared(isCurrentPage: false, isMeasureCopy: false, begin: { store.beginForTests() }, end: { store.end() })
        XCTAssertEqual(store.viewerCount, 0)
        hold.disappeared(begin: { store.beginForTests() }, end: { store.end() })
        XCTAssertEqual(store.viewerCount, 0)
    }

    func testTheCopyThatOnlyMeasuresNeverReads() {
        let store = store()
        let hold = FocusViewerHold()
        hold.appeared(isCurrentPage: true, isMeasureCopy: true, begin: { store.beginForTests() }, end: { store.end() })
        XCTAssertEqual(store.viewerCount, 0)
    }

    func testTwoWidgetsEachHoldTheirOwnViewer() {
        let store = store()
        let approvals = FocusViewerHold()
        let sessions = FocusViewerHold()
        let begin = { store.beginForTests() }
        let end = { store.end() }
        approvals.appeared(isCurrentPage: true, isMeasureCopy: false, begin: begin, end: end)
        sessions.appeared(isCurrentPage: true, isMeasureCopy: false, begin: begin, end: end)
        XCTAssertEqual(store.viewerCount, 2)
        approvals.disappeared(begin: begin, end: end)
        XCTAssertEqual(store.viewerCount, 1, "the other widget still reads")
        sessions.pageChanged(isCurrent: false, begin: begin, end: end)
        XCTAssertEqual(store.viewerCount, 0)
    }

    // MARK: Approvals

    private func approvals(
        _ cards: [FocusCard], size: CGSize, hugs: Bool = false, armed: ArmedAnswer? = nil, hasRead: Bool = true
    ) -> some View {
        AgentApprovalsContent(
            cards: cards, hasRead: hasRead,
            since: Dictionary(uniqueKeysWithValues: cards.map { ($0.id, Date().addingTimeInterval(-200)) }),
            armed: armed, size: size, hugs: hugs)
    }

    func testApprovalsFitEveryPresetAndTheMinimum() {
        for cards in [AgentWidgetSamples.cards, []] {
            for (name, size) in AgentWidgetSamples.sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) {
                    approvals(cards, size: size).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(cards.count) cards spill out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(cards.count) cards in \(name)")
            }
        }
    }

    func testApprovalsHugTheirRowsAndGrowWithAConfirm() {
        let cards = AgentWidgetSamples.cards
        func height(_ cards: [FocusCard], armed: ArmedAnswer? = nil) -> CGFloat {
            let result = DMFitCheck.render(width: 320, scale: 1) {
                approvals(cards, size: CGSize(width: 320, height: 0), hugs: true, armed: armed)
            }
            XCTAssertEqual(result.spilledPixels, 0)
            return result.size.height
        }
        let empty = height([])
        let one = height([cards[0]])
        let all = height(cards)
        XCTAssertLessThan(empty, 90, "an empty queue is one line")
        XCTAssertGreaterThan(one, empty + 3 * 44, "three options, each a 44 pt target")
        XCTAssertGreaterThan(all, one)
        let armed = height([cards[0]], armed: ArmedAnswer(card: cards[0].id, option: 1, at: Self.now))
        XCTAssertGreaterThan(armed, one + 44, "the confirm bar has its own 44 pt buttons")
    }

    func testApprovalsFitAtEveryTextSize() {
        for scale in DMFitCheck.scales {
            let size = CGSize(width: 160 * scale, height: 80 * scale)
            let result = DMFitCheck.render(width: 160, scale: scale) {
                approvals(AgentWidgetSamples.cards, size: size).frame(width: size.width, height: size.height)
            }
            XCTAssertEqual(result.spilledPixels, 0, "spills out of the minimum at \(scale)")
        }
    }

    func testApprovalsCopy() {
        let card = AgentWidgetSamples.cards[0]
        XCTAssertEqual(AgentApprovalsContent.summary(card), "api: Do you want to proceed?")
        XCTAssertEqual(AgentApprovalsContent.confirmLine(card.ask.options[0], card: card), "Send “Yes” to api?")
    }

    func testAGrantingOptionTypesNothingUntilItsConfirm() async {
        let input = RecordingInput()
        let store = store(input: input)
        var targets = FocusStore.Targets()
        targets.remote["acme"] = [AgentWidgetSamples.session("api")]
        store.apply(targets: targets, screens: ["acme/api": "Do you want to proceed?\n\n❯ 1. Yes\n  2. No\n"])
        let card = try! XCTUnwrap(store.cards.first)
        let yes = card.ask.options[0]

        guard case let .arm(armed) = AnswerTap.option(yes, card: card.id, ask: card.ask, armed: nil, at: Self.now) else {
            return XCTFail("Yes was sent on one tap")
        }
        XCTAssertEqual(input.calls, [], "arming types nothing")
        XCTAssertFalse(armed.confirms(card: card.id, option: 1, at: Self.now.addingTimeInterval(0.1)))
        XCTAssertTrue(armed.confirms(card: card.id, option: 1, at: Self.now.addingTimeInterval(1)))
        XCTAssertEqual(AnswerTap.option(card.ask.options[1], card: card.id, ask: card.ask, armed: armed, at: Self.now), .send)
    }

    // MARK: Sessions by state

    private func sessions(_ list: [FocusSession], size: CGSize, hugs: Bool = false) -> some View {
        AgentSessionsContent(sessions: list, hasRead: true, size: size, hugs: hugs)
    }

    func testSessionsAreListedWaitingFirstAndKeepTheirOrderWithinAState() {
        let ordered = AgentSessionsContent.ordered(AgentWidgetSamples.sessions).map(\.name)
        XCTAssertEqual(ordered, ["api", "dash", "site", "docs", "infra"])
    }

    func testSessionsFitEveryPresetAndTheMinimum() {
        let many = (0..<12).map { AgentWidgetSamples.session("session-\($0)", state: $0 % 2 == 0 ? .idle : .working("Brewing… (3s)")) }
        for list in [AgentWidgetSamples.sessions, many, []] {
            for (name, size) in AgentWidgetSamples.sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) {
                    sessions(list, size: size).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "\(list.count) sessions spill out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(list.count) sessions in \(name)")
            }
        }
    }

    func testSessionsHugOneRowPerSessionAndACapKeepsWhatFits() {
        func height(_ count: Int) -> CGFloat {
            let list = Array(AgentWidgetSamples.sessions.prefix(count))
            let result = DMFitCheck.render(width: 320, scale: 1) {
                sessions(list, size: CGSize(width: 320, height: 0), hugs: true)
            }
            XCTAssertEqual(result.spilledPixels, 0)
            return result.size.height
        }
        XCTAssertEqual(height(5) - height(2), 3 * (AgentWidgetMetrics.sessionRow + AgentSessionsContent.rowSpacing), accuracy: 2)
        XCTAssertEqual(height(5), AgentSessionsContent.chromeHeight + 5 * 44 + 4 * 4, accuracy: 6, "the reserved chrome is the drawn one")
        XCTAssertEqual(AgentSessionsContent.shown(of: 6, boardHeight: 320), 5)
        XCTAssertEqual(AgentSessionsContent.shown(of: 2, boardHeight: 320), 2)
        XCTAssertEqual(AgentSessionsContent.shown(of: 12, boardHeight: 160), 1)
    }

    func testSessionsFitAtEveryTextSize() {
        for scale in DMFitCheck.scales {
            for base in [CGSize(width: 160, height: 80), CGSize(width: 320, height: 320)] {
                let size = CGSize(width: base.width * scale, height: base.height * scale)
                let result = DMFitCheck.render(width: base.width, scale: scale) {
                    sessions(AgentWidgetSamples.sessions, size: size).frame(width: size.width, height: size.height)
                }
                XCTAssertEqual(result.spilledPixels, 0, "spills out of \(base) at \(scale)")
            }
        }
    }

    func testSessionsRenderInEveryBuiltInTheme() throws {
        let list = AgentWidgetSamples.sessions
        try AgentWidgetSamples.renderInEveryTheme("agent-sessions") {
            HStack(alignment: .top, spacing: 12) {
                sessions(list, size: CGSize(width: 160, height: 80)).frame(width: 160, height: 80)
                sessions([], size: CGSize(width: 320, height: 160)).frame(width: 320, height: 160)
                sessions(list, size: CGSize(width: 320, height: 320)).frame(width: 320, height: 320)
                sessions(list, size: CGSize(width: 320, height: 0), hugs: true).frame(width: 320)
            }
        }
    }

    func testApprovalsRenderInEveryBuiltInTheme() throws {
        let cards = AgentWidgetSamples.cards
        try AgentWidgetSamples.renderInEveryTheme("agent-approvals") {
            HStack(alignment: .top, spacing: 12) {
                approvals(cards, size: CGSize(width: 160, height: 80)).frame(width: 160, height: 80)
                approvals([], size: CGSize(width: 320, height: 160)).frame(width: 320, height: 160)
                approvals(cards, size: CGSize(width: 320, height: 0), hugs: true).frame(width: 320)
                approvals(
                    cards, size: CGSize(width: 360, height: 0), hugs: true,
                    armed: ArmedAnswer(card: cards[0].id, option: 1, at: Self.now)
                ).frame(width: 360)
            }
        }
    }
}
