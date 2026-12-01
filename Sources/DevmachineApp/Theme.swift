import SwiftUI
import AppKit
import Observation
import DevmachineCore

/// The theme being drawn. Every `Color.dm*` token and `DMRadius` value reads
/// it, so nothing in a view holds a colour of its own.
///
/// A SwiftUI body that reads a token is redrawn when the theme changes: the
/// read goes through an `ObservationRegistrar`. AppKit code (terminals,
/// bitmaps) listens to `ThemeRuntime.didChange` instead.
final class ThemeRuntime: Observable, @unchecked Sendable {
    static let shared = ThemeRuntime()

    /// Posted on the main thread after the theme changed.
    static let didChange = Notification.Name("ThemeRuntime.didChange")

    private struct Palette {
        let theme: DMTheme
        let colors: [ThemeColorToken: Color]

        init(_ theme: DMTheme) {
            self.theme = theme
            var colors: [ThemeColorToken: Color] = [:]
            for token in ThemeColorToken.allCases { colors[token] = Color(theme.color(token)) }
            self.colors = colors
        }
    }

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var palette: Palette
    private var changes = 0

    init(theme: DMTheme = BuiltInThemes.fallback) {
        palette = Palette(theme)
    }

    private var tracked: Palette {
        registrar.access(self, keyPath: \.current)
        lock.lock()
        defer { lock.unlock() }
        return palette
    }

    var current: DMTheme { tracked.theme }

    /// Goes up each time the theme changes. `DMMetrics` carries it, so every
    /// view that reads `\.dmMetrics` is drawn again with the new colours,
    /// whether or not its body read a token where Observation could see it
    /// (a `Canvas` closure, a lazily built row).
    var revision: Int {
        registrar.access(self, keyPath: \.current)
        lock.lock()
        defer { lock.unlock() }
        return changes
    }

    func apply(_ theme: DMTheme) {
        lock.lock()
        let same = palette.theme == theme
        lock.unlock()
        guard !same else { return }
        registrar.withMutation(of: self, keyPath: \.current) {
            lock.lock()
            palette = Palette(theme)
            changes += 1
            lock.unlock()
        }
        if Thread.isMainThread {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        } else {
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.didChange, object: self) }
        }
    }

    func color(_ token: ThemeColorToken) -> Color {
        tracked.colors[token] ?? .clear
    }

    func radius(_ token: ThemeRadiusToken) -> CGFloat {
        CGFloat(tracked.theme.radius(token))
    }

    var colorScheme: ColorScheme { current.appearance == .light ? .light : .dark }

    var isLight: Bool { current.appearance == .light }
}

extension Color {
    init(_ color: ThemeColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    /// One colour of the theme being drawn.
    static func dm(_ token: ThemeColorToken) -> Color { ThemeRuntime.shared.color(token) }

    // Surfaces, from the back to the front.
    static var dmContentBg: Color { dm(.content) }      // center (required)
    static var dmSidebarBg: Color { dm(.sidebar) }      // the sidebars
    /// A raised, opaque card: a composer, a focus card, a chat bubble.
    static var dmRaised: Color { dm(.surface) }
    /// A recessed area: a code block, a well.
    static var dmInset: Color { dm(.inset) }
    /// The tint `dmGlass` lays over the frosted material.
    static var dmGlassTint: Color { dm(.glass) }

    // Text.
    /// The strongest text, and the base of every translucent overlay: write
    /// `Color.dmInk.opacity(0.6)` where a view used `Color.white.opacity(0.6)`.
    static var dmInk: Color { dm(.ink) }
    static var dmRowText: Color { dm(.text) }
    static var dmMuted: Color { dm(.muted) }

    // Tints laid over a surface.
    static var dmSelection: Color { dm(.selection) }
    static var dmHover: Color { dm(.hover) }
    static var dmDivider: Color { dm(.divider) }
    static var dmStripe: Color { dm(.stripe) }
    static var dmBand: Color { dm(.band) }
    static var dmActive: Color { dm(.active) }
    static var dmStroke: Color { dm(.stroke) }
    static var dmSkeleton: Color { dm(.skeleton) }
    /// Shadows and scrims: write `Color.dmShade.opacity(0.4)` where a view
    /// used `Color.black.opacity(0.4)`.
    static var dmShade: Color { dm(.shade) }

    // Accent.
    static var dmAccent: Color { dm(.accent) }
    static var dmOnAccent: Color { dm(.onAccent) }
    static var dmLink: Color { dm(.link) }

    // Status.
    static var dmSuccess: Color { dm(.success) }
    static var dmWarning: Color { dm(.warning) }
    static var dmDanger: Color { dm(.danger) }
    static var dmCaution: Color { dm(.caution) }
    static var dmInfo: Color { dm(.info) }
    static var dmSpecial: Color { dm(.special) }
    static var dmCode: Color { dm(.code) }
    static var dmDangerFill: Color { dm(.dangerFill) }
    static var dmOnDanger: Color { dm(.onDanger) }

    // The wallpaper behind Home.
    static var dmWallpaperDim: Color { dm(.wallpaperDim) }
    /// Text drawn straight on the wallpaper, with no card under it.
    static var dmOnWallpaper: Color { dm(.onWallpaper) }
    static var dmWallpaperTop: Color { dm(.wallpaperTop) }
    static var dmWallpaperBottom: Color { dm(.wallpaperBottom) }

    /// Text that reads on a fill of `token`: the theme's ink or its content
    /// colour, whichever stands out more. For a label on a status colour or
    /// on the island's shade, where no fixed token is right in every theme.
    static func dmText(on token: ThemeColorToken) -> Color {
        let theme = ThemeRuntime.shared.current
        let fill = theme.color(token).composited(over: theme.color(.content))
        let ink = theme.color(.ink), paper = theme.color(.content)
        return Color(ink.contrast(on: fill) >= paper.contrast(on: fill) ? ink : paper)
    }

    static var dmContentBgHex: UInt32 { ThemeRuntime.shared.current.color(.content).rgbHex }
    static var dmSidebarBgHex: UInt32 { ThemeRuntime.shared.current.color(.sidebar).rgbHex }
}

extension ThemeColor {
    /// `0xRRGGBB`, the alpha left out.
    var rgbHex: UInt32 {
        func byte(_ value: Double) -> UInt32 { UInt32((value * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

extension NSColor {
    /// One colour of the theme being drawn, for AppKit drawing.
    static func dm(_ token: ThemeColorToken) -> NSColor { ThemeRuntime.shared.current.color(token).nsColor }
}

extension View {
    /// Draws the system's own controls and materials the way the theme
    /// needs them, dark or light. Every root (window, panel, sheet content
    /// rendered on its own) takes it in place of a fixed colour scheme.
    func dmThemed() -> some View { modifier(DMThemedRoot()) }
}

private struct DMThemedRoot: ViewModifier {
    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, ThemeRuntime.shared.colorScheme)
            .tint(Color.dmAccent)
    }
}
