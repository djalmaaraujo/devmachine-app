import XCTest
@testable import DevmachineCore

final class AgentScreenTests: XCTestCase {
    private let rule = String(repeating: "─", count: 60)

    func testQuestionWithOptionsIsAChoice() {
        let screen = """
        ⏺ I need one decision before going on.

        \(rule)
         ☐ Auth method

        Which auth method should acme/dash use?

        ❯ 1. OAuth
             The standard browser flow
          2. API key
             Simple, one secret
          3. Type something.
        \(rule)
          4. Chat about this

        Enter to select · ↑/↓ to navigate · Esc to cancel
        """
        guard case let .asking(ask) = ClaudeScreenReader.read(screen) else { return XCTFail("not asking") }
        XCTAssertEqual(ask.kind, .choice)
        XCTAssertEqual(ask.question, "Which auth method should acme/dash use?")
        XCTAssertEqual(ask.context, "☐ Auth method")
        XCTAssertEqual(ask.options.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(ask.options[0], .init(number: 1, label: "OAuth", detail: "The standard browser flow"))
        XCTAssertEqual(ask.options[3].label, "Chat about this")
        XCTAssertNil(ask.options[3].detail)
        XCTAssertEqual(ask.freeTextOption?.number, 3)
    }

    func testPermissionPromptKeepsTheCommandAsContext() {
        let screen = """
        ⏺ Bash(rm -rf build)

        \(rule)
         Bash command

           rm -rf build
           Remove the build folder

         Do you want to proceed?
           1. Yes
         ❯ 2. Yes, and don't ask again for rm commands
           3. No, and tell Claude what to do differently (esc)
        """
        guard case let .asking(ask) = ClaudeScreenReader.read(screen) else { return XCTFail("not asking") }
        XCTAssertEqual(ask.question, "Do you want to proceed?")
        XCTAssertEqual(ask.context, "Bash command\n\nrm -rf build Remove the build folder")
        XCTAssertEqual(ask.options.count, 3)
        XCTAssertEqual(ask.freeTextOption?.number, 3)
    }

    func testBoxedPromptLosesItsBorders() {
        let screen = """
        ╭──────────────────────────────╮
        │ Do you want to make this edit? │
        │ ❯ 1. Yes                       │
        │   2. No                        │
        ╰──────────────────────────────╯
        """
        guard case let .asking(ask) = ClaudeScreenReader.read(screen) else { return XCTFail("not asking") }
        XCTAssertEqual(ask.question, "Do you want to make this edit?")
        XCTAssertEqual(ask.options.map(\.label), ["Yes", "No"])
    }

    func testSpinnerLineIsWorking() {
        let screen = """
        ⏺ Reading the files.

        ✻ Brewing… (12s · ↓ 1.2k tokens · esc to interrupt)

        \(rule)
        ❯
        \(rule)
          ⏵⏵ bypass permissions on
        """
        XCTAssertEqual(ClaudeScreenReader.read(screen), .working("Brewing… 12s"))
    }

    func testInterruptHintInTheFooterIsWorkingToo() {
        let screen = """
          ⎿  Running…

        · Thundering… (12m 56s · ↓ 42.4k tokens)

        \(rule)
        ❯ 
        \(rule)
          ⏵⏵ bypass permissions on · esc to interrupt
        """
        XCTAssertEqual(ClaudeScreenReader.read(screen), .working("Thundering… 12m 56s"))
    }

    func testSpinnerAloneIsWorkingWhenTheFooterIsCutShort() {
        let screen = """
        ⏺ Running 1 shell command…
          ⎿  $ swift test

        ✽ Orchestrating… (12m 32s · ↓ 2.6k tokens)
        \(rule)
        ❯ 
        \(rule)
          ⏵⏵ bypass permissions on · 1 shell
        """
        XCTAssertEqual(ClaudeScreenReader.read(screen), .working("Orchestrating… 12m 32s"))
    }

    func testAFinishedTurnNeedsThePersonOnlyWhenItAsks() {
        let report = AgentAsk(kind: .finished, context: "Is it done? Yes.\n\nAll tests pass.\n\nPushed to main.", question: "")
        let asks = AgentAsk(kind: .finished, context: "All tests pass.\n\nWant me to commit it?", question: "")
        let blocked = AgentAsk(kind: .finished, context: "Stuck.\n\nNeeds input: the key for acme.", question: "")
        XCTAssertFalse(report.needsPerson)
        XCTAssertTrue(asks.needsPerson)
        XCTAssertTrue(blocked.needsPerson)
        XCTAssertTrue(AgentAsk(kind: .choice, context: "", question: "Proceed", options: []).needsPerson)
    }

    func testLastAnswerOverTheInputBoxIsFinished() {
        let screen = """
        ❯ fix the login test

        ⏺ Bash(swift test)
          ⎿  ok

        ⏺ The login test passes now. I changed one
          line in the token check.

          - acme/dash: token expiry uses <=
          Want me to commit it?

        ✻ Cogitated for 18s
        \(rule)
        ❯
        \(rule)
          Model: Opus | ⎇ main
        """
        guard case let .asking(ask) = ClaudeScreenReader.read(screen) else { return XCTFail("not asking") }
        XCTAssertEqual(ask.kind, .finished)
        XCTAssertEqual(
            ask.context,
            "The login test passes now. I changed one line in the token check.\n\n"
                + "- acme/dash: token expiry uses <= Want me to commit it?")
        XCTAssertTrue(ask.options.isEmpty)
    }

    func testTheAnswerMarkOfAnotherSystemAndADraftInTheInputBoxStillFinish() {
        let screen = """
        ● Pushed both branches.

          needs input: Send me the link of the issue for acme/dash.

        ✻ Baked for 8m 37s
        \(rule)
        ❯ go ahead with the deploy
        \(rule)
          ⏵⏵ bypass permissions on
        """
        guard case let .asking(ask) = ClaudeScreenReader.read(screen) else { return XCTFail("not asking") }
        XCTAssertEqual(ask.kind, .finished)
        XCTAssertTrue(ask.needsPerson)
        XCTAssertEqual(
            ask.context, "Pushed both branches.\n\nneeds input: Send me the link of the issue for acme/dash.")
    }

    func testTheSessionSurveyIsNotAQuestionForThePerson() {
        let survey = """

        ● How is Claude doing this session? (optional)
          1: Bad    2: Fine   3: Good   0: Dismiss

        \(rule)
        ❯ 
        \(rule)
        """
        guard case let .asking(ask) = ClaudeScreenReader.read("● Pushed to main.\n" + survey) else {
            return XCTFail("not asking")
        }
        XCTAssertEqual(ask.context, "Pushed to main.")
        XCTAssertFalse(ask.needsPerson)
        XCTAssertEqual(ClaudeScreenReader.read(survey), .idle)
        let oneLine = "● How is Claude doing this session? (optional) 1: Bad  2: Fine  3: Good  0: Dismiss"
        XCTAssertEqual(ClaudeScreenReader.read(oneLine + "\n\(rule)\n❯ \n\(rule)\n"), .idle)
    }

    func testReadingKeepsTheTranscriptThePromptAndTheStatusLine() {
        let screen = """
        ❯ fix the login test

        ⏺ Bash(swift test)
          ⎿  ok

        ⏺ Done.

        ✻ Cogitated for 18s
        \(rule)
        ❯ 
        \(rule)
          Model: Opus | ⎇ main
          ⏵⏵ accept edits on
        """
        let reading = ClaudeScreenReader.reading(screen)
        XCTAssertEqual(reading.lastPrompt, "fix the login test")
        XCTAssertEqual(reading.footer, "Model: Opus | ⎇ main")
        XCTAssertEqual(reading.transcript.first, "❯ fix the login test")
        XCTAssertEqual(reading.transcript.last, "✻ Cogitated for 18s")
        XCTAssertEqual(reading.state, ClaudeScreenReader.read(screen))
        let shell = ClaudeScreenReader.reading("alice@acme ~ $ ls\ndash\n")
        XCTAssertEqual(shell.transcript, ["alice@acme ~ $ ls", "dash"])
        XCTAssertNil(shell.footer)
    }

    func testNumberedListInAnAnswerIsNotAChoice() {
        let screen = """
        ⏺ Two steps:

          1. Build
          2. Test

        \(rule)
        ❯
        \(rule)
        """
        guard case let .asking(ask) = ClaudeScreenReader.read(screen) else { return XCTFail("not asking") }
        XCTAssertEqual(ask.kind, .finished)
    }

    func testEmptySessionIsIdle() {
        XCTAssertEqual(ClaudeScreenReader.read("\(rule)\n❯ \n\(rule)\n"), .idle)
        XCTAssertEqual(ClaudeScreenReader.read("alice@acme ~ $ "), .idle)
    }

    func testCaptureScreensRoundTrips() {
        XCTAssertEqual(
            RemoteCommands.captureScreens(sessions: ["dash", "it's"]),
            "for s in 'dash' 'it'\\''s'; do printf '\\036%s\\037' \"$s\"; "
                + "tmux capture-pane -p -S -300 -t \"$s\" 2>/dev/null; printf '\\035'; "
                + "cat \"$HOME/.local/state/devmachine/focus/$(printf %s \"$s\" | tr -c 'A-Za-z0-9._-' '_').json\" 2>/dev/null; "
                + "done; true")
        let output = "\u{1e}dash\u{1f}line one\nline two\n\u{1d}{\"a\":1}\u{1e}api\u{1f}\u{1d}\u{1e}web\u{1f}hello\n"
        XCTAssertEqual(
            RemoteCommands.parseScreens(output),
            [
                "dash": AgentCapture(screen: "line one\nline two\n", hook: "{\"a\":1}"),
                "api": AgentCapture(screen: ""), "web": AgentCapture(screen: "hello\n"),
            ])
    }

    func testSubmitWaitsBeforeReturnSoTheAgentDoesNotReadAPaste() {
        XCTAssertEqual(
            RemoteCommands.submitKeys(session: "dash", text: "go on"),
            "tmux send-keys -t 'dash' -l -- 'go on'; sleep 0.4; tmux send-keys -t 'dash' Enter")
    }

    func testPressEscapeNamesTheSession() {
        XCTAssertEqual(RemoteCommands.pressEscape(session: "dash"), "tmux send-keys -t 'dash' Escape")
    }
}

final class FocusSuggestionsTests: XCTestCase {
    func testParseKeepsFourCleanLines() {
        let output = """
        1. Commit it
        - "Fix the flaky test first"
        Commit it

        Show me the diff
        \(String(repeating: "x", count: 81))
        Open a PR
        One more
        """
        XCTAssertEqual(
            FocusSuggestions.parse(output),
            ["Commit it", "Fix the flaky test first", "Show me the diff", "Open a PR"])
    }

    func testArgumentsRunWithoutToolsAndKeepTheEndOfALongMessage() {
        let message = "start" + String(repeating: "a", count: FocusSuggestions.messageLimit) + "end"
        let arguments = FocusSuggestions.arguments(message: message)
        XCTAssertEqual(Array(arguments.prefix(3)), ["-p", "--model", "haiku"])
        XCTAssertTrue(arguments.contains("--no-session-persistence"))
        XCTAssertEqual(arguments[arguments.count - 3], "")
        XCTAssertEqual(arguments[arguments.count - 2], "--")
        XCTAssertTrue(arguments.last?.hasSuffix("end\n</message>") == true)
        XCTAssertFalse(arguments.last?.contains("start") == true)
    }
}

final class FocusIslandTests: XCTestCase {
    func testANotchScreenGetsABandWithAWingOnEachSide() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notch = FocusIsland.notch(screenWidth: 1512, topInset: 32, left: 660, right: 660)
        XCTAssertEqual(notch, CGSize(width: 192, height: 32))
        XCTAssertEqual(
            FocusIsland.frame(screen: screen, notch: notch),
            CGRect(x: 756 - 96 - FocusIsland.wing, y: 950, width: 192 + 2 * FocusIsland.wing, height: 32))
    }

    func testAnyOtherScreenGetsAPillUnderItsTopEdge() {
        XCTAssertNil(FocusIsland.notch(screenWidth: 2560, topInset: 0, left: nil, right: nil))
        XCTAssertNil(FocusIsland.notch(screenWidth: 1512, topInset: 32, left: nil, right: 660))
        let screen = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        XCTAssertEqual(
            FocusIsland.frame(screen: screen, notch: nil),
            CGRect(x: 1512 + 1280 - 160, y: 1240 - 6 - 38, width: 320, height: 38))
    }

    func testTitleNamesTheFirstSessionAndCountsTheRest() {
        XCTAssertEqual(FocusIsland.title(sessions: []), "")
        XCTAssertEqual(FocusIsland.title(sessions: ["dash"]), "dash")
        XCTAssertEqual(FocusIsland.title(sessions: ["dash", "api", "web"]), "dash +2")
    }
}
