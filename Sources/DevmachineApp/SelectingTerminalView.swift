import AppKit
import SwiftTerm
import DevmachineCore

/// A terminal whose selection is its own in every session (`TerminalPointer`).
/// SwiftTerm gives every press, drag and release to a program that asked for
/// the mouse, and tmux asks for it in every remote session: a drag then became
/// tmux's own yellow selection, a click could not clear a selection made
/// before, and the copy depended on a chain of settings on the host. Here the
/// three always go to SwiftTerm's selection first, a plain click is handed to
/// the program afterwards, and the wheel keeps SwiftTerm's rule, so tmux
/// still scrolls its history.
class SelectingTerminalView: LocalProcessTerminalView {
    /// The theme's terminal selection. The default theme keeps the colour
    /// the zsh package gives tmux's copy mode too (`mode-style`).
    static var selectionColor: NSColor { TerminalColors(theme: ThemeRuntime.shared.current).selection }

    var copiesOnSelect: () -> Bool = { true }
    var pasteboard: NSPasteboard = .general
    lazy var paneIsFocused: () -> Bool = { [unowned self] in
        window?.isKeyWindow == true && window?.firstResponder === self
    }

    private var delegateGate: TerminalDelegateGate?
    private var press: NSEvent?
    private var dragged = false
    private var replayingClick = false
    private var release: NSEvent?
    private var releaseWasDragged = false
    private var openedLink = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        selectedTextBackgroundColor = Self.selectionColor
        // The one mode that answers a bare web address, which is all a program
        // prints and all a multiplexer keeps once it repaints its screen. The
        // modes that ask for a modifier answer explicit hyperlinks only, so ⌘
        // and a click opened a link while the hyperlink lasted and stopped
        // working the moment the screen was drawn again. What opens is decided
        // in `requestOpenLink`, not here.
        linkHighlightMode = .hover
        let gate = TerminalDelegateGate(view: self)
        delegateGate = gate
        terminalDelegate = gate
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    /// The terminal runs up under the see-through toolbar band, and the window
    /// server drags the window from any part of the band no view claims,
    /// before the app sees the click. AppKit has no public way to claim it;
    /// NSButton claims its bounds through this same private method.
    @objc func _opaqueRectForWindowMoveWhenInTitlebar() -> NSRect {
        bounds
    }

    override func mouseDown(with event: NSEvent) {
        press = event
        release = nil
        dragged = false
        openedLink = false
        selecting { super.mouseDown(with: event) }
    }

    /// A firm press on a trackpad reaches stage 2, and the terminal then takes
    /// the press for itself: it selects the word and marks the press handled,
    /// which drops the link the release was going to open. That is why ⌘ and a
    /// click opened a link on some clicks and did nothing on others. The pane
    /// owns selection anyway, so the stage is nothing to it.
    override func pressureChange(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        if !dragged {
            guard TerminalPointer.isDrag(from: press.locationInWindow, to: event.locationInWindow) else { return }
            dragged = true
            // SwiftTerm anchors a selection at the first drag event; this one
            // sits where the button went down, so the first letters are kept.
            if let anchor = NSEvent.mouseEvent(
                with: .leftMouseDragged, location: press.locationInWindow, modifierFlags: press.modifierFlags,
                timestamp: press.timestamp, windowNumber: press.windowNumber, context: nil,
                eventNumber: press.eventNumber, clickCount: press.clickCount, pressure: press.pressure) {
                selecting { super.mouseDragged(with: anchor) }
            }
        }
        selecting { super.mouseDragged(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        let wasDragged = dragged
        let pressed = press
        press = nil
        dragged = false
        release = event
        releaseWasDragged = wasDragged
        openedLink = false
        // The click's own modifiers last exactly as long as the click. Kept
        // past it, a link asked for by anything else would be opened by the ⌘
        // of a click made minutes ago.
        defer {
            release = nil
            releaseWasDragged = false
        }
        selecting { super.mouseUp(with: event) }
        if TerminalPointer.copiesOnRelease(
            enabled: copiesOnSelect(), dragged: wasDragged, clickCount: event.clickCount,
            hasSelection: selectionActive) {
            copySelection()
        }
        let gesture = TerminalPointer.Gesture.release(
            dragged: wasDragged, clickCount: event.clickCount, command: event.modifierFlags.contains(.command))
        if !openedLink, TerminalPointer.route(gesture) == .selectionThenProgram, let pressed {
            replayClick(press: pressed, release: event)
        }
    }

    /// ⌘C and the context menu. With nothing selected the clipboard keeps
    /// what it has; SwiftTerm's own copy would empty it.
    override func copy(_ sender: Any) {
        copySelection()
    }

    /// The terminal resolves the link on every click and asks here. Whether it
    /// opens is decided by the release's own modifiers: the terminal's highlight
    /// modes tie a click to a hover the pointer has to have left behind and to a
    /// ⌘ state it only learns while the pane holds the keyboard, and either one
    /// missing turned ⌘ and a click into nothing at all.
    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        guard !replayingClick else { return }
        let flags = linkModifiers
        guard TerminalPointer.opensLink(
            command: flags.contains(.command), option: flags.contains(.option),
            control: flags.contains(.control), shift: flags.contains(.shift),
            dragged: releaseWasDragged, clickCount: release?.clickCount ?? 1) else { return }
        openedLink = true
        openRequestedLink(link, params: params)
    }

    /// The modifiers of the click that asked for the link, so what a subclass
    /// does with it is decided by the same press the person made and not by a
    /// key state read a moment later.
    var linkModifiers: NSEvent.ModifierFlags {
        release?.modifierFlags ?? NSEvent.modifierFlags
    }

    func openRequestedLink(_ link: String, params: [String: String]) {
        super.requestOpenLink(source: self, link: link, params: params)
    }

    func writeToClipboard(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Delete with text selected on the cursor's line erases it
    /// (`TerminalSelectionErase`). A selection anywhere else (output above,
    /// more than one line, the pane scrolled back, after the cursor) answers
    /// false, and the key reaches the program unchanged.
    func eraseSelectionOnCursorLine() -> Bool {
        guard let bytes = selectionEraseBytes() else { return false }
        selectNone()
        send(bytes)
        return true
    }

    /// What Delete types for the current selection, or nil when it is not on
    /// the cursor's line. Output is parsed on another thread under the
    /// terminal's lock, so the selection, the cursor and the row are read in
    /// one hold of it; the lock is not re-entrant, so nothing in here goes
    /// through the view's own accessors.
    func selectionEraseBytes() -> [UInt8]? {
        guard let terminal = TerminalLineTrim.terminal(behind: self),
              let selection = TerminalSelectionReader.selection(behind: self) else { return nil }
        return terminal.terminalLock.withLock { () -> [UInt8]? in
            guard selection.active,
                  let yBase = TerminalSelectionReader.yBase(of: terminal.buffer),
                  terminal.buffer.yDisp == yBase,
                  selection.start.row == selection.end.row else { return nil }
            let cursor = terminal.getCursorLocation()
            let row = yBase + cursor.y
            guard selection.start.row == row, let line = terminal.bufferLine(atRow: row) else { return nil }
            let cols = min(line.count, terminal.cols)
            // The second cell of a wide character has no width of its own.
            func offset(_ cell: Int) -> Int {
                var characters = 0
                for index in 0..<max(0, min(cell, cols)) where line[index].width != 0 { characters += 1 }
                return characters
            }
            // SwiftTerm draws a selection that ends on the last column through
            // that column, so it is erased through it too.
            func end(_ col: Int) -> Int { col == terminal.cols - 1 ? terminal.cols : col }
            let (first, last) = selection.start.col <= selection.end.col
                ? (selection.start.col, end(selection.end.col))
                : (selection.end.col, end(selection.start.col))
            return TerminalSelectionErase.bytes(
                selection: (offset(first), offset(last)), cursor: offset(cursor.x),
                applicationCursor: terminal.applicationCursor)
        }
    }

    /// Lines are cut to the width first: a buffer without scrollback (the
    /// alternate screen) keeps cells past a narrower width that nothing
    /// draws, and a copy would bring them along (`TerminalLineTrim`).
    private func copySelection() {
        TerminalLineTrim.trim(self)
        guard let text = getSelection(), !text.isEmpty else { return }
        writeToClipboard(text)
    }

    private func selecting(_ body: () -> Void) {
        let reporting = allowMouseReporting
        allowMouseReporting = false
        defer { allowMouseReporting = reporting }
        body()
    }

    /// SwiftTerm sends the click to the program only when the program reads
    /// the mouse; otherwise the second pass finds nothing left to do.
    ///
    /// `.hover` makes the terminal answer a link on any click and stop there,
    /// so the replayed click would never reach the program. The mode that asks
    /// for a modifier finds no link in a plain click, which is exactly what the
    /// replay needs, so it is worn for the length of it.
    private func replayClick(press: NSEvent, release: NSEvent) {
        replayingClick = true
        let mode = linkHighlightMode
        linkHighlightMode = .hoverWithModifier
        defer {
            linkHighlightMode = mode
            replayingClick = false
        }
        super.mouseDown(with: press)
        super.mouseUp(with: release)
    }
}

/// Stands between SwiftTerm and the pane for everything the terminal asks of
/// its host. `LocalProcessTerminalView` answers the clipboard itself and does
/// not let a subclass change that: it takes any OSC 52 write, from any pane,
/// and hands the Mac's clipboard to any program that queries it. Every other
/// request goes to the pane unchanged.
@MainActor
final class TerminalDelegateGate: @preconcurrency TerminalViewDelegate {
    private unowned let view: SelectingTerminalView

    init(view: SelectingTerminalView) {
        self.view = view
    }

    func clipboardCopy(source: TerminalView, content: Data) {
        guard let text = TerminalClipboard.text(fromWrite: content, paneIsFocused: view.paneIsFocused()) else {
            return
        }
        view.writeToClipboard(text)
    }

    func clipboardRead(source: TerminalView) -> Data? {
        nil
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        TerminalLineTrim.trim(source)
        view.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func setTerminalTitle(source: TerminalView, title: String) {
        view.setTerminalTitle(source: source, title: title)
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        view.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        view.send(source: source, data: data)
    }

    func scrolled(source: TerminalView, position: Double) {
        view.scrolled(source: source, position: position)
    }

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        view.requestOpenLink(source: source, link: link, params: params)
    }

    func bell(source: TerminalView) {
        view.bell(source: source)
    }

    func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities {
        view.kittyClipboardCapabilities(source: source)
    }

    func kittyClipboardAvailableMimeTypes(source: TerminalView, location: KittyClipboardLocation) -> [String]? {
        view.kittyClipboardAvailableMimeTypes(source: source, location: location)
    }

    func kittyClipboardRead(
        source: TerminalView, location: KittyClipboardLocation, mimeType: String
    ) -> KittyClipboardReadResult? {
        view.kittyClipboardRead(source: source, location: location, mimeType: mimeType)
    }

    func kittyClipboardWrite(
        source: TerminalView, location: KittyClipboardLocation, content: KittyClipboardWriteContent
    ) -> KittyClipboardWriteResult {
        view.kittyClipboardWrite(source: source, location: location, content: content)
    }

    func kittyClipboardRequestPermission(
        source: TerminalView, request: KittyClipboardPermissionRequest
    ) -> KittyClipboardPermissionResult {
        view.kittyClipboardRequestPermission(source: source, request: request)
    }

    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {
        view.iTermContent(source: source, content: content)
    }

    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        view.rangeChanged(source: source, startY: startY, endY: endY)
    }
}

/// Where SwiftTerm keeps a view's selection and the first row of its screen.
/// The pinned revision has no public way to either, so they are read by
/// reflection like `TerminalLineTrim.terminal(behind:)`;
/// `SelectionEraseTests` fails if a SwiftTerm bump renames them.
enum TerminalSelectionReader {
    static func selection(behind view: TerminalView) -> SelectionService? {
        var mirror: Mirror? = Mirror(reflecting: view)
        while let current = mirror {
            if let selection = current.descendant("selection") as? SelectionService { return selection }
            mirror = current.superclassMirror
        }
        return nil
    }

    static func yBase(of buffer: Buffer) -> Int? {
        Mirror(reflecting: buffer).descendant("_yBase") as? Int
    }
}
