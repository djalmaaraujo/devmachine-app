import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class QuickPromptWidgetTests: XCTestCase {
    private static let answer = QuickPrompt.Phase.answered(
        "Yes. Every check on acme/dash passed on the last push, and the deploy to example.com finished four minutes ago.\n\nThe one flaky test did not run.")

    private func card(_ phase: QuickPrompt.Phase, size: CGSize, text: String = "", hasChat: Bool = true) -> some View {
        QuickPromptContent(
            text: .constant(text), phase: phase, harness: "Claude", place: "acme",
            harnesses: [.init(id: "claude", title: "Claude"), .init(id: "codex", title: "Codex")],
            places: QuickPromptContent.places(workspaces: ["acme", "beta"]), hasChat: hasChat, size: size)
        .frame(width: size.width, height: size.height)
    }

    func testItFitsEveryPresetAndTheMinimumInEveryPhase() {
        let phases: [QuickPrompt.Phase] = [.idle, .answering(status: "Connecting to acme"), Self.answer, .stopped, .failed("no route to acme")]
        for phase in phases {
            for (name, size) in AgentWidgetSamples.sizes {
                let result = DMFitCheck.render(width: size.width, scale: 1) { card(phase, size: size, text: "Is acme/dash green?") }
                XCTAssertEqual(result.spilledPixels, 0, "\(phase) spills out of \(name)")
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(phase) in \(name)")
            }
        }
    }

    func testItFitsAtEveryTextSize() {
        for scale in DMFitCheck.scales {
            for base in [CGSize(width: 160, height: 80), CGSize(width: 320, height: 160), CGSize(width: 640, height: 160)] {
                let size = CGSize(width: base.width * scale, height: base.height * scale)
                let result = DMFitCheck.render(width: base.width, scale: scale) { card(Self.answer, size: size) }
                XCTAssertEqual(result.spilledPixels, 0, "spills out of \(base) at \(scale)")
            }
        }
    }

    func testThisMacIsAlwaysAPlaceAndComesLast() {
        XCTAssertEqual(QuickPromptContent.places(workspaces: ["acme"]).map(\.title), ["acme", "This Mac"])
        XCTAssertEqual(QuickPromptContent.places(workspaces: []).map(\.id), [QuickPromptContent.localID])
    }

    func testAPromptGoesThroughTheChatStoreAsANewChatThatDoesNotTakeTheSelection() {
        let store = ChatStore(runner: UnavailableChatRunner())
        store.selectedID = "kept"
        let key = QuickPromptSender.send("  Is acme/dash green?  ", harness: .claude, place: .workspace("acme"), store: store)

        let id = try! XCTUnwrap(key)
        XCTAssertTrue(id.hasPrefix(ChatStore.pendingPrefix))
        XCTAssertEqual(store.selectedID, "kept", "Home sent it; Chats keeps what it showed")
        XCTAssertEqual(store.record(id)?.workspace, "acme")
        XCTAssertEqual(store.record(id)?.harness, .claude)
        XCTAssertEqual(store.conversation(id).lastUserText, "Is acme/dash green?")
        XCTAssertNil(QuickPromptSender.send("   ", harness: .claude, place: .local, store: store), "an empty prompt sends nothing")
    }

    func testItRendersInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("quick-prompt") {
            HStack(alignment: .top, spacing: 12) {
                card(.idle, size: CGSize(width: 160, height: 80), hasChat: false)
                card(.idle, size: CGSize(width: 320, height: 160), hasChat: false)
                card(Self.answer, size: CGSize(width: 320, height: 320), text: "Is acme/dash green?")
                card(.failed("no route to acme"), size: CGSize(width: 640, height: 160))
            }
        }
    }
}
