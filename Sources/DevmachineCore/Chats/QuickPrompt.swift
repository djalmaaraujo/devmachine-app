import Foundation

/// What the quick prompt widget says about the one prompt it sent: where it
/// went, and how far the answer is.
public enum QuickPrompt {
    public enum Phase: Equatable, Sendable {
        /// Nothing sent yet from this widget.
        case idle
        /// Sent; `status` is the CLI's latest word while no answer has come.
        case answering(status: String?)
        case answered(String)
        case stopped
        case failed(String)
    }

    public static func canSend(_ text: String, phase: Phase) -> Bool {
        if case .answering = phase { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The phase of the widget's chat, from the conversation the chat store keeps.
    public static func phase(of conversation: ChatConversation?) -> Phase {
        guard let conversation else { return .idle }
        if let failure = conversation.failure { return .failed(failure.message) }
        let answer = conversation.messages.last { $0.role == .assistant }
        if conversation.isStreaming {
            let text = answer?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? .answering(status: conversation.status) : .answered(text)
        }
        if let error = answer?.error { return .failed(error.message) }
        if conversation.wasStopped { return .stopped }
        guard let text = answer?.text.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return .idle }
        return .answered(text)
    }

    /// One line that always names the coding agent and the place, so the
    /// person knows where the answer went before they open it.
    public static func line(_ phase: Phase, harness: String, place: String) -> String {
        switch phase {
        case .idle: return "A new chat with \(harness) on \(place)"
        case let .answering(status):
            if let status, !status.isEmpty { return "\(harness) on \(place): \(status)" }
            return "\(harness) is answering on \(place)…"
        case .answered: return "\(harness) answered on \(place). It is in Chats."
        case .stopped: return "Stopped. The chat with \(harness) on \(place) is in Chats."
        case let .failed(message): return "\(harness) on \(place) did not answer: \(firstLine(message))"
        }
    }

    public static func excerpt(_ phase: Phase) -> String? {
        guard case let .answered(text) = phase else { return nil }
        return text
    }

    static func firstLine(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
    }

    /// Points at 100% under which the field, the pickers and the line do
    /// not fit with 44 pt targets: the widget is then one press that opens
    /// a new chat.
    public static let controlsMinHeight: Double = 160
    public static let controlsMinWidth: Double = 240

    /// How many lines of the answer a frame has room for under the
    /// controls and the line that says where it went; none at 160 high.
    public static func excerptLines(height: Double) -> Int {
        max(0, Int(((height - controlsMinHeight - 8) / 16).rounded(.down)))
    }

    public static func showsControls(width: Double, height: Double) -> Bool {
        width >= controlsMinWidth && height >= controlsMinHeight
    }
}
