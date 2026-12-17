import CoreGraphics
import Foundation

/// Who answers a mouse gesture in a terminal pane. The pane owns selection: a
/// drag selects text here even when the program asked for the mouse, because
/// tmux asks for it in every remote session and then draws a selection of its
/// own, in another colour, that never reaches the Mac's clipboard the same way.
/// Local, ssh and mosh panes therefore select, copy and clear alike.
public enum TerminalPointer {
    public enum Gesture: Equatable, Sendable {
        case press
        case drag
        case release(dragged: Bool, clickCount: Int, command: Bool)
        case wheel
    }

    public enum Route: Equatable, Sendable {
        /// The terminal's own selection: start, extend, clear, word, line.
        case selection
        /// The terminal's own selection, then the same click for a program
        /// that reads the mouse (a tmux pane or window, a cursor in an editor).
        case selectionThenProgram
        /// The terminal's rule: the program when it reads the mouse, which is
        /// how tmux scrolls its history, the scrollback otherwise.
        case terminalDefault
    }

    public static func route(_ gesture: Gesture) -> Route {
        switch gesture {
        case .press, .drag:
            return .selection
        case let .release(dragged, clickCount, command):
            return !dragged && clickCount == 1 && !command ? .selectionThenProgram : .selection
        case .wheel:
            return .terminalDefault
        }
    }

    /// How far the pointer travels before a press becomes a drag. Below it a
    /// hand that shakes on a click would select one letter and replace the
    /// clipboard with it.
    public static let dragThreshold: CGFloat = 3

    public static func isDrag(from start: CGPoint, to end: CGPoint) -> Bool {
        max(abs(end.x - start.x), abs(end.y - start.y)) >= dragThreshold
    }

    /// A drag, a double-click (word) and a triple-click (line) put their text
    /// on the clipboard when the setting is on; a plain click only clears.
    public static func copiesOnRelease(enabled: Bool, dragged: Bool, clickCount: Int, hasSelection: Bool) -> Bool {
        enabled && hasSelection && (dragged || clickCount >= 2)
    }

    /// Whether a release over a link opens it. The terminal finds the link on
    /// every click, so this is the only thing that decides: the modifiers of
    /// the release itself, never a key state read later or a highlight the
    /// pointer left behind. Both ⌘ and ⌥ answer, because a Mac terminal uses ⌘
    /// and this app used to ask for ⌥. ⇧ with one of them copies the link
    /// rather than opening it, which is the caller's own rule, so it still
    /// answers; ⌃ opens the context menu and never does.
    public static func opensLink(
        command: Bool, option: Bool, control: Bool, shift: Bool, dragged: Bool, clickCount: Int
    ) -> Bool {
        guard !dragged, clickCount == 1, !control else { return false }
        return command || option
    }
}

/// A clipboard write a program sent through OSC 52 (tmux's copy mode, an
/// editor's yank). It is taken only from the pane that has the keyboard, so a
/// session in the background cannot replace what you copied.
public enum TerminalClipboard {
    /// Far above any selection a person makes, well below what would stall the
    /// pasteboard.
    public static let maxWriteBytes = 1 << 20

    public static func text(fromWrite content: Data, paneIsFocused: Bool) -> String? {
        guard paneIsFocused, !content.isEmpty, content.count <= maxWriteBytes else { return nil }
        return String(data: content, encoding: .utf8)
    }
}

/// Delete or Forward Delete while text is selected on the cursor's own line
/// erases that text, as it would in a text field. A terminal has no such edit,
/// so the pane types what a person would: arrows to the selection's end, then
/// one Backspace per character. Offsets are characters, not cells, because an
/// arrow and a Backspace move over a wide character once.
public enum TerminalSelectionErase {
    /// `selection` is the selected range on the cursor's row (either order,
    /// end exclusive), `cursor` where the cursor sits and `lineEnd` the end of
    /// the text on that row. A selection that runs past the text stops at it:
    /// the arrows cannot go further, and the extra Backspaces would eat what
    /// sits before the selection.
    public static func bytes(
        selection: (start: Int, end: Int), cursor: Int, lineEnd: Int, applicationCursor: Bool
    ) -> [UInt8]? {
        let lower = max(0, min(selection.start, selection.end))
        let upper = min(max(selection.start, selection.end), max(cursor, lineEnd))
        guard upper > lower else { return nil }
        let right = Array((applicationCursor ? "\u{1b}OC" : "\u{1b}[C").utf8)
        let left = Array((applicationCursor ? "\u{1b}OD" : "\u{1b}[D").utf8)
        let move = upper - cursor
        var out: [UInt8] = []
        for _ in 0..<abs(move) { out += move > 0 ? right : left }
        out += Array(repeating: 0x7F, count: upper - lower)
        return out
    }
}
