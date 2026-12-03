import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

/// The floating All in one page with one session in each state.
/// `DEVMACHINE_RENDER=<file.png>` writes it out to look at, and
/// `DEVMACHINE_RENDER_THEME=<file.yml>` draws it in that theme.
@MainActor
final class FocusBoardRenderTests: XCTestCase {
    private func session(
        _ name: String, _ state: AgentScreenState, prompt: String? = nil, footer: String? = nil, lines: [String] = []
    ) -> FocusSession {
        FocusSession(
            item: .session(alias: "acme", name: name), target: .remote(alias: "acme", session: name),
            workspace: "acme", name: name, harnesses: [.claude], state: state, transcript: lines,
            lastPrompt: prompt, footer: footer)
    }

    func testEveryStateHasItsToneAndWords() {
        let ask = AgentAsk(
            kind: .choice, context: "", question: "Do you want to proceed?",
            options: [AgentAsk.Option(number: 1, label: "Yes")])
        let done = AgentAsk(kind: .finished, context: "The migration ran. All tests pass.", question: "")
        XCTAssertEqual(session("a", .asking(ask)).tone, .ask)
        XCTAssertEqual(session("a", .asking(ask)).stateTitle, "Waiting for you")
        XCTAssertEqual(session("b", .asking(done)).tone, .ended)
        XCTAssertEqual(session("b", .asking(done)).stateTitle, "Turn ended")
        XCTAssertEqual(session("c", .working("Thinking")).tone, .run)
        XCTAssertEqual(session("c", .working("Thinking")).stateTitle, "Thinking")
        XCTAssertEqual(session("d", .idle).tone, .idle)
        XCTAssertNil(FocusTone.idle.color)
    }

    func testTheBoardRenders() throws {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["DEVMACHINE_RENDER_THEME"],
           let text = try? String(contentsOfFile: path, encoding: .utf8),
           let theme = try? ThemeReader.read(yaml: text, package: "test") {
            ThemeRuntime.shared.apply(theme)
        }
        defer { ThemeRuntime.shared.apply(BuiltInThemes.fallback) }

        let ask = AgentAsk(
            kind: .choice, context: "Bash command\n\n  swift test", question: "Do you want to proceed?",
            options: [AgentAsk.Option(number: 1, label: "Yes"), AgentAsk.Option(number: 2, label: "No")])
        let done = AgentAsk(kind: .finished, context: "The migration ran. All tests pass.", question: "")
        let screen = [
            "● Update Sources/Payments/ChargeService.swift", "  42 +   let receipt = try await gateway.charge(",
            "  43 +       order, idempotencyKey: order.id.uuidString)", "", "● Bash swift test --filter ChargeService",
            "  Test Suite 'ChargeServiceTests' passed: 6 tests, 0 failures",
        ]
        let waiting = session(
            "api", .asking(ask), prompt: "run the tests before you commit", footer: "Opus · Ctx 142k", lines: screen)
        let sessions = [
            waiting,
            session("web", .working("Thinking"), prompt: "lazy-load the hero video", footer: "Sonnet · Ctx 38k", lines: screen),
            session("docs", .asking(done), prompt: "write the migration notes", footer: "Opus · Ctx 61k", lines: screen),
            session("infra", .idle, lines: []),
        ]
        let view = FocusBoard(
            cards: [FocusCard(session: waiting, ask: ask)], sessions: sessions, hasRead: true, islandOn: true,
            toggleIsland: {}, choose: { _ in }, open: { _ in }, tapped: { _ in })
            .background(Color.dmContentBg)
            .environment(\.floatingPanels, true)
            .frame(width: 1280, height: 800)

        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let window = NSWindow(
            contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, 1280)

        if let path = environment["DEVMACHINE_RENDER"], path.hasSuffix(".png"),
           let png = bitmap.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: path))
        }
    }
}
