import AppKit
import Combine
import DevmachineCore
import SwiftUI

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
    /// The places whose window the person asked to close. Quitting the app
    /// closes the windows too, and that must not bring a place back: it
    /// opens in its own window again at the next launch.
    private var closedByPerson: Set<DetachedPlace> = []

    init(places: DetachedPlaces = .shared) {
        self.places = places
    }

    func open(_ place: DetachedPlace) {
        places.detach(place)
        show(place)
    }

    func bringBack(_ place: DetachedPlace) {
        if let window = windows[place] {
            closedByPerson.insert(place)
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
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: DetachedWindowPlacement.fallback),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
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
        // Read by hand, not with `setFrameUsingName`: AppKit moves the window
        // to the main display when the saved display's usable area changed,
        // which a menu bar that comes and goes does on a second display.
        let saved = DetachedWindowPlacement.saved(
            Self.defaults?.string(forKey: "NSWindow Frame \(Self.name(place))"))
        window.setFrameAutosaveName(Self.name(place))
        window.setFrame(
            DetachedWindowPlacement.restored(saved, displays: displays)
                ?? DetachedWindowPlacement.first(displays: displays, main: Self.mainWindow?.screen?.visibleFrame),
            display: true)
        windows[place] = window
        window.makeKeyAndOrderFront(nil)
        if Self.defaults?.bool(forKey: Self.fullScreenKey(place)) == true { window.toggleFullScreen(nil) }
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

    private func place(of window: Any?) -> DetachedPlace? {
        guard let window = window as? NSWindow else { return nil }
        return windows.first { $0.value === window }?.key
    }

    /// Asked only for the close button and ⌘W, never when the app quits.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let place = place(of: sender) { closedByPerson.insert(place) }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let place = place(of: window) else { return }
        windows[place] = nil
        window.delegate = nil
        window.contentView = nil
        guard Self.bringsBack(closedByPerson: closedByPerson.remove(place) != nil) else { return }
        Self.defaults?.removeObject(forKey: Self.fullScreenKey(place))
        places.attach(place)
    }

    /// A window that closes because the app quits leaves its place detached.
    nonisolated static func bringsBack(closedByPerson: Bool) -> Bool { closedByPerson }

    func windowDidEnterFullScreen(_ notification: Notification) {
        if let place = place(of: notification.object) { Self.defaults?.set(true, forKey: Self.fullScreenKey(place)) }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        if let place = place(of: notification.object) { Self.defaults?.set(false, forKey: Self.fullScreenKey(place)) }
    }

    private static var defaults: UserDefaults? {
        DemoMode.isActive || NSClassFromString("XCTestCase") != nil ? nil : .standard
    }

    private static func fullScreenKey(_ place: DetachedPlace) -> String {
        "\(name(place))-fullscreen"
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
