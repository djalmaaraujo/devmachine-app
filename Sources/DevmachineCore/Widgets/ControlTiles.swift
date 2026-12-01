import Foundation

/// The views that are a control to press instead of an output to read.
public enum ControlViews {
    public static let button = "button"
    public static let toggle = "toggle"
    public static let buttons = "buttons"
    public static let launcher = "launcher"

    public static let kinds: Set<String> = [button, toggle, buttons, launcher]

    public static func isControl(_ kind: String) -> Bool { kinds.contains(kind) }

    /// The SF Symbol a tile draws when its view names none.
    public static func defaultIcon(_ kind: String) -> String {
        switch kind {
        case toggle: return "power"
        case launcher: return "arrow.up.forward.app"
        default: return "play.fill"
        }
    }
}

/// What a tile says about its last run. A success shows for a moment and
/// then leaves; a failure stays until the next run.
public enum TileStatus: Equatable, Sendable {
    case idle
    case running
    case succeeded
    case failed(SourceError)

    public static let successShownFor: TimeInterval = 3

    public static func of(isRunning: Bool, error: SourceError?, lastSuccess: Date?, now: Date) -> TileStatus {
        if isRunning { return .running }
        if let error { return .failed(error) }
        if let lastSuccess, now.timeIntervalSince(lastSuccess) < successShownFor { return .succeeded }
        return .idle
    }

    /// One button of a grid, from how its last press went.
    public static func of(press: ActionRunState?, now: Date) -> TileStatus {
        switch press {
        case nil: return .idle
        case .running?: return .running
        case let .failed(error)?: return .failed(error)
        case let .succeeded(date)?: return of(isRunning: false, error: nil, lastSuccess: date, now: now)
        }
    }

    public var accessibilityText: String? {
        switch self {
        case .idle: return nil
        case .running: return "running"
        case .succeeded: return "done"
        case let .failed(error): return "failed: \(error.title)"
        }
    }
}

/// How a tile lays out its icon and words in the frame it has, in points at
/// 100%. A short or narrow tile puts them side by side; a roomy one stacks
/// them and grows them with the frame.
public struct ControlTileLayout: Equatable, Sendable {
    public enum Arrangement: Equatable, Sendable { case row, stacked }

    public let arrangement: Arrangement
    public let iconSize: Double
    public let labelSize: Double
    public let showsCaption: Bool

    /// The smallest side a control may have and still be easy to touch.
    public static let touchTarget: Double = 44
    static let stackedMinimum: Double = 120

    /// `inGrid` is one button of several: a narrow cell has no room for
    /// words beside the icon, so it stacks them small instead.
    public static func of(width: Double, height: Double, inGrid: Bool = false) -> ControlTileLayout {
        let side = min(width, height)
        if inGrid, width < 100, height >= 56, width < stackedMinimum || height < stackedMinimum {
            return ControlTileLayout(arrangement: .stacked, iconSize: 18, labelSize: 11, showsCaption: false)
        }
        guard width >= stackedMinimum, height >= stackedMinimum else {
            return ControlTileLayout(arrangement: .row, iconSize: 20, labelSize: 13, showsCaption: false)
        }
        return ControlTileLayout(
            arrangement: .stacked, iconSize: clamp(side * 0.28, 28, 96), labelSize: clamp(side * 0.09, 13, 28),
            showsCaption: height >= 150)
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        Swift.min(high, Swift.max(low, value.rounded()))
    }
}

/// The one line of a run's answer a tile has room for.
public enum TileCaption {
    public static let longest = 80

    public static func firstLine(of output: SourceOutput?) -> String? {
        let text: String
        switch output {
        case let .text(value)?, let .ansi(value)?: text = value
        case let .lines(lines)?: text = lines.first ?? ""
        case let .number(number)?: text = NumberText.plain(number)
        case .json?, .status?, nil: return nil
        }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return nil }
        return line.count > longest ? String(line.prefix(longest - 1)) + "…" : line
    }
}

/// A press that counts only once it has been held: a slip of a finger on a
/// touch display must not run a command that ends or removes something.
public enum HoldToConfirm {
    public static let duration: TimeInterval = 1

    /// How far the hold has come, 0...1, which the tile draws as it fills.
    public static func progress(elapsed: TimeInterval) -> Double {
        Swift.min(1, Swift.max(0, elapsed / duration))
    }

    public static func fires(elapsed: TimeInterval) -> Bool {
        elapsed >= duration
    }

    public static let hint = "Hold to run"
}

/// How one press of a control went. A failure stays until the next press.
public enum ActionRunState: Equatable, Sendable {
    case running
    case succeeded(Date)
    case failed(SourceError)
}

/// A toggle reads on or off from its source and runs one of two commands
/// when pressed.
public enum ToggleModel {
    public static let turnOn = "turn_on"
    public static let turnOff = "turn_off"

    /// What reads as on when the view has no `is_on` rule.
    public static let onWords: Set<String> = ["on", "true", "yes", "1"]

    public static func isOn(output: SourceOutput, view: WidgetView) throws -> Bool {
        let value = try ValueExtraction.value(from: output, view: view)
        if let rule = view.isOnRule { return rule.matches(number: value.number, text: value.text) }
        if case let .bool(flag) = value { return flag }
        if case .string = value {
            return onWords.contains(value.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        return (value.number ?? 0) != 0
    }

    /// The command a press runs: the one that leaves the state it shows.
    public static func action(whenOn isOn: Bool) -> String {
        isOn ? turnOff : turnOn
    }

    /// The tile spins only for a press, or for the first read: a state read
    /// again on a timer would flash it every few seconds.
    public static func status(_ state: SourceWidgetState, now: Date) -> TileStatus {
        let presses = [turnOn, turnOff].compactMap { state.actions[$0] }
        if presses.contains(.running) || (state.isRunning && state.output == nil) { return .running }
        for press in presses {
            if case let .failed(error) = press { return .failed(error) }
        }
        if let error = state.error { return .failed(error) }
        let last = presses.compactMap { press -> Date? in
            if case let .succeeded(date) = press { return date }
            return nil
        }.max()
        return TileStatus.of(isRunning: false, error: nil, lastSuccess: last, now: now)
    }
}

/// How a grid's buttons share its frame. Every cell is at least a touch
/// target; when the rows do not fit, the grid scrolls. Sizes are points at
/// 100% unless the caller passes its own scaled `spacing` and `minimum`
/// with a scaled frame.
public struct ButtonGridLayout: Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    public let cellWidth: Double
    public let cellHeight: Double
    public let scrolls: Bool

    public static let spacing: Double = 8

    /// `columns` is the view's own choice; without one, the count that
    /// gives the largest cells on their smaller side.
    public static func plan(
        count: Int, width: Double, height: Double, columns: Int? = nil, spacing: Double = ButtonGridLayout.spacing,
        minimum: Double = ControlTileLayout.touchTarget
    ) -> ButtonGridLayout {
        let count = Swift.max(1, count)
        let widest = Swift.max(1, Int(((width + spacing) / (minimum + spacing)).rounded(.down)))
        func cell(_ columns: Int) -> (width: Double, height: Double, rows: Int) {
            let rows = Int((Double(count) / Double(columns)).rounded(.up))
            return (
                (width - Double(columns - 1) * spacing) / Double(columns),
                (height - Double(rows - 1) * spacing) / Double(rows), rows)
        }
        let chosen: Int
        if let columns {
            chosen = Swift.min(Swift.max(1, columns), widest, count)
        } else {
            chosen = (1...Swift.min(count, widest)).max { first, second in
                let one = cell(first)
                let two = cell(second)
                return Swift.min(one.width, one.height) < Swift.min(two.width, two.height)
            } ?? 1
        }
        let size = cell(chosen)
        let scrolls = size.height < minimum
        return ButtonGridLayout(
            columns: chosen, rows: size.rows, cellWidth: Swift.max(0, size.width),
            cellHeight: scrolls ? minimum : size.height, scrolls: scrolls)
    }
}

/// What a launcher tile opens. It runs no command, so it never asks for
/// approval: it only opens what the person could open by hand.
public enum LauncherTarget: Hashable, Sendable {
    case url(URL)
    /// A session of a workspace, or with no workspace a session on this Mac.
    case session(workspace: String?, name: String)
    case workspace(String)

    /// The reader's rules: one thing to open, and a web address only.
    static func read(url: String?, workspace: String?, session: String?) throws -> LauncherTarget {
        for (key, value) in [("url", url), ("workspace", workspace), ("session", session)] {
            if let value, value.contains(WidgetSourceReader.templatePattern) {
                throw WidgetSpecProblem([key], "view.\(key) cannot hold a template: it names one thing to open")
            }
        }
        if let url {
            guard workspace == nil, session == nil else {
                throw WidgetSpecProblem(["url"], "view.url opens a web page, so the launcher takes no workspace or session beside it")
            }
            guard let address = URL(string: url), PreviewURLPolicy.isWeb(address), address.host?.isEmpty == false else {
                throw WidgetSpecProblem(["url"], "view.url \"\(url)\" starts with http:// or https://")
            }
            return .url(address)
        }
        if let session { return .session(workspace: workspace, name: session) }
        if let workspace { return .workspace(workspace) }
        throw WidgetSpecProblem(
            [], "a launcher view needs something to open: view.url, view.workspace, or view.session (with view.workspace, or alone for a session on this Mac)")
    }

    public var defaultIcon: String {
        switch self {
        case .url: return "safari"
        case .session: return "terminal"
        case .workspace: return "square.grid.2x2"
        }
    }

    /// The line under the label: where the press leads.
    public var caption: String {
        switch self {
        case let .url(url): return url.host ?? url.absoluteString
        case let .session(workspace?, name): return "\(name) in \(workspace)"
        case let .session(nil, name): return "\(name) on this Mac"
        case let .workspace(name): return "Workspace \(name)"
        }
    }
}
