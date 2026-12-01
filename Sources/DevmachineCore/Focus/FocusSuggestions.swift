import Foundation

/// Answers a model proposes for a turn that ended, so the person can send one
/// with a click. One short print-mode run of Claude Code with no tools, MCP,
/// hooks or saved session.
public enum FocusSuggestions {
    public static let count = 4
    public static let messageLimit = 6000
    public static let replyLimit = 80

    public static let systemPrompt = "You suggest replies a developer could send to a coding agent. "
        + "Read the agent's last message and write the \(count) replies the developer is most likely to send, "
        + "most likely first. Each is at most 8 words, in the language of the message. "
        + "One per line. No numbering, no quotes, nothing else."

    public static func arguments(message: String) -> [String] {
        [
            "-p", "--model", "haiku", "--no-session-persistence", "--strict-mcp-config",
            "--disable-slash-commands", "--settings", #"{"disableAllHooks":true}"#,
            "--system-prompt", systemPrompt, "--tools", "", "--",
            "<message>\n\(String(message.suffix(messageLimit)))\n</message>",
        ]
    }

    public static func parse(_ output: String) -> [String] {
        var replies: [String] = []
        for line in output.components(separatedBy: "\n") {
            var text = line.trimmingCharacters(in: .whitespaces)
            let number = text.prefix { $0.isNumber }
            if !number.isEmpty, text.dropFirst(number.count).hasPrefix(". ") || text.dropFirst(number.count).hasPrefix(") ") {
                text = String(text.dropFirst(number.count + 2))
            }
            for bullet in ["- ", "* ", "• "] where text.hasPrefix(bullet) { text = String(text.dropFirst(2)) }
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`“” "))
            guard !text.isEmpty, text.count <= replyLimit, !replies.contains(text) else { continue }
            replies.append(text)
            if replies.count == count { break }
        }
        return replies
    }
}
