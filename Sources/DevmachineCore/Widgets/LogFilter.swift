import Foundation

/// Why a log view's pattern cannot be used, in the words the board shows.
public struct LogPatternProblem: Error, Equatable, Sendable, CustomStringConvertible {
    public let message: String

    public var description: String { message }
}

/// The last lines of an output that match a pattern, with where each match
/// is, so the view only draws.
public struct LogModel: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        public let id: Int
        public let text: String
        /// Where the pattern matched, in UTF-16 offsets of `text`; empty
        /// with no pattern.
        public let matches: [Range<Int>]
    }

    /// The newest line last.
    public let lines: [Line]
    /// How many lines matched in everything the source gave, kept or not.
    public let matched: Int
    /// How many lines the source gave.
    public let total: Int
    public let hasPattern: Bool

    /// "3 of 500 lines match", "No line matches", "500 lines".
    public var summary: String {
        guard hasPattern else { return total == 1 ? "1 line" : "\(total) lines" }
        if total == 0 { return "No lines yet" }
        if matched == 0 { return "No line of \(total) matches" }
        return "\(matched) of \(total) \(total == 1 ? "line matches" : "lines match")"
    }
}

/// A log view's pattern, compiled once. The CLI checks the same text with
/// Go's engine, which has no lookaround and no backreference, so those are
/// refused here too: a board both sides accept means the same on both.
public struct LogFilter: Sendable {
    public static let viewKind = "log"
    public static let longestPattern = 200
    public static let defaultTail = 200
    /// A line longer than this is matched and drawn up to here: one line of
    /// a megabyte must not stall the card.
    public static let longestLine = 2000

    private let regex: NSRegularExpression?

    public var hasPattern: Bool { regex != nil }

    /// No pattern, or an empty one, keeps every line.
    public init(pattern: String?, ignoreCase: Bool) throws {
        guard let pattern, !pattern.isEmpty else {
            regex = nil
            return
        }
        if let problem = Self.problem(in: pattern) { throw LogPatternProblem(message: problem) }
        do {
            regex = try NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
        } catch {
            throw LogPatternProblem(message: "view.pattern \"\(pattern)\" is not a regular expression")
        }
    }

    /// What the reader refuses before compiling: a pattern too long, or
    /// one only this engine reads.
    static func problem(in pattern: String) -> String? {
        if pattern.unicodeScalars.count > longestPattern {
            return "view.pattern is \(pattern.unicodeScalars.count) characters long, and a pattern holds at most \(longestPattern)"
        }
        var escaped = false
        var previous: Character?
        var beforePrevious: Character?
        for character in pattern {
            defer {
                beforePrevious = previous
                previous = character
            }
            if escaped {
                escaped = false
                if character.isNumber, character != "0" {
                    return "view.pattern \"\(pattern)\" holds a backreference (\\\(character)), which the CLI's engine does not read"
                }
                continue
            }
            if character == "\\" {
                escaped = true
                continue
            }
            if previous == "?", beforePrevious == "(", character == "=" || character == "!" {
                return "view.pattern \"\(pattern)\" holds a lookahead, which the CLI's engine does not read"
            }
            if previous == "<", beforePrevious == "?", character == "=" || character == "!" {
                return "view.pattern \"\(pattern)\" holds a lookbehind, which the CLI's engine does not read"
            }
        }
        return nil
    }

    /// `lines` oldest first, as the source gave them. Colour codes are out
    /// before the pattern is tried. With a pattern only matching lines are
    /// kept; `tail` cuts after that, from the end.
    public func apply(_ lines: [String], tail: Int?) -> LogModel {
        let keep = Swift.max(1, tail ?? Self.defaultTail)
        var kept: [LogModel.Line] = []
        var matched = 0
        for (index, raw) in lines.enumerated() {
            var text = LogText.plain(raw)
            if text.utf16.count > Self.longestLine { text = String(text.prefix(Self.longestLine)) + "…" }
            guard let regex else {
                kept.append(LogModel.Line(id: index, text: text, matches: []))
                continue
            }
            let found = regex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count))
            guard !found.isEmpty else { continue }
            matched += 1
            // A pattern that can match nothing (`a*`) still picks the line;
            // an empty match has nothing to mark.
            let ranges = found.filter { $0.range.length > 0 }.map { $0.range.location..<($0.range.location + $0.range.length) }
            kept.append(LogModel.Line(id: index, text: text, matches: ranges))
        }
        return LogModel(
            lines: Array(kept.suffix(keep)), matched: regex == nil ? lines.count : matched, total: lines.count,
            hasPattern: regex != nil)
    }

    /// A text's lines the way a `text` view tails them, then filtered.
    public func apply(text: String, tail: Int?) -> LogModel {
        apply(TextTail.lines(of: text, tail: nil), tail: tail)
    }
}
