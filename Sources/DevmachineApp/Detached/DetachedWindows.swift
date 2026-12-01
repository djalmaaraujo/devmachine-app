import AppKit
import Combine
import DevmachineCore
import SwiftUI

/// A click or a touch in a detached window acts at once and leaves the key
/// window alone. As a plain window it took key, and the next click in the
/// main window was spent on giving key back: a session row did not open.
/// It still becomes key for a text field (a page's name, the widget editor).
final class DetachedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The windows of the places that left the main window, one per place.
/// Built by hand, as the island and Quick Chat are: they open from the model
/// and the island too, where no view can call `openWindow`.
@MainActor
final class DetachedWindows: NSObject, NSWindowDelegate {
    static let shared = DetachedWindows()
    static let minimumSize = CGSize(width: 480, height: 320)

    /// The page of a place with the main window's environment; the App sets it.
    var content: ((DetachedPlace) -> AnyView)?

    private let places: DetachedPlaces
    private var windows: [DetachedPlace: NSWindow] = [:]
    private var selections: AnyCancellable?

    init(places: DetachedPlaces = .shared) {
        self.places = places
    }

    func open(_ place: DetachedPlace) {
        places.detach(place)
        show(place)
    }

    func bringBack(_ place: DetachedPlace) {
        if let window = windows[place] {
            window.close()
        } else {
            places.attach(place)
        }
    }

    func toggle(_ place: DetachedPlace) {
        if places.isDetached(place) { bringBack(place) } else { open(place) }
    }

    func restore() {
        for place in DetachedPlace.allCases where places.isDetached(place) { show(place) }
    }

    func show(_ place: DetachedPlace) {
        if let window = windows[place] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        guard let content else { return }
        let window = DetachedPanel(
            contentRect: CGRect(origin: .zero, size: DetachedWindowPlacement.fallback),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.becomesKeyOnlyIfNeeded = true
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.title = place.title
        window.identifier = NSUserInterfaceItemIdentifier(Self.name(place))
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = Self.minimumSize
        window.collectionBehavior = [.fullScreenPrimary]
        window.backgroundColor = NSColor.dm(.content)
        window.contentView = NSHostingView(rootView: content(place))
        window.delegate = self
        let displays = NSScreen.screens.map(\.visibleFrame)
        let saved = window.setFrameUsingName(Self.name(place)) ? window.frame : nil
        window.setFrame(
            DetachedWindowPlacement.restored(saved, displays: displays)
                ?? DetachedWindowPlacement.first(displays: displays, main: Self.mainWindow?.screen?.visibleFrame),
            display: true)
        window.setFrameAutosaveName(Self.name(place))
        windows[place] = window
        window.makeKeyAndOrderFront(nil)
        followSelections()
    }

    func moveToNextDisplay(_ place: DetachedPlace) {
        guard let window = windows[place],
              let next = DetachedWindowPlacement.next(
                displays: NSScreen.screens.map(\.visibleFrame), window: window.frame)
        else { return }
        window.setFrame(next, display: true, animate: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let place = windows.first(where: { $0.value === window })?.key
        else { return }
        windows[place] = nil
        window.delegate = nil
        window.contentView = nil
        places.attach(place)
    }

    private static func name(_ place: DetachedPlace) -> String {
        "detached-\(place.rawValue)"
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "main" }
    }

    /// A session picked in one of these windows opens in the main window,
    /// so the main window comes forward to show it.
    private func followSelections() {
        guard selections == nil, let model = AppModel.shared else { return }
        selections = model.$selection.dropFirst().sink { [weak self] selection in
            guard let self, selection != nil, let clicked = NSApp.currentEvent?.window,
                  self.windows.values.contains(where: { $0 === clicked })
            else { return }
            MainWindowOpener.open()
        }
    }
}
