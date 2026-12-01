import Foundation

/// The colours of a terminal: its own four and the sixteen ANSI ones.
public struct ThemeTerminal: Equatable, Sendable {
    public let foreground: ThemeColor
    public let background: ThemeColor
    public let cursor: ThemeColor
    public let selection: ThemeColor
    public let ansi: [ThemeColor]

    public init(
        foreground: ThemeColor, background: ThemeColor, cursor: ThemeColor, selection: ThemeColor,
        ansi: [ThemeColor]
    ) {
        self.foreground = foreground
        self.background = background
        self.cursor = cursor
        self.selection = selection
        self.ansi = ansi
    }
}

/// One look of the app, read from a theme file or from the CLI's catalog.
public struct DMTheme: Equatable, Identifiable, Sendable {
    /// `<package>/<name>`; the app's own are `app/<name>`.
    public let id: String
    public let package: String
    public let name: String
    public let title: String
    public let summary: String
    public let appearance: ThemeAppearance
    public let colors: [ThemeColorToken: ThemeColor]
    /// Every radius, the ones the file left out already filled in.
    public let radii: [ThemeRadiusToken: Double]
    public let terminal: ThemeTerminal?
    public let syntax: [ThemeSyntaxToken: ThemeColor]?
    /// `release`, `local`, or `app` for a theme the app ships.
    public let origin: String
    public let trust: String
    public let path: String

    public init(
        package: String, name: String, title: String, summary: String, appearance: ThemeAppearance,
        colors: [ThemeColorToken: ThemeColor], radii: [ThemeRadiusToken: Double],
        terminal: ThemeTerminal?, syntax: [ThemeSyntaxToken: ThemeColor]?,
        origin: String = "", trust: String = "", path: String = ""
    ) {
        self.id = package + "/" + name
        self.package = package
        self.name = name
        self.title = title
        self.summary = summary
        self.appearance = appearance
        self.colors = colors
        self.radii = radii
        self.terminal = terminal
        self.syntax = syntax
        self.origin = origin
        self.trust = trust
        self.path = path
    }

    public var isBuiltIn: Bool { package == ThemeFormat.builtInPackage }

    /// A theme that passed `ThemeReader` holds every token, so the fallback
    /// is never drawn.
    public func color(_ token: ThemeColorToken) -> ThemeColor {
        colors[token] ?? ThemeColor(red: 1, green: 0, blue: 1)
    }

    public func radius(_ token: ThemeRadiusToken) -> Double {
        radii[token] ?? token.defaultValue
    }

    /// What decides the look, leaving out where the theme came from: two
    /// copies of one file compare equal here.
    public var look: ThemeLook {
        ThemeLook(
            name: name, title: title, summary: summary, appearance: appearance, colors: colors, radii: radii,
            terminal: terminal, syntax: syntax)
    }
}

public struct ThemeLook: Equatable, Sendable {
    public let name: String
    public let title: String
    public let summary: String
    public let appearance: ThemeAppearance
    public let colors: [ThemeColorToken: ThemeColor]
    public let radii: [ThemeRadiusToken: Double]
    public let terminal: ThemeTerminal?
    public let syntax: [ThemeSyntaxToken: ThemeColor]?
}
