import AppKit
import SwiftTerm
import DevmachineCore

/// What a terminal is painted with under a theme. A theme with no
/// `terminal` block gets the app's content and text colours and SwiftTerm's
/// own ANSI palette.
struct TerminalColors {
    let foreground: NSColor
    let background: NSColor
    let cursor: NSColor
    let selection: NSColor
    /// The sixteen ANSI colours, nil to keep SwiftTerm's.
    let ansi: [ThemeColor]?

    init(theme: DMTheme) {
        if let terminal = theme.terminal {
            foreground = terminal.foreground.nsColor
            background = terminal.background.nsColor
            cursor = terminal.cursor.nsColor
            selection = terminal.selection.nsColor
            ansi = terminal.ansi
        } else {
            foreground = theme.color(.text).nsColor
            background = theme.color(.content).nsColor
            cursor = theme.color(.ink).nsColor
            selection = theme.color(.accent).withAlpha(0.35).composited(over: theme.color(.content)).nsColor
            ansi = nil
        }
    }

    static func swiftTerm(_ color: ThemeColor) -> SwiftTerm.Color {
        func part(_ value: Double) -> UInt16 { UInt16((value * 65535).rounded()) }
        return SwiftTerm.Color(red: part(color.red), green: part(color.green), blue: part(color.blue))
    }

    /// SwiftTerm's own palette, to go back to after a theme that set one.
    static var defaultANSI: [SwiftTerm.Color] { SwiftTerm.Color.defaultInstalledColors }
}

private nonisolated(unsafe) var appliedANSIKey: UInt8 = 0

extension TerminalView {
    /// The ANSI palette last installed on this terminal, so a redraw that
    /// changes nothing does not reset the terminal's colours again.
    var appliedANSI: [ThemeColor]? {
        get { objc_getAssociatedObject(self, &appliedANSIKey) as? [ThemeColor] }
        set { objc_setAssociatedObject(self, &appliedANSIKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
