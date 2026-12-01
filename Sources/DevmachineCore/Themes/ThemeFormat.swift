import Foundation

/// The theme file format this app reads, the same one `devmachine themes`
/// validates. The lists here are checked against the CLI's contract
/// (`Tests/DevmachineCoreTests/Fixtures/theme-contract-1.json`).
public enum ThemeFormat {
    public static let version = 1
    /// The package name the app's own themes are listed under.
    public static let builtInPackage = "app"
    public static let defaultThemeID = "app/obsidian"
    public static let namePattern = "^[a-z][a-z0-9-]*$"
    public static let radiusRange = 0.0...40.0
    public static let titleLimit = 40
    public static let ansiCount = 16
    public static let topLevelKeys: Set<String> = [
        "format", "name", "title", "summary", "appearance", "colors", "radii", "terminal", "syntax"
    ]
    public static let terminalColorKeys = ["foreground", "background", "cursor", "selection"]
}

/// Whether a theme is drawn on dark or on light surfaces: it decides how
/// the system's own controls and frosted materials are drawn.
public enum ThemeAppearance: String, CaseIterable, Sendable {
    case dark, light
}

/// Every colour a theme names. The raw value is the key in the file.
public enum ThemeColorToken: String, CaseIterable, Sendable {
    case content, sidebar, surface, inset, glass
    case ink, text, muted
    case hover, selection, active, stripe, band, skeleton, divider, stroke, shade
    case accent
    case onAccent = "on_accent"
    case link
    case success, warning, danger, caution, info, special, code
    case dangerFill = "danger_fill"
    case onDanger = "on_danger"
    case wallpaperDim = "wallpaper_dim"
    case onWallpaper = "on_wallpaper"
    case wallpaperTop = "wallpaper_top"
    case wallpaperBottom = "wallpaper_bottom"

    /// A surface other colours are measured against cannot be see-through.
    public var mustBeOpaque: Bool {
        switch self {
        case .content, .sidebar, .surface, .inset, .accent, .dangerFill, .wallpaperTop, .wallpaperBottom: true
        default: false
        }
    }
}

/// Every corner radius a theme may set, in points at 100% text size.
public enum ThemeRadiusToken: String, CaseIterable, Sendable {
    case terminal
    case keyCap = "key_cap"
    case row, control, tile, pill, toast, panel, card, bubble

    /// The radius a theme gets when it leaves this one out.
    public var defaultValue: Double {
        switch self {
        case .terminal: 4
        case .keyCap: 5
        case .row: 6
        case .control: 7
        case .tile: 8
        case .pill: 10
        case .toast: 12
        case .panel: 14
        case .card: 16
        case .bubble: 20
        }
    }
}

/// The colours of highlighted code.
public enum ThemeSyntaxToken: String, CaseIterable, Sendable {
    case text, comment, keyword, string, number, type, function, variable, constant
}
