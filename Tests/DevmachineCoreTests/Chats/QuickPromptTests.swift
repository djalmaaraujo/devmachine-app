import XCTest
@testable import DevmachineCore

final class QuickPromptTests: XCTestCase {
    private func conversation(
        _ messages: [ChatMessage], streaming: Bool = false, failure: ChatFailure? = nil, stopped: Bool = false,
        status: String? = nil
    ) -> ChatConversation {
        ChatConversation(messages: messages, isStreaming: streaming, failure: failure, wasStopped: stopped, status: status)
    }

    private let asked = ChatMessage(role: .user, text: "Is acme/dash green?")

    func testNothingSentIsIdleAndNamesWhereAPromptWouldGo() {
        XCTAssertEqual(QuickPrompt.phase(of: nil), .idle)
        XCTAssertEqual(QuickPrompt.line(.idle, harness: "Claude", place: "acme"), "A new chat with Claude on acme")
    }

    func testAPromptOnItsWaySaysTheCLIsStatusOrThatItIsAnswering() {
        let waiting = conversation([asked], streaming: true)
        XCTAssertEqual(QuickPrompt.phase(of: waiting), .answering(status: nil))
        XCTAssertEqual(
            QuickPrompt.line(.answering(status: nil), harness: "Claude", place: "acme"), "Claude is answering on acme…")
        let connecting = conversation([asked], streaming: true, status: "Connecting to acme")
        XCTAssertEqual(
            QuickPrompt.line(QuickPrompt.phase(of: connecting), harness: "Claude", place: "acme"),
            "Claude on acme: Connecting to acme")
    }

    func testAnAnswerShowsWhileItStreamsAndAfter() {
        let partial = conversation([asked, ChatMessage(role: .assistant, text: "Yes, ")], streaming: true)
        XCTAssertEqual(QuickPrompt.phase(of: partial), .answered("Yes,"))
        let done = conversation([asked, ChatMessage(role: .assistant, text: "Yes, every check passed.\n")])
        XCTAssertEqual(QuickPrompt.phase(of: done), .answered("Yes, every check passed."))
        XCTAssertEqual(QuickPrompt.excerpt(QuickPrompt.phase(of: done)), "Yes, every check passed.")
        XCTAssertEqual(
            QuickPrompt.line(QuickPrompt.phase(of: done), harness: "Codex", place: "This Mac"),
            "Codex answered on This Mac. It is in Chats.")
        XCTAssertNil(QuickPrompt.excerpt(.idle))
    }

    func testAFailureAndAStopSaySo() {
        let failure = ChatFailure(kind: .unreachable, message: "the workspace did not answer\nssh: connect timed out")
        let failed = conversation([asked], failure: failure)
        XCTAssertEqual(QuickPrompt.phase(of: failed), .failed(failure.message))
        XCTAssertEqual(
            QuickPrompt.line(QuickPrompt.phase(of: failed), harness: "Claude", place: "acme"),
            "Claude on acme did not answer: the workspace did not answer")
        let stopped = conversation([asked], stopped: true)
        XCTAssertEqual(QuickPrompt.phase(of: stopped), .stopped)
        XCTAssertEqual(
            QuickPrompt.line(.stopped, harness: "Claude", place: "acme"), "Stopped. The chat with Claude on acme is in Chats.")
    }

    func testSendNeedsTextAndNoAnswerOnItsWay() {
        XCTAssertFalse(QuickPrompt.canSend("  \n", phase: .idle))
        XCTAssertTrue(QuickPrompt.canSend("hello", phase: .idle))
        XCTAssertTrue(QuickPrompt.canSend("hello", phase: .answered("Yes")))
        XCTAssertTrue(QuickPrompt.canSend("hello", phase: .failed("no")))
        XCTAssertFalse(QuickPrompt.canSend("hello", phase: .answering(status: nil)))
    }

    func testTheControlsNeedRoomFor44PointTargets() {
        XCTAssertFalse(QuickPrompt.showsControls(width: 160, height: 80))
        XCTAssertFalse(QuickPrompt.showsControls(width: 160, height: 320))
        XCTAssertTrue(QuickPrompt.showsControls(width: 320, height: 160))
        XCTAssertTrue(QuickPrompt.showsControls(width: 640, height: 160))
        XCTAssertEqual(QuickPrompt.excerptLines(height: 160), 0, "the line that says where it went is all that fits")
        XCTAssertEqual(QuickPrompt.excerptLines(height: 320), 9)
    }
}
