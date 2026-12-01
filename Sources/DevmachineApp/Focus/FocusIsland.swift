import AppKit
import Combine
import SwiftUI
import DevmachineCore

final class FocusIslandWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit would push a window out of the menu bar, where the island lives.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class FocusAnswerWindow: NSPanel {
    static let escapeKey: UInt16 = 53
    var onEscape: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The answer field is first responder and keeps Escape for itself.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == Self.escapeKey {
            onEscape()
        } else {
            super.sendEvent(event)
        }
    }
}

/// The island over the menu bar: it shows while a session waits for the
/// person, on the screen in use, and a click opens the answer over that
/// screen without bringing Devmachine to the front.
@MainActor
final class FocusIslandController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = FocusIslandController()
    static let enabledKey = "focus.island"

    @Published private(set) var isEnabled: Bool

    private let store: FocusStore
    private let defaults: UserDefaults
    private var island: FocusIslandWindow?
    private var answer: FocusAnswerWindow?
    private var returnTo: NSRunningApplication?
    private var changes: AnyCancellable?
    private var selections: AnyCancellable?
    private var observers: [NSObjectProtocol] = []
    private var shownNotch: CGSize??

    init(store: FocusStore = .shared, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func start() {
        guard changes == nil else { return }
        changes = store.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.refresh() }
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        store.setWatching(isEnabled)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        store.setWatching(enabled)
        refresh()
    }

    /// The session open in the app's window, while the app is in front.
    static func viewed(sessions: [FocusSession], selection: SidebarItem?, pageIsOpen: Bool, appIsActive: Bool) -> String? {
        guard appIsActive, !pageIsOpen, let selection else { return nil }
        return sessions.first { $0.item == selection }?.id
    }

    private func followSelection() {
        guard selections == nil, let model = AppModel.shared else { return }
        selections = model.$selection.map { _ in () }.merge(with: model.$activePage.map { _ in () })
            .sink { [weak self] in DispatchQueue.main.async { self?.refresh() } }
    }

    private func refresh() {
        followSelection()
        store.setViewed(Self.viewed(
            sessions: store.sessions, selection: AppModel.shared?.selection,
            pageIsOpen: AppModel.shared?.activePage != nil,
            appIsActive: NSRunningApplication.current.isActive && answer?.isVisible != true))
        guard isEnabled, !store.cards.isEmpty, let screen = NSScreen.main ?? NSScreen.screens.first else {
            island?.orderOut(nil)
            return
        }
        let notch = Self.notch(of: screen)
        let panel = island ?? makeIsland()
        island = panel
        if shownNotch != .some(notch) {
            shownNotch = .some(notch)
            panel.contentView = Self.host(FocusIslandView(
                store: store, notch: notch,
                answer: { [weak self] in self?.showAnswer() },
                openSession: { [weak self] in self?.openFirstSession() },
                openAll: { [weak self] in self?.openAll() },
                hide: { [weak self] in self?.setEnabled(false) })
                .environment(\.dmMetrics, DMMetrics(scale: 1))
                .dmThemed())
        }
        let frame = FocusIsland.frame(screen: screen.frame, notch: notch)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    static func notch(of screen: NSScreen) -> CGSize? {
        FocusIsland.notch(
            screenWidth: screen.frame.width, topInset: screen.safeAreaInsets.top,
            left: screen.auxiliaryTopLeftArea?.width, right: screen.auxiliaryTopRightArea?.width)
    }

    /// The content of a panel whose frame is the controller's to set. With the
    /// default sizing options the content's smallest size becomes the
    /// window's, and a card with a long text grew the answer panel past the
    /// screen: the dialog was centred in that window and left the screen.
    static func host<Content: View>(_ view: Content) -> NSHostingView<Content> {
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        return hosting
    }

    private func makeIsland() -> FocusIslandWindow {
        let panel = FocusIslandWindow(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        return panel
    }

    func showAnswer() {
        guard let model = AppModel.shared, let screen = island?.screen ?? NSScreen.main else { return }
        guard let first = store.cards.first else { return refresh() }
        let front = NSWorkspace.shared.frontmostApplication
        returnTo = QuickChatPanelController.returnsFocus(toPID: front?.processIdentifier) ? front : nil
        let panel = answer ?? makeAnswer()
        answer = panel
        panel.contentView = Self.host(FocusAnswerOverlay(
            store: store, pinned: first.session.id,
            open: { [weak self] in self?.open($0) },
            openAll: { [weak self] in self?.openAll() },
            close: { [weak self] in self?.dismissAnswer() })
            .environmentObject(model)
            .environment(\.dmMetrics, DMMetrics(scale: SettingsStore.shared.effectiveUIFontScale))
            .environment(\.dmShowsHelp, false)
            .dmThemed())
        panel.setFrame(screen.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func makeAnswer() -> FocusAnswerWindow {
        let panel = FocusAnswerWindow(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered, defer: false)
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.dismissAnswer() }
        return panel
    }

    private func hideAnswer() {
        answer?.orderOut(nil)
        answer?.contentView = nil
    }

    func dismissAnswer() {
        hideAnswer()
        returnTo?.activate()
        returnTo = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        hideAnswer()
    }

    private func bringAppForward() {
        hideAnswer()
        returnTo = nil
        NSApp.activate(ignoringOtherApps: true)
        MainWindowOpener.open()
    }

    private func open(_ session: FocusSession) {
        guard let model = AppModel.shared else { return }
        bringAppForward()
        FocusPage.open(session, in: model)
    }

    private func openFirstSession() {
        if let card = store.cards.first { open(card.session) }
    }

    private func openAll() {
        if DetachedPlaces.shared.isDetached(.focus) {
            hideAnswer()
            returnTo = nil
            NSApp.activate(ignoringOtherApps: true)
            DetachedWindows.shared.show(.focus)
            return
        }
        bringAppForward()
        AppModel.shared?.activePage = .focus
    }
}

/// The dialog of the All in one page on a dimmed screen, for an answer given
/// from any app. It closes once nothing waits.
struct FocusAnswerOverlay: View {
    @ObservedObject var store: FocusStore
    /// The session the island showed when it was clicked. Its card stays up
    /// even if the queue drops it meanwhile, so the click never opens a bare
    /// dim.
    let pinned: String
    let open: (FocusSession) -> Void
    let openAll: () -> Void
    let close: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var chosenID: String?

    var body: some View {
        let cards = store.cards
        let front = cards.first { $0.id == chosenID }
            ?? (chosenID == nil ? store.card(forSession: pinned) : nil) ?? cards.first
        ZStack {
            Color.dmShade.opacity(0.55)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
            if let front {
                FocusDialog(
                    card: front, position: (cards.firstIndex(of: front) ?? 0) + 1, total: max(cards.count, 1),
                    store: store, open: open, step: { step($0, from: front, in: cards) },
                    close: openAll, closeTitle: "All in one")
                    .id(front.id)
                    .padding(m.space.xl)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: front == nil, initial: true) { _, none in if none { close() } }
    }

    private func step(_ offset: Int, from front: FocusCard, in cards: [FocusCard]) {
        guard let index = cards.firstIndex(of: front) else { return }
        chosenID = cards[(index + offset + cards.count) % cards.count].id
    }
}

struct FocusIslandView: View {
    @ObservedObject var store: FocusStore
    let notch: CGSize?
    let answer: () -> Void
    let openSession: () -> Void
    let openAll: () -> Void
    let hide: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var isHovered = false

    var body: some View {
        let cards = store.cards
        HStack(spacing: m.space.sm) {
            glyph(cards.first)
            if let notch {
                Color.clear.frame(width: notch.width - 2 * m.space.md)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: FocusIsland.title(sessions: cards.map(\.session.name)))
                        .font(.dm(12, weight: .semibold))
                        .foregroundStyle(Color.dmText(on: .shade))
                    Text(verbatim: Self.line(cards.first))
                        .font(.dm(11))
                        .foregroundStyle(Color.dmText(on: .shade).opacity(0.6))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(verbatim: "\(cards.count)")
                .font(.dm(12, weight: .bold, design: .rounded))
                .foregroundStyle(Color.dmText(on: .warning))
                .frame(minWidth: m.pt(20), minHeight: m.pt(20))
                .background(Color.dmWarning, in: Circle())
        }
        .padding(.horizontal, m.space.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.dmShade.opacity(isHovered ? 0.86 : 1), in: shape)
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .onTapGesture(perform: answer)
        .contextMenu {
            Button("Answer", action: answer)
            Button("Open session", action: openSession)
            Button("Open All in one", action: openAll)
            Divider()
            Button("Hide the island", action: hide)
        }
    }

    private var shape: UnevenRoundedRectangle {
        let bottom = notch == nil ? m.pt(19) : m.pt(12)
        let top = notch == nil ? bottom : 0
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
            topTrailingRadius: top, style: .continuous)
    }

    @ViewBuilder
    private func glyph(_ card: FocusCard?) -> some View {
        if let harness = card?.session.harnesses.sorted(by: { $0.rawValue < $1.rawValue }).first {
            ChatHarnessGlyph(harness: harness, size: 18)
        } else {
            Image(systemName: "sparkle")
                .font(.dm(14))
                .foregroundStyle(Color.dmText(on: .shade))
        }
    }

    static func line(_ card: FocusCard?) -> String {
        guard let ask = card?.ask else { return "" }
        if !ask.question.isEmpty { return ask.question }
        return ask.context.split(separator: "\n").last.map(String.init) ?? ask.kind.title
    }
}
