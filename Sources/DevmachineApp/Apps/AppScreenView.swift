import SwiftUI
import AppKit
import DevmachineCore

/// The page of an app: what its place on the rail opens, full size in the
/// centre. A board app has no page here; it is a page of Home.
struct AppScreenView: View {
    @Environment(\.dmMetrics) private var m
    @ObservedObject private var catalog = AppCatalogStore.shared
    let id: String

    var body: some View {
        if let app = catalog.app(id), let store = AppViewsStores.shared.store(for: app) {
            AppViewsScreen(store: store)
                .id(ObjectIdentifier(store))
        } else if let app = catalog.app(id), let session = AppWebViews.shared.session(for: app) {
            AppWebScreen(app: app, session: session)
                .id(session.profile)
        } else {
            DMErrorStateView(state: DMErrorState(
                title: "This app is not there any more",
                message: "`devmachine apps list` shows the apps this Mac has."))
                .padding(m.space.xxl)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct AppWebScreen: View {
    let app: AppEntry
    @ObservedObject var session: AppWebSession

    var body: some View {
        VStack(spacing: 0) {
            // A package ships a screen, not a browser: its page is drawn
            // alone unless it asks for the bar. A window the page opened
            // always has one, to be closed with.
            if app.webChrome || session.front.isPopup {
                AppWebToolbar(app: app, session: session, page: session.front)
            }
            PreviewPageBody(page: session.front)
                .id(ObjectIdentifier(session.front))
        }
        .background(Color.dmContentBg)
        .onAppear { session.loadIfNeeded() }
    }
}

/// Back, forward and reload over an app's page, the address it is on, and
/// the way back to where the app starts.
private struct AppWebToolbar: View {
    @Environment(\.dmMetrics) private var m
    let app: AppEntry
    let session: AppWebSession
    @ObservedObject var page: PreviewPage

    var body: some View {
        HStack(spacing: m.space.xs) {
            DMButton(icon: "chevron.left", label: "Back", size: .small, action: page.goBack)
                .disabled(!page.canGoBack)
            DMButton(icon: "chevron.right", label: "Forward", size: .small, action: page.goForward)
                .disabled(!page.canGoForward)
            DMButton(
                icon: page.isLoading ? "xmark" : "arrow.clockwise", label: page.isLoading ? "Stop" : "Reload",
                size: .small, action: { page.isLoading ? page.webView.stopLoading() : page.reload() })
            HStack(spacing: m.space.sm) {
                Image(systemName: isSecure ? "lock.fill" : "globe")
                    .font(.dm(10))
                    .foregroundStyle(isSecure ? Color.dmSuccess : Color.dmMuted)
                    .accessibilityLabel(isSecure ? "Secure connection" : "Not a secure connection")
                Text(verbatim: address)
                    .font(.dm(11.5, design: .monospaced))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, m.pt(10))
            .padding(.vertical, m.pt(5))
            .dmSurface(Color.dmSelection, radius: DMRadius.control, style: .continuous)
            if page.isPopup {
                DMButton("Close window", systemImage: "xmark", variant: .ghost, size: .small) { session.close(page) }
                    .dmHelp("Close the window this page opened")
            } else {
                DMButton(icon: "house", label: "Back to \(app.title)", size: .small, action: session.goHome)
                    .dmHelp("Back to where \(app.title) starts")
            }
            DMButton("Open in browser", systemImage: "safari", variant: .ghost, size: .small) {
                if let url = page.url, PreviewURLPolicy.isWeb(url) { NSWorkspace.shared.open(url) }
            }
            .disabled(page.url.map(PreviewURLPolicy.isWeb) != true)
        }
        .padding(.horizontal, m.space.md)
        .padding(.vertical, m.space.sm)
        .background(Color.dmContentBg)
    }

    private var address: String { page.url?.absoluteString ?? "" }
    private var isSecure: Bool { page.url?.scheme?.lowercased() == "https" }
}
