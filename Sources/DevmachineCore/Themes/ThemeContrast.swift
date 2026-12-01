import Foundation

/// One pair of colours that must stay readable, and how readable.
public struct ThemeContrastRule: Equatable, Sendable {
    public let foreground: String
    public let background: String
    public let minimum: Double

    public init(foreground: String, background: String, minimum: Double) {
        self.foreground = foreground
        self.background = background
        self.minimum = minimum
    }
}

/// The contrast every theme must keep: WCAG AA (4.5) for text, 3 for a
/// status colour, which is drawn as a glyph or a short label.
public enum ThemeContrast {
    public static let textMinimum = 4.5
    public static let statusMinimum = 3.0
    public static let terminalForeground = "terminal.foreground"
    public static let terminalBackground = "terminal.background"

    public static let rules: [ThemeContrastRule] = {
        var rules: [ThemeContrastRule] = []
        func add(_ foreground: ThemeColorToken, on backgrounds: [ThemeColorToken], _ minimum: Double) {
            for background in backgrounds {
                rules.append(ThemeContrastRule(
                    foreground: foreground.rawValue, background: background.rawValue, minimum: minimum))
            }
        }
        add(.text, on: [.content, .sidebar, .surface, .inset], textMinimum)
        add(.ink, on: [.content, .sidebar, .surface], textMinimum)
        add(.muted, on: [.content, .sidebar, .surface], textMinimum)
        add(.link, on: [.content], textMinimum)
        add(.onAccent, on: [.accent], textMinimum)
        add(.onDanger, on: [.dangerFill], textMinimum)
        rules.append(ThemeContrastRule(
            foreground: terminalForeground, background: terminalBackground, minimum: textMinimum))
        for status in [ThemeColorToken.success, .warning, .danger, .caution, .info, .special, .code] {
            add(status, on: [.content], statusMinimum)
        }
        return rules
    }()

    /// One measured pair of a theme.
    public struct Measure: Equatable, Sendable {
        public let rule: ThemeContrastRule
        public let ratio: Double
        public var passes: Bool { ratio >= rule.minimum }
    }

    /// Every rule measured on `theme`. The terminal pair is left out of a
    /// theme with no terminal colours.
    public static func measures(
        colors: [ThemeColorToken: ThemeColor], terminal: ThemeTerminal?
    ) -> [Measure] {
        rules.compactMap { rule in
            guard let foreground = color(rule.foreground, colors: colors, terminal: terminal),
                  let background = color(rule.background, colors: colors, terminal: terminal)
            else { return nil }
            return Measure(rule: rule, ratio: foreground.contrast(on: background))
        }
    }

    public static func measures(of theme: DMTheme) -> [Measure] {
        measures(colors: theme.colors, terminal: theme.terminal)
    }

    private static func color(
        _ name: String, colors: [ThemeColorToken: ThemeColor], terminal: ThemeTerminal?
    ) -> ThemeColor? {
        switch name {
        case terminalForeground: terminal?.foreground
        case terminalBackground: terminal?.background
        default: ThemeColorToken(rawValue: name).flatMap { colors[$0] }
        }
    }
}
