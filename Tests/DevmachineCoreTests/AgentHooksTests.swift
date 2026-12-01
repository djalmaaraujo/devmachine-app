import XCTest
@testable import DevmachineCore

final class AgentHooksTests: XCTestCase {
    private let stop = #"{"hook_event_name":"Stop","last_assistant_message":"Pushed to main.\n\nWant a PR too?"}"#
    private let ask = """
    {"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which auth?",\
    "options":[{"label":"OAuth","description":"Browser flow"},{"label":"API key"}]}]}}
    """
    private let idleBox = "\(String(repeating: "─", count: 30))\n❯ \n\(String(repeating: "─", count: 30))\n"

    func testEachEventBecomesAState() {
        XCTAssertEqual(AgentHookState.parse(stop), .stopped(message: "Pushed to main.\n\nWant a PR too?"))
        XCTAssertEqual(
            AgentHookState.parse(ask),
            .question("Which auth?", [
                .init(number: 1, label: "OAuth", detail: "Browser flow"), .init(number: 2, label: "API key"),
            ]))
        XCTAssertEqual(
            AgentHookState.parse(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash"}"#), .permission(tool: "Bash"))
        XCTAssertEqual(AgentHookState.parse(#"{"hook_event_name":"PreToolUse","tool_name":"Bash"}"#), .working)
        XCTAssertEqual(AgentHookState.parse(#"{"hook_event_name":"UserPromptSubmit"}"#), .working)
        XCTAssertNil(AgentHookState.parse("not json"))
        XCTAssertNil(AgentHookState.parse("{}"))
    }

    func testTheScreenWinsWhenItShowsAMenuOrASpinner() {
        let stopped = AgentHookState.stopped(message: "Done. Ship it?")
        let menu = AgentScreenState.asking(AgentAsk(kind: .choice, context: "", question: "Proceed?"))
        XCTAssertEqual(stopped.applied(to: .working("Brewing… 3s")), .working("Brewing… 3s"))
        XCTAssertEqual(stopped.applied(to: menu), menu)
        XCTAssertEqual(
            stopped.applied(to: .idle), .asking(AgentAsk(kind: .finished, context: "Done. Ship it?", question: "")))
        XCTAssertEqual(AgentHookState.stopped(message: "").applied(to: .idle), .idle)
        XCTAssertEqual(AgentHookState.working.applied(to: .idle), .idle)
    }

    func testAReadTakesTheStopMessageOverWhatTheScreenShows() {
        let screen = "● How is Claude doing this session? (optional)\n\(idleBox)"
        let reading = AgentScreenReaders.read(AgentCapture(screen: screen, hook: stop), harnesses: [.claude])
        guard case let .asking(found)? = reading?.state else { return XCTFail("not asking") }
        XCTAssertEqual(found.context, "Pushed to main.\n\nWant a PR too?")
        XCTAssertTrue(found.needsPerson)
        let asked = AgentScreenReaders.read(AgentCapture(screen: idleBox, hook: ask), harnesses: [.claude])
        guard case let .asking(question)? = asked?.state else { return XCTFail("not asking") }
        XCTAssertEqual(question.question, "Which auth?")
        XCTAssertEqual(question.options.map(\.label), ["OAuth", "API key"])
        XCTAssertEqual(AgentScreenReaders.read(AgentCapture(screen: idleBox), harnesses: [.claude])?.state, .idle)
    }

    func testMergingAddsTheHookOnceAndKeepsTheRest() throws {
        let before = Data(#"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"/Users/alice/other"}]}]}}"#.utf8)
        XCTAssertFalse(FocusHooks.isInstalled(settings: before))
        XCTAssertFalse(FocusHooks.isInstalled(settings: nil))
        let merged = try FocusHooks.merged(settings: before)
        XCTAssertTrue(FocusHooks.isInstalled(settings: merged))
        XCTAssertEqual(try FocusHooks.merged(settings: merged), merged)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: merged) as? [String: Any])
        XCTAssertEqual(root["model"] as? String, "opus")
        let hooks = try XCTUnwrap(root["hooks"] as? [String: [[String: Any]]])
        XCTAssertEqual(Set(hooks.keys), Set(FocusHooks.events))
        XCTAssertEqual(hooks["Stop"]?.count, 2)
        XCTAssertTrue(FocusHooks.isInstalled(settings: try FocusHooks.merged(settings: nil)))
        XCTAssertTrue(FocusHooks.isInstalled(settings: try FocusHooks.merged(settings: Data("\n".utf8))))
        XCTAssertThrowsError(try FocusHooks.merged(settings: Data("[1]".utf8)))
    }

    func testTheStateFileNameKeepsOnlySafeCharacters() {
        XCTAssertEqual(FocusHooks.stateFileName(session: "dash"), "dash.json")
        XCTAssertEqual(FocusHooks.stateFileName(session: "acme/dash 2"), "acme_dash_2.json")
    }

    func testTheScriptKeepsTheNewestEventAndForgetsAnEndedSession() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let script = home.appendingPathComponent("hook.sh")
        try Data(FocusHooks.script.utf8).write(to: script)
        let state = home.appendingPathComponent(FocusHooks.stateFolder)
            .appendingPathComponent(FocusHooks.stateFileName(session: "acme/dash"))

        func run(_ payload: String, session: String? = "acme/dash") throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path]
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
            if let session { process.environment?["ZMX_SESSION"] = session }
            let input = Pipe()
            let output = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = output
            try process.run()
            input.fileHandleForWriting.write(Data(payload.utf8))
            input.fileHandleForWriting.closeFile()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }

        XCTAssertEqual(try run(#"{"hook_event_name":"UserPromptSubmit"}"#), "")
        XCTAssertEqual(try run(stop), "")
        XCTAssertEqual(AgentHookState.parse(try String(contentsOf: state, encoding: .utf8)),
                       .stopped(message: "Pushed to main.\n\nWant a PR too?"))
        XCTAssertEqual(try run(#"{"hook_event_name":"SessionEnd"}"#), "")
        XCTAssertFalse(FileManager.default.fileExists(atPath: state.path))
        XCTAssertEqual(try run(stop, session: nil), "")
        XCTAssertFalse(FileManager.default.fileExists(atPath: state.path))
    }

    func testTheInstallCommandCarriesBothFilesAndKeepsACopy() {
        let command = RemoteCommands.installFocusHooks(script: Data("a".utf8), settings: Data("{}".utf8))
        XCTAssertTrue(command.hasPrefix("set -e; mkdir -p \"$HOME/.local/share/devmachine\" \"$HOME/.claude\"; "))
        XCTAssertTrue(command.contains("printf %s YQ== | base64 -d > \"$HOME/.local/share/devmachine/focus-hook.sh\""))
        XCTAssertTrue(command.contains("cp \"$HOME/.claude/settings.json\" \"$HOME/.claude/settings.json\".before-devmachine"))
        XCTAssertTrue(command.hasSuffix("mv \"$HOME/.claude/settings.json\".new \"$HOME/.claude/settings.json\""))
    }
}
