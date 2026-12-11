import Foundation
import WebKit
import DevmachineCore

/// One web app's browser: its page, and the windows that page opened, which
/// are laid over it until they close. It lives as long as the app is listed,
/// so leaving the place and coming back finds the page as it was.
@MainActor
final class AppWebSession: ObservableObject {
    let profile: UUID
    private(set) var home: URL
    let page: PreviewPage
    /// A sign-in window sits here, over the page, with `window.opener` kept.
    @Published private(set) var popups: [PreviewPage] = []
    private var loaded = false

    /// The page that has the screen: the last window opened, else the app's.
    var front: PreviewPage { popups.last ?? page }

    init(profile: UUID, home: URL, dataStore: WKWebsiteDataStore, views: PreviewWebViews) {
        self.profile = profile
        self.home = home
        page = Self.make(PreviewPage.configuration(dataStore: dataStore), views: views, isPopup: false)
        page.onOpenWindow = { [weak self] configuration in self?.openPopup(configuration, views: views) }
    }

    private static func make(
        _ configuration: WKWebViewConfiguration, views: PreviewWebViews, isPopup: Bool
    ) -> PreviewPage {
        PreviewPage(
            configuration: configuration, prompts: views.prompts, downloader: views.downloader, media: views.media,
            apps: views.apps, isPopup: isPopup)
    }

    /// Loads the app's address the first time its place is opened, and never
    /// again by itself: the page is where the person left it.
    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        show()
    }

    /// Through `show`, so the page knows its address: Reload and "Try again"
    /// then load it even when the first load never got anywhere.
    private func show() {
        page.show(.ready(home))
    }

    func goHome() {
        closePopups()
        page.go(to: home)
    }

    /// The app's address changed in its file: the page follows.
    func move(to url: URL) {
        guard url != home else { return }
        home = url
        if loaded {
            closePopups()
            show()
        }
    }

    private func openPopup(_ configuration: WKWebViewConfiguration, views: PreviewWebViews) -> WKWebView {
        let popup = Self.make(configuration, views: views, isPopup: true)
        popup.onOpenWindow = { [weak self] configuration in self?.openPopup(configuration, views: views) }
        popup.onClose = { [weak self, weak popup] in
            guard let self, let popup else { return }
            self.close(popup)
        }
        popups.append(popup)
        return popup.webView
    }

    func close(_ popup: PreviewPage) {
        popup.webView.stopLoading()
        popup.webView.removeFromSuperview()
        popups.removeAll { $0 === popup }
    }

    func closePopups() {
        for popup in popups { close(popup) }
    }

    func stop() {
        closePopups()
        page.webView.stopLoading()
        page.webView.removeFromSuperview()
    }
}

/// The web apps' browsers, one per app, each on a data store of its own that
/// is kept on disk: that is what keeps an app logged in across launches, and
/// apart from every other app. Web widgets and previews stay on a store that
/// keeps nothing.
@MainActor
final class AppWebViews {
    static let shared = AppWebViews()

    private var sessions: [String: AppWebSession] = [:]
    private let views: () -> PreviewWebViews
    private let dataStore: @MainActor (UUID) -> WKWebsiteDataStore
    private let remove: @MainActor (UUID, @escaping @MainActor (Bool) -> Void) -> Void
    private static let log = AppLogChannel(category: "apps")

    init(
        views: @escaping () -> PreviewWebViews = { PreviewWebViews.shared },
        dataStore: @escaping @MainActor (UUID) -> WKWebsiteDataStore = { WKWebsiteDataStore(forIdentifier: $0) },
        remove: @escaping @MainActor (UUID, @escaping @MainActor (Bool) -> Void) -> Void = {
            AppWebViews.removeDataStore($0, done: $1)
        }
    ) {
        self.views = views
        self.dataStore = dataStore
        self.remove = remove
    }

    /// The browser of a web app, nil for any other screen.
    func session(for app: AppEntry) -> AppWebSession? {
        guard case let .web(url, profile) = app.screen else { return nil }
        if let kept = sessions[app.id], kept.profile == profile {
            kept.move(to: url)
            return kept
        }
        sessions[app.id]?.stop()
        let session = AppWebSession(profile: profile, home: url, dataStore: dataStore(profile), views: views())
        sessions[app.id] = session
        return session
    }

    func existingSession(for id: String) -> AppWebSession? { sessions[id] }

    /// Drops the browsers of apps that are not listed any more.
    func keep(only ids: Set<String>) {
        for (id, session) in sessions where !ids.contains(id) {
            session.stop()
            sessions[id] = nil
        }
    }

    /// The app behind this profile is gone: its browser closes, then its
    /// cookies and storage are deleted. WebKit refuses while a web view
    /// still holds the store, so the browser goes first. `done` says whether
    /// the data is gone, so a refusal is tried again on a later list.
    func forget(profile: UUID, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        for (id, session) in sessions where session.profile == profile {
            session.stop()
            sessions[id] = nil
        }
        remove(profile, done)
    }

    static func removeDataStore(_ profile: UUID, done: @escaping @MainActor (Bool) -> Void) {
        // The web view lets go of its store a moment after it is released.
        let log = Self.log
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            // WebKit answers a removal on its main run loop, which exists only
            // once something made a data store: before that, the removal
            // crashes the app in WTF::RunLoop::dispatch.
            _ = WKWebsiteDataStore.nonPersistent()
            WKWebsiteDataStore.remove(forIdentifier: profile) { error in
                if let error { log.error("removing a web app's data failed: \(error.localizedDescription)") }
                let removed = error == nil
                Task { @MainActor in done(removed) }
            }
        }
    }
}
