import XCTest
@testable import DevmachineCore

final class LogFilterTests: XCTestCase {
    private let log = [
        "10:00:01 start worker 1",
        "10:00:02 ERROR connection refused",
        "10:00:03 request ok in 12ms",
        "10:00:04 error: timeout after 30s, retrying after an error",
        "10:00:05 request ok in 9ms",
        "10:00:06 Timeout while reading",
    ]

    private func filter(_ pattern: String?, ignoreCase: Bool = false) throws -> LogFilter {
        try LogFilter(pattern: pattern, ignoreCase: ignoreCase)
    }

    private func marked(_ line: LogModel.Line) -> [String] {
        line.matches.map { (line.text as NSString).substring(with: NSRange(location: $0.lowerBound, length: $0.count)) }
    }

    func testOnlyTheLinesThatMatchAreKeptNewestLast() throws {
        let model = try filter("error").apply(log, tail: nil)
        XCTAssertEqual(model.lines.map(\.id), [3])
        XCTAssertEqual(marked(model.lines[0]), ["error", "error"], "every match in a line is marked")
        XCTAssertEqual([model.matched, model.total], [1, 6])
        XCTAssertEqual(model.summary, "1 of 6 lines match")
    }

    func testIgnoringCaseIsAnOption() throws {
        let model = try filter("error|timeout", ignoreCase: true).apply(log, tail: nil)
        XCTAssertEqual(model.lines.map(\.id), [1, 3, 5])
        XCTAssertEqual(model.lines.map(marked), [["ERROR"], ["error", "timeout", "error"], ["Timeout"]])
        XCTAssertEqual(model.summary, "3 of 6 lines match")
        XCTAssertEqual(try filter("error|timeout").apply(log, tail: nil).lines.map(\.id), [3])
    }

    func testTheTailCutsAfterThePatternAndTheCountIsOfEverything() throws {
        let many = (0..<500).map { $0 % 10 == 0 ? "line \($0) error" : "line \($0) ok" }
        let model = try filter("error").apply(many, tail: 3)
        XCTAssertEqual(model.lines.map(\.id), [470, 480, 490], "the last three errors, not the errors of the last three lines")
        XCTAssertEqual(model.matched, 50)
        XCTAssertEqual(model.summary, "50 of 500 lines match")
        XCTAssertEqual(try filter("error").apply(many, tail: nil).lines.count, 50)
        XCTAssertEqual(try filter(nil).apply(many, tail: nil).lines.count, LogFilter.defaultTail)
    }

    func testWithNoPatternEveryLineIsKeptAndNothingIsMarked() throws {
        for pattern in [nil, ""] as [String?] {
            let model = try filter(pattern).apply(log, tail: 2)
            XCTAssertEqual(model.lines.map(\.id), [4, 5])
            XCTAssertTrue(model.lines.allSatisfy { $0.matches.isEmpty })
            XCTAssertFalse(model.hasPattern)
            XCTAssertEqual(model.summary, "6 lines")
        }
        XCTAssertEqual(try filter(nil).apply(["one"], tail: nil).summary, "1 line")
    }

    func testEmptyOutputAndNoMatchSaySo() throws {
        let empty = try filter("error").apply([], tail: nil)
        XCTAssertEqual(empty.lines, [])
        XCTAssertEqual(empty.summary, "No lines yet")
        XCTAssertEqual(try filter(nil).apply([], tail: nil).summary, "0 lines")
        let none = try filter("panic").apply(log, tail: nil)
        XCTAssertEqual(none.lines, [])
        XCTAssertEqual(none.summary, "No line of 6 matches")
        XCTAssertEqual(try filter("ok").apply(["ok"], tail: nil).summary, "1 of 1 line matches")
    }

    func testAnInvalidPatternIsAProblemNeverAFilterThatFailsOpen() {
        for pattern in ["(error", "[a-", "a{2,1}", "*error", "\\"] {
            XCTAssertThrowsError(try filter(pattern), pattern) { error in
                XCTAssertEqual((error as? LogPatternProblem)?.message, "view.pattern \"\(pattern)\" is not a regular expression", pattern)
            }
        }
    }

    func testWhatOnlyOneEngineReadsIsRefused() {
        XCTAssertThrowsError(try filter("error(?=:)")) { error in
            XCTAssertEqual("\(error)", "view.pattern \"error(?=:)\" holds a lookahead, which the CLI's engine does not read")
        }
        XCTAssertThrowsError(try filter("(?!ok)error"))
        XCTAssertThrowsError(try filter("(?<=10:)00")) { error in
            XCTAssertTrue("\(error)".contains("lookbehind"))
        }
        XCTAssertThrowsError(try filter("(?<!x)y"))
        XCTAssertThrowsError(try filter(#"(a)\1"#)) { error in
            XCTAssertTrue("\(error)".contains("backreference"))
        }
        XCTAssertNoThrow(try filter(#"\d+ms|\berror\b|\(\?=|(?:a|b)|(?i)x|\\1"#), "escapes, a plain group and an escaped backslash are fine")
        let long = String(repeating: "a", count: LogFilter.longestPattern + 1)
        XCTAssertThrowsError(try filter(long)) { error in
            XCTAssertEqual("\(error)", "view.pattern is 201 characters long, and a pattern holds at most 200")
        }
        XCTAssertNoThrow(try filter(String(repeating: "a", count: LogFilter.longestPattern)))
    }

    func testAPatternThatMatchesNothingStillPicksTheLineAndMarksNothing() throws {
        let model = try filter("x*").apply(["abc", "axxb"], tail: nil)
        XCTAssertEqual(model.lines.map(\.id), [0, 1])
        XCTAssertEqual(model.lines.map(marked), [[], ["xx"]])
    }

    func testColourCodesAreOutBeforeThePatternIsTried() throws {
        let model = try filter("^error").apply(["\u{1B}[31merror\u{1B}[0m: disk full", "ok"], tail: nil)
        XCTAssertEqual(model.lines.map(\.text), ["error: disk full"])
        XCTAssertEqual(marked(model.lines[0]), ["error"])
    }

    func testMatchesAreMarkedWhereTheyAreInTextThatIsNotASCII() throws {
        let model = try filter("erro", ignoreCase: true).apply(["🚨 café: ERRO na conexão"], tail: nil)
        XCTAssertEqual(marked(model.lines[0]), ["ERRO"])
    }

    func testAVeryLongLineIsCutBeforeItIsMatched() throws {
        let line = String(repeating: "a", count: 5000) + " error"
        let model = try filter("a+").apply([line], tail: nil)
        XCTAssertEqual(model.lines[0].text.utf16.count, LogFilter.longestLine + 1)
        XCTAssertEqual(try filter("error").apply([line], tail: nil).lines.count, 0, "past the cut nothing is read")
    }

    func testATextIsSplitTheWayATextViewTailsIt() throws {
        let model = try filter("b").apply(text: "a\r\nb\nab\n", tail: nil)
        XCTAssertEqual(model.lines.map(\.text), ["b", "ab"])
        XCTAssertEqual(model.total, 3)
    }

    // MARK: reading

    func testTheReaderRefusesAPatternItCannotUse() throws {
        let source = WidgetSource.command(CommandSource(
            run: "x", script: nil, args: [], shell: false, target: .local, every: .interval(30), timeout: 30, mode: .poll,
            keep: 200, parse: .text))
        func read(_ fields: [String: WidgetValue]) throws -> WidgetView {
            try WidgetViewReader.read(.object(fields), source: source, sourceWritesParse: true, scope: .inline(contextKeys: []))
        }
        let view = try read(["kind": .string("log"), "pattern": .string("error|timeout"), "ignore_case": .bool(true), "tail": .int(50)])
        XCTAssertEqual([view.pattern, view.tail.map(String.init)], ["error|timeout", "50"])
        XCTAssertTrue(view.ignoreCase)
        let bare = try read(["kind": .string("log")])
        XCTAssertNil(bare.pattern)
        XCTAssertFalse(bare.ignoreCase)
        func message(_ fields: [String: WidgetValue]) -> String? {
            do {
                _ = try read(fields)
                return nil
            } catch {
                return (error as? WidgetSpecProblem)?.message
            }
        }
        XCTAssertEqual(message(["kind": .string("log"), "pattern": .string("(error")]), "view.pattern \"(error\" is not a regular expression")
        XCTAssertEqual(message(["kind": .string("log"), "pattern": .int(5)]), "view.pattern must be text: a regular expression in quotes")
        XCTAssertEqual(message(["kind": .string("log"), "ignore_case": .string("yes")]), "view.ignore_case must be true or false")
        XCTAssertEqual(message(["kind": .string("log"), "tail": .int(5000)]), "view.tail 5000 is outside 1 to 2000 lines")
        XCTAssertEqual(message(["kind": .string("log"), "wrap": .bool(false)]), "view.wrap is not a field of a log view")
        XCTAssertFalse(WidgetContract.current.viewGrows("log"))
    }
}
