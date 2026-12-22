import Foundation

/// The views that are a control to press instead of an output to read.
public enum ControlViews {
    public static let button = "button"
    public static let toggle = "toggle"
    public static let buttons = "buttons"
    public static let launcher = "launcher"
    public static let slider = "slider"
    public static let select = "select"

    public static let kinds: Set<String> = [button, toggle, buttons, launcher, slider, select]

    public static func isControl(_ kind: String) -> Bool { kinds.contains(PainelViews.family(of: kind)) }

    /// The SF Symbol a tile draws when its view names none.
    public static func defaultIcon(_ kind: String) -> String {
        switch kind {
        case toggle: return "power"
        case launcher: return "arrow.up.forward.app"
        case slider: return "slider.horizontal.3"
        case select: return "list.bullet"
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
        ControlPressStatus.of(state, keys: [turnOn, turnOff], now: now)
    }
}

/// What a control that reads a state and runs commands shows in its
/// corner: the last press of any of `keys`, else the state read.
public enum ControlPressStatus {
    public static func of(_ state: SourceWidgetState, keys: [String], now: Date) -> TileStatus {
        let presses = keys.compactMap { state.actions[$0] }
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

/// A slider sets a number through a command. The range is the view's own,
/// and no value outside it, or off a step, ever reaches the command.
public enum SliderModel {
    public static let set = "set"
    /// How a shell line reads the chosen value. A command that is not a
    /// shell line gets it as its last argument instead.
    public static let valueVariable = "DM_INPUT_VALUE"

    public struct Range: Equatable, Sendable {
        public let min: Double
        public let max: Double
        public let step: Double

        public init(min: Double, max: Double, step: Double) {
            self.min = min
            self.max = max
            self.step = step
        }

        public init(_ view: WidgetView) {
            self.init(min: view.min, max: view.max ?? 100, step: view.step ?? 1)
        }

        public var isValid: Bool { min < max && step > 0 && step <= max - min }

        /// The nearest value on a step, counted from `min`, inside the range.
        /// A range whose last step falls short of `max` still reaches `max`.
        public func snapped(_ value: Double) -> Double {
            guard isValid, value.isFinite else { return min }
            let clamped = Swift.min(max, Swift.max(min, value))
            if clamped >= max { return max }
            let steps = ((clamped - min) / step).rounded()
            return Swift.min(max, Self.tidy(min + steps * step))
        }

        /// Where a value sits on the track, 0...1; a value outside the
        /// range stops at its end.
        public func fraction(of value: Double) -> Double {
            guard isValid, value.isFinite else { return 0 }
            return Swift.min(1, Swift.max(0, (value - min) / (max - min)))
        }

        public func value(atFraction fraction: Double) -> Double {
            snapped(min + Swift.min(1, Swift.max(0, fraction)) * (max - min))
        }

        public func stepped(_ value: Double, by count: Int) -> Double {
            snapped(snapped(value) + Double(count) * step)
        }

        /// Binary fractions leave dust (0.1 + 0.2): nine decimals is finer
        /// than any step a person writes.
        static func tidy(_ value: Double) -> Double {
            (value * 1e9).rounded() / 1e9
        }
    }

    /// The value the state command last gave, as a number. Text that is
    /// not a number is an error the tile shows, never a guess.
    public static func current(output: SourceOutput, view: WidgetView) throws -> Double {
        let found = try ValueExtraction.value(from: output, view: view)
        if case let .string(text) = found {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let number = Double(trimmed), number.isFinite else {
                throw ValueError(message: "\(view.value ?? "the output") is \"\(String(trimmed.prefix(40)))\", not a number")
            }
            return number
        }
        return try ValueExtraction.number(from: output, view: view)
    }

    /// The word a command is handed: the value on its step, written the
    /// shortest way (`40`, `0.5`), so it is only digits, a point and a sign.
    public static func argument(_ value: Double, view: WidgetView) -> String {
        GoFloat.json(Range(view).snapped(value))
    }

    public static func label(_ value: Double, view: WidgetView) -> String {
        NumberText.format(Range.tidy(value), format: .plain, unit: view.unit)
    }

    public static func status(_ state: SourceWidgetState, now: Date) -> TileStatus {
        ControlPressStatus.of(state, keys: [set], now: now)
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

/// How a slider's card shares its frame, in points at 100%. The track is
/// always a full touch target; the frame decides the padding around it and
/// whether the ends of the range are written under it.
public struct SliderLayout: Equatable, Sendable {
    public let padding: Double
    public let labelSize: Double
    public let valueSize: Double
    public let showsEnds: Bool

    public static let knob: Double = 24
    public static let rail: Double = 8

    public static func of(width: Double, height: Double) -> SliderLayout {
        if height < 120 {
            return SliderLayout(padding: 8, labelSize: 12, valueSize: 13, showsEnds: false)
        }
        let roomy = height >= 150 && width >= 200
        return SliderLayout(
            padding: 12, labelSize: 13, valueSize: roomy ? Swift.min(34, (height * 0.16).rounded()) : 15,
            showsEnds: height >= 132)
    }
}

/// A select is one of several named options: the state says which one is
/// the current one, and choosing another runs that option's command.
public enum SelectModel {
    /// What the state has to say for `option` to be the current one: its
    /// `value`, else its label, without case.
    public static func reads(_ option: ViewAction) -> String {
        (option.value ?? option.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The place of the option the state names, or nil when no option
    /// reads as it: a state nobody listed marks nothing, never the nearest.
    /// Numbers match as numbers, so `1` is `1.0`.
    public static func current(output: SourceOutput, view: WidgetView) throws -> Int? {
        let value = try ValueExtraction.value(from: output, view: view)
        switch value {
        case .list, .object, .null: return nil
        default: break
        }
        let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        if let exact = view.options.firstIndex(where: { reads($0) == text }) { return exact }
        guard let number = value.number ?? Double(text), number.isFinite else { return nil }
        return view.options.firstIndex { Double(reads($0)) == number }
    }

    /// One press of any option; the corner shows the last one.
    public static func status(_ state: SourceWidgetState, view: WidgetView, now: Date) -> TileStatus {
        ControlPressStatus.of(state, keys: view.options.map(\.key), now: now)
    }
}

/// How a select draws in the frame it has, in points at 100%: its options
/// side by side while every one is wide enough to touch and to read, else
/// one menu that names the current option.
public struct SelectLayout: Equatable, Sendable {
    public enum Style: Equatable, Sendable { case segments, menu }

    public let style: Style
    public let padding: Double
    public let segmentWidth: Double

    public static let spacing: Double = 4
    /// An estimate, since Core measures no text: a 12 pt letter is about
    /// 7 pt wide, and a segment keeps 8 pt each side of its words.
    static let letter: Double = 7
    static let inset: Double = 16

    public static func of(labels: [String], width: Double, height: Double) -> SelectLayout {
        let padding: Double = height < 120 ? 8 : 12
        let room = width - 2 * padding
        let count = Double(Swift.max(1, labels.count))
        let widest = labels.map { Double($0.count) * letter + inset }.max() ?? 0
        let needed = Swift.max(ControlTileLayout.touchTarget, widest)
        let each = (room - (count - 1) * spacing) / count
        return SelectLayout(style: each >= needed ? .segments : .menu, padding: padding, segmentWidth: Swift.max(0, each))
    }
}
