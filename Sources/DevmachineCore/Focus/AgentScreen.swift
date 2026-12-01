import Foundation

/// What a coding agent's screen asks the person, read from the terminal text.
public struct AgentAsk: Equatable, Sendable {
    public struct Option: Equatable, Sendable, Identifiable {
        public let number: Int
        public let label: String
        public let detail: String?
        public var id: Int { number }

        public init(number: Int, label: String, detail: String? = nil) {
            self.number = number
            self.label = label
            self.detail = detail
        }
    }

    public enum Kind: Equatable, Sendable { case choice, finished }

    public let kind: Kind
    public let context: String
    public let question: String
    public let options: [Option]

    public init(kind: Kind, context: String, question: String, options: [Option] = []) {
        self.kind = kind
        self.context = context
        self.question = question
        self.options = options
    }

    /// The option that opens a text input, so a typed answer has somewhere to go.
    public var freeTextOption: Option? {
        options.first { option in
            let label = option.label.lowercased()
            return label.hasPrefix("type something") || label.contains("tell claude") || label == "other"
        }
    }

    /// A menu always waits for an answer. A turn that ended waits only when
    /// its last words ask something; one that just reports is done.
    public var needsPerson: Bool {
        guard kind == .finished else { return true }
        let ending = context.components(separatedBy: "\n\n").suffix(2).joined(separator: " ").lowercased()
        return ending.contains("?") || ending.contains("needs input")
    }

    public var fingerprint: String { "\(kind)|\(question)|\(context)|\(options.map(\.label).joined(separator: "|"))" }
}

public enum AgentScreenState: Equatable, Sendable {
    case working(String)
    case asking(AgentAsk)
    case idle
}

/// One read of a session's screen: its state, the conversation as the
/// terminal shows it, the person's last message and the agent's status line.
public struct AgentScreenReading: Equatable, Sendable {
    public var state: AgentScreenState
    public var transcript: [String]
    public var lastPrompt: String?
    public var footer: String?

    public init(state: AgentScreenState, transcript: [String] = [], lastPrompt: String? = nil, footer: String? = nil) {
        self.state = state
        self.transcript = transcript
        self.lastPrompt = lastPrompt
        self.footer = footer
    }
}

/// Reads Claude Code's terminal screen. It knows three shapes: a numbered
/// menu with a `❯` cursor, a spinner line that offers `esc to interrupt`, and
/// the input box under the last answer.
public enum ClaudeScreenReader {
    static let window = 400
    static let menuReach = 60
    static let optionGap = 4
    static let contextLines = 30
    static let cursors: Set<Character> = ["❯", "›"]
    /// Claude Code draws the mark of an answer as ⏺ on macOS and ● elsewhere.
    static let answerMarks: Set<Character> = ["⏺", "●"]

    static func isAnswer(_ line: String) -> Bool {
        line.first.map(answerMarks.contains) ?? false
    }

    static let transcriptLines = 40

    public static func read(_ screen: String) -> AgentScreenState {
        state(of: lines(of: screen))
    }

    public static func reading(_ screen: String) -> AgentScreenReading {
        let lines = lines(of: screen)
        let box = promptBox(in: lines)
        var body = Array(box.map { lines[..<($0 - 1)] } ?? lines[...])
        while let last = body.last, last.trimmingCharacters(in: .whitespaces).isEmpty { body.removeLast() }
        let prompt = body.last { isPrompt($0) && $0.dropFirst().contains { !$0.isWhitespace } }
        let footer = box.flatMap { box in
            lines[(box + 1)...].first { !isRule($0) && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
        return AgentScreenReading(
            state: state(of: lines), transcript: Array(body.suffix(transcriptLines)),
            lastPrompt: prompt.map { String($0.drop { $0 == " " }.dropFirst()).trimmingCharacters(in: .whitespaces) },
            footer: footer?.trimmingCharacters(in: .whitespaces))
    }

    private static func lines(of screen: String) -> [String] {
        var lines = screen.components(separatedBy: "\n").map(clean).filter { !isSurvey($0) }
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        return Array(lines.suffix(window))
    }

    /// Claude Code's own "How is Claude doing this session?" line and its
    /// numbered answers. It is optional and no answer to anything asked.
    static func isSurvey(_ line: String) -> Bool {
        line.contains("How is Claude doing this session?") || (line.contains("0: Dismiss") && line.contains("1: Bad"))
    }

    private static func state(of lines: [String]) -> AgentScreenState {
        if let ask = choice(in: lines) { return .asking(ask) }
        if let status = working(in: lines) { return .working(status) }
        if let ask = finished(in: lines) { return .asking(ask) }
        return .idle
    }

    private static func promptBox(in lines: [String]) -> Int? {
        guard lines.count > 1 else { return nil }
        let floor = max(1, lines.count - 12)
        return (floor..<lines.count).reversed().first { isPrompt(lines[$0]) && isRule(lines[$0 - 1]) }
    }

    private static func clean(_ line: String) -> String {
        var text = Substring(line)
        while let last = text.last, last == " " || last == "\r" || last == "│" { text.removeLast() }
        if let first = text.first, first == "│" { text.removeFirst() }
        return String(text)
    }

    struct ParsedOption {
        let cursor: Bool
        let number: Int
        let label: String
    }

    static func option(_ line: String) -> ParsedOption? {
        var text = Substring(line.trimmingCharacters(in: .whitespaces))
        var cursor = false
        if let first = text.first, cursors.contains(first) {
            cursor = true
            text = text.dropFirst().drop { $0 == " " }
        }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2, let number = Int(digits) else { return nil }
        text = text.dropFirst(digits.count)
        guard text.hasPrefix(". ") else { return nil }
        let label = text.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return label.isEmpty ? nil : ParsedOption(cursor: cursor, number: number, label: label)
    }

    static func isRule(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.count >= 3 else { return false }
        let ruleCharacters = text.filter { "─━═╌-╭╮╰╯".contains($0) }.count
        return ruleCharacters * 2 > text.count && text.hasPrefix("─") || text.allSatisfy { "─━═╌╭╮╰╯".contains($0) }
    }

    private static func isFooter(_ line: String) -> Bool {
        let text = line.lowercased()
        return text.contains("esc to cancel") || text.contains("enter to select") || text.contains("to navigate")
    }

    private static func choice(in lines: [String]) -> AgentAsk? {
        let floor = max(0, lines.count - menuReach)
        guard let cursorIndex = lines.indices.reversed().first(where: { $0 >= floor && option(lines[$0])?.cursor == true }),
              let cursorOption = option(lines[cursorIndex])
        else { return nil }
        if lines[(cursorIndex + 1)...].contains(where: isAnswer) { return nil }

        var found: [(index: Int, option: ParsedOption)] = [(cursorIndex, cursorOption)]
        var expected = cursorOption.number - 1
        var index = cursorIndex - 1
        var gap = 0
        while expected >= 1, index >= 0, gap <= optionGap {
            if let parsed = option(lines[index]), parsed.number == expected {
                found.insert((index, parsed), at: 0)
                expected -= 1
                gap = 0
            } else {
                gap += 1
            }
            index -= 1
        }
        guard expected == 0 else { return nil }

        expected = cursorOption.number + 1
        index = cursorIndex + 1
        gap = 0
        while index < lines.count, gap <= optionGap, !isFooter(lines[index]) {
            if let parsed = option(lines[index]), parsed.number == expected {
                found.append((index, parsed))
                expected += 1
                gap = 0
            } else {
                gap += 1
            }
            index += 1
        }

        let options = found.enumerated().map { position, entry -> AgentAsk.Option in
            let end = position + 1 < found.count ? found[position + 1].index : min(lines.count, entry.index + optionGap)
            var detail: [String] = []
            for line in lines[(entry.index + 1)..<max(entry.index + 1, end)] {
                let text = line.trimmingCharacters(in: .whitespaces)
                if text.isEmpty || isRule(line) || isFooter(line) { if position + 1 == found.count { break } else { continue } }
                detail.append(text)
            }
            return AgentAsk.Option(
                number: entry.option.number, label: entry.option.label,
                detail: detail.isEmpty ? nil : detail.joined(separator: " "))
        }

        var above: [String] = []
        index = found[0].index - 1
        while index >= 0, above.count < contextLines {
            let line = lines[index]
            if isRule(line) || isAnswer(line) { break }
            above.insert(line, at: 0)
            index -= 1
        }
        let paragraphs = paragraphs(of: above)
        return AgentAsk(
            kind: .choice,
            context: paragraphs.dropLast().joined(separator: "\n\n"),
            question: paragraphs.last ?? "",
            options: options)
    }

    private static func working(in lines: [String]) -> String? {
        let tail = lines.suffix(15)
        guard let spinner = tail.last(where: isSpinner) else {
            return tail.contains { $0.lowercased().contains("esc to interrupt") } ? "Working" : nil
        }
        let text = spinner.drop { !$0.isLetter }
        guard let open = text.firstIndex(of: "(") else { return text.trimmingCharacters(in: .whitespaces) }
        let verb = text[..<open].trimmingCharacters(in: .whitespaces)
        let elapsed = text[text.index(after: open)...].prefix { $0 != "·" && $0 != ")" }.trimmingCharacters(in: .whitespaces)
        return elapsed.isEmpty ? verb : "\(verb) \(elapsed)"
    }

    private static func isSpinner(_ line: String) -> Bool {
        guard let first = line.first, !first.isLetter, !first.isWhitespace, !answerMarks.contains(first), !cursors.contains(first) else {
            return false
        }
        return line.contains("… (")
    }

    private static func isPrompt(_ line: String) -> Bool {
        line.hasPrefix("❯") || line.hasPrefix(">") || line.hasPrefix(" >")
    }

    private static func finished(in lines: [String]) -> AgentAsk? {
        guard let box = promptBox(in: lines) else { return nil }
        let body = lines[..<(box - 1)]
        guard let start = body.indices.reversed().first(where: { isAnswer(lines[$0]) }) else { return nil }
        var message: [String] = [String(lines[start].dropFirst()).trimmingCharacters(in: .whitespaces)]
        for line in lines[(start + 1)..<(box - 1)] {
            if !line.isEmpty, !line.hasPrefix("  ") { break }
            message.append(line)
        }
        let paragraphs = paragraphs(of: message)
        guard !paragraphs.isEmpty else { return nil }
        return AgentAsk(kind: .finished, context: paragraphs.joined(separator: "\n\n"), question: "")
    }

    /// The terminal wrapped each paragraph at its own width; a card is wider,
    /// so wrapped lines go back into one line each.
    static func paragraphs(of lines: [String]) -> [String] {
        var result: [String] = []
        var current: [String] = []
        func flush() {
            if !current.isEmpty { result.append(current.joined(separator: " ")) }
            current = []
        }
        for line in lines {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { flush() } else { current.append(text) }
        }
        flush()
        return result
    }
}

public enum AgentScreenReaders {
    public static func read(_ screen: String, harnesses: Set<HarnessID>) -> AgentScreenReading? {
        harnesses.contains(.claude) ? ClaudeScreenReader.reading(screen) : nil
    }

    public static func read(_ capture: AgentCapture, harnesses: Set<HarnessID>) -> AgentScreenReading? {
        guard var reading = read(capture.screen, harnesses: harnesses) else { return nil }
        if let hook = capture.hook.flatMap(AgentHookState.parse) { reading.state = hook.applied(to: reading.state) }
        return reading
    }

    public static func canRead(_ harnesses: Set<HarnessID>) -> Bool { harnesses.contains(.claude) }
}

public enum FocusQuickReplies {
    public static let defaults = ["Continue", "I agree", "Yes", "Go ahead", "Commit and push", "Try again"]
}

extension RemoteCommands {
    static let screenStart: Character = "\u{1e}"
    static let screenNameEnd: Character = "\u{1f}"

    /// A long answer starts above the visible screen, so the read reaches
    /// this many lines back.
    static let scrollback = 300

    /// Every named session's screen in one login, each after a
    /// `<RS>name<US>` marker, and after a `<GS>` what the hook last wrote
    /// for that session, when there is a hook.
    public static func captureScreens(sessions: [String]) -> String {
        let names = sessions.map(shellSingleQuoted).joined(separator: " ")
        return "for s in \(names); do printf '\\036%s\\037' \"$s\"; "
            + "tmux capture-pane -p -S -\(scrollback) -t \"$s\" 2>/dev/null; printf '\\035'; "
            + "cat \"$HOME/\(FocusHooks.stateFolder)/$(printf %s \"$s\" | tr -c 'A-Za-z0-9._-' '_').json\" 2>/dev/null; "
            + "done; true"
    }

    public static func parseScreens(_ output: String) -> [String: AgentCapture] {
        var screens: [String: AgentCapture] = [:]
        for chunk in output.split(separator: screenStart, omittingEmptySubsequences: true) {
            guard let end = chunk.firstIndex(of: screenNameEnd) else { continue }
            let body = chunk[chunk.index(after: end)...]
            let parts = body.split(separator: hookStart, maxSplits: 1, omittingEmptySubsequences: false)
            let hook = parts.count > 1 ? String(parts[1]) : ""
            screens[String(chunk[..<end])] = AgentCapture(
                screen: String(parts.first ?? ""), hook: hook.isEmpty ? nil : hook)
        }
        return screens
    }

    public static func pressEscape(session: String) -> String {
        "tmux send-keys -t \(shellSingleQuoted(session)) Escape"
    }
}
