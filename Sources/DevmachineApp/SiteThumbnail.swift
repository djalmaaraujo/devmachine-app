import SwiftUI
import WebKit
import DevmachineCore

/// A published site drawn small, as it looks right now: the page itself in
/// a web view scaled down under a browser's top bar. It is a picture, so it
/// takes no click, plays nothing on its own and follows only web addresses.
struct SiteThumbnail: View {
    let url: URL
    let host: String
    @Environment(\.dmMetrics) private var m

    /// How many sites of one list get a live page. Each one is a real page
    /// load with its scripts, so a long list keeps the rest as plain rows.
    static let limit = 4

    /// The width the page is laid out at before it is scaled down, in the
    /// page's own pixels: a desktop layout, not a phone's.
    private static let pageWidth: CGFloat = 1280

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous)
        VStack(spacing: 0) {
            bar
            GeometryReader { proxy in
                let scale = max(proxy.size.width, 1) / Self.pageWidth
                SiteThumbnailPage(source: SiteThumbnailSource.current(for: url))
                    .frame(width: Self.pageWidth, height: proxy.size.height / scale)
                    .scaleEffect(scale, anchor: .topLeading)
                    .allowsHitTesting(false)
            }
            .background(Color.dmInset)
            .clipped()
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1).allowsHitTesting(false) }
        .contentShape(shape)
        .accessibilityElement()
        .accessibilityLabel("Preview of \(host)")
        .accessibilityAddTraits(.isButton)
    }

    private var bar: some View {
        HStack(spacing: m.space.xs) {
            ForEach(0..<3, id: \.self) { _ in
                Circle().fill(Color.dmInk.opacity(0.18)).frame(width: m.pt(6), height: m.pt(6))
            }
            Text(verbatim: host)
                .font(.dm(9.5))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, m.space.sm)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, m.space.md)
        .frame(height: m.pt(22))
        .background(Color.dmBand)
    }
}

/// What a thumbnail loads. The demo draws its own page and a test draws
/// none, so neither ever reaches the network.
enum SiteThumbnailSource: Equatable {
    case site(URL)
    case page(html: String, baseURL: URL)
    case nothing

    static func current(for url: URL) -> SiteThumbnailSource {
        of(url, demo: DemoMode.isActive, underTest: NSClassFromString("XCTestCase") != nil)
    }

    static func of(_ url: URL, demo: Bool, underTest: Bool) -> SiteThumbnailSource {
        if demo { return .page(html: DemoData.previewPage, baseURL: DemoData.previewBaseURL) }
        guard !underTest, PreviewURLPolicy.isWeb(url) else { return .nothing }
        return .site(url)
    }
}

private struct SiteThumbnailPage: NSViewRepresentable {
    let source: SiteThumbnailSource

    /// Kept apart from the previews' own store, and never written to disk:
    /// a thumbnail neither sees nor changes a login made in a preview tab.
    @MainActor private static let dataStore = WKWebsiteDataStore.nonPersistent()

    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown: SiteThumbnailSource?

        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.targetFrame?.isMainFrame != false else {
                decisionHandler(.allow)
                return
            }
            let url = navigationAction.request.url
            let isOwnPage = url?.scheme?.lowercased() == "about"
            decisionHandler(url.map(PreviewURLPolicy.isWeb) == true || isOwnPage ? .allow : .cancel)
        }

        func webView(
            _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
        ) {
            decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.dataStore
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.customUserAgent = PreviewUserAgent.current
        view.navigationDelegate = context.coordinator
        view.setAccessibilityElement(false)
        load(source, in: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        load(source, in: view, coordinator: context.coordinator)
    }

    private func load(_ source: SiteThumbnailSource, in view: WKWebView, coordinator: Coordinator) {
        guard coordinator.shown != source else { return }
        coordinator.shown = source
        switch source {
        case let .site(url): view.load(URLRequest(url: url))
        case let .page(html, baseURL): view.loadHTMLString(html, baseURL: baseURL)
        case .nothing: break
        }
    }
}
