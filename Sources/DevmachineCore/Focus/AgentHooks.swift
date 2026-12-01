import Foundation

/// What Claude Code's own hooks last said about a session. The hook script
/// keeps the newest event's payload in one file per session; the screen stays
/// the source for menus (it has their numbers) and for anything a hook never
/// reports, such as a turn the person interrupted.
public enum AgentHookState: Equatable, Sendable {
    case working
    case question(String, [AgentAsk.Option])
    case permission(tool: String)
    case stopped(message: String)

    public static let askTool = "AskUserQuestion"

    public static func parse(_ payload: String) -> AgentHookState? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let event = object["hook_event_name"] as? String
        else { return nil }
        let tool = object["tool_name"] as? String ?? ""
        switch event {
        case "Stop":
            let message = object["last_assistant_message"] as? String ?? ""
            return .stopped(message: message.trimmingCharacters(in: .whitespacesAndNewlines))
        case "PermissionRequest":
            return tool == askTool ? question(in: object) ?? .working : .permission(tool: tool)
        case "PreToolUse" where tool == askTool:
            return question(in: object) ?? .working
        default:
            return .working
        }
    }

    private static func question(in object: [String: Any]) -> AgentHookState? {
        guard let input = object["tool_input"] as? [String: Any],
              let first = (input["questions"] as? [[String: Any]])?.first,
              let text = first["question"] as? String
        else { return nil }
        let options = (first["options"] as? [[String: Any]] ?? []).enumerated().compactMap { index, option in
            (option["label"] as? String).map {
                AgentAsk.Option(number: index + 1, label: $0, detail: option["description"] as? String)
            }
        }
        return .question(text, options)
    }

    /// The screen wins whenever it shows a menu or a spinner: a hook's last
    /// word can be an answer old, and an interrupted turn fires no hook.
    public func applied(to screen: AgentScreenState) -> AgentScreenState {
        switch screen {
        case .working: return screen
        case let .asking(ask) where ask.kind == .choice: return screen
        default: break
        }
        switch self {
        case .working:
            return screen
        case let .stopped(message):
            return message.isEmpty ? screen : .asking(AgentAsk(kind: .finished, context: message, question: ""))
        case let .question(text, options):
            return .asking(AgentAsk(kind: .choice, context: "", question: text, options: options))
        case let .permission(tool):
            return .asking(AgentAsk(kind: .choice, context: "", question: "Claude asks to use \(tool)."))
        }
    }
}

/// The hook that reports to the app, and its place in Claude Code's settings.
public enum FocusHooks {
    public static let events = ["UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"]
    public static let scriptFolder = ".local/share/devmachine"
    public static let scriptName = "focus-hook.sh"
    public static let stateFolder = ".local/state/devmachine/focus"
    public static let settingsPath = ".claude/settings.json"
    public static let command = "\"$HOME/\(scriptFolder)/\(scriptName)\""

    /// It prints nothing and always exits 0: a hook's output reaches the
    /// agent, and a failing hook stops the tool it ran before.
    public static let script = """
    #!/bin/sh
    s="${ZMX_SESSION:-}"
    if [ -z "$s" ] && [ -n "${TMUX_PANE:-}" ]; then
      s=$(tmux display-message -p -t "$TMUX_PANE" '#S' 2>/dev/null)
    fi
    if [ -z "$s" ]; then cat >/dev/null; exit 0; fi
    d="$HOME/\(stateFolder)"
    mkdir -p "$d" 2>/dev/null
    f="$d/$(printf %s "$s" | tr -c 'A-Za-z0-9._-' '_').json"
    t="$f.$$"
    cat > "$t" 2>/dev/null || exit 0
    if grep -q '"hook_event_name" *: *"SessionEnd"' "$t" 2>/dev/null; then
      rm -f "$t" "$f"
    else
      mv -f "$t" "$f"
    fi
    exit 0

    """

    public static func stateFileName(session: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        return String(session.map { allowed.contains($0) ? $0 : "_" }) + ".json"
    }

    public static func isInstalled(settings: Data?) -> Bool {
        guard let hooks = object(settings)?["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { has(hooks[$0]) }
    }

    public struct UnreadableSettings: Error, Equatable {
        public init() {}
    }

    /// The settings with the hook on every event it needs. Whatever else is
    /// there stays; a file that is not a JSON object is refused, not replaced.
    public static func merged(settings: Data?) throws -> Data {
        var root: [String: Any] = [:]
        if let settings, !settings.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            guard let found = object(settings) else { throw UnreadableSettings() }
            root = found
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for event in events where !has(hooks[event]) {
            let entry: [String: Any] = ["hooks": [["type": "command", "command": command]]]
            hooks[event] = (hooks[event] as? [Any] ?? []) + [entry]
        }
        root["hooks"] = hooks
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private static func object(_ settings: Data?) -> [String: Any]? {
        settings.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private static func has(_ entries: Any?) -> Bool {
        (entries as? [[String: Any]] ?? []).contains { entry in
            (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String) == command }
        }
    }
}

public struct AgentCapture: Equatable, Sendable {
    public var screen: String
    public var hook: String?

    public init(screen: String, hook: String? = nil) {
        self.screen = screen
        self.hook = hook
    }
}

extension RemoteCommands {
    static let hookStart: Character = "\u{1d}"

    public static let readClaudeSettings = "cat \"$HOME/\(FocusHooks.settingsPath)\" 2>/dev/null; true"

    /// Writes the script and the settings, keeping the settings there were
    /// beside the new ones. Both travel as base64, so no quoting can break.
    public static func installFocusHooks(script: Data, settings: Data) -> String {
        let folder = "\"$HOME/\(FocusHooks.scriptFolder)\""
        let file = "\"$HOME/\(FocusHooks.scriptFolder)/\(FocusHooks.scriptName)\""
        let target = "\"$HOME/\(FocusHooks.settingsPath)\""
        return "set -e; mkdir -p \(folder) \"$HOME/.claude\"; "
            + "printf %s \(script.base64EncodedString()) | base64 -d > \(file); chmod 755 \(file); "
            + "[ ! -f \(target) ] || cp \(target) \(target).before-devmachine; "
            + "printf %s \(settings.base64EncodedString()) | base64 -d > \(target).new; mv \(target).new \(target)"
    }
}
