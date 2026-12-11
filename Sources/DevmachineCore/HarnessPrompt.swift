import Foundation

/// A first message handed to a harness on its command line, so a new
/// session opens already answering it.
public enum HarnessPrompt {
    public static let operatorIntro = "Explain to me what I can do here."

    /// What the Operator is asked when somebody describes an app they want
    /// on the rail: the CLI owns apps, so the agent makes it there.
    /// One line: typed into a session, a line break would send what came
    /// before it.
    public static func newApp(_ description: String) -> String {
        "Add an app to my Devmachine sidebar with the devmachine CLI. Run `devmachine apps schema` and "
            + "`devmachine apps --help` first, then make it with `devmachine apps add` (a web page) or as a board of "
            + "widgets (`devmachine apps add <name> --board`, then `devmachine widgets add ... --board home --page "
            + "<name>`). Do not write the app file by hand. What I want: "
            + description.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The harnesses known to take a first message as a positional argument
    /// (`claude '<prompt>'`, `codex '<prompt>'`).
    public static let positional: Set<HarnessID> = [.claude, .codex]

    /// The startup line asking `prompt`, or nil when the harness has no known
    /// way to take one; that harness then starts plain.
    public static func command(_ command: String, harness: HarnessID, prompt: String) -> String? {
        guard positional.contains(harness) else { return nil }
        return command + " " + shellQuoted(prompt)
    }

    public static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
