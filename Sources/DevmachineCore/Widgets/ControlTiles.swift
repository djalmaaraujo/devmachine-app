import Foundation

/// The views that are a control to press instead of an output to read.
public enum ControlViews {
    public static let button = "button"

    public static let kinds: Set<String> = [button]

    public static func isControl(_ kind: String) -> Bool { kinds.contains(kind) }

    /// The SF Symbol a tile draws when its view names none.
    public static func defaultIcon(_ kind: String) -> String {
        "play.fill"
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

    public static func of(width: Double, height: Double) -> ControlTileLayout {
        let side = min(width, height)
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
