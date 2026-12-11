import SwiftUI
import AppKit
import DevmachineCore

/// One preview tab: a small browser toolbar over the page. The address shown
/// is the page's real one, read from the web view, never the one asked for.
struct PreviewPaneView: View {
    @Environment(\.dmMetrics) private var m
    let tab: PreviewTab
    @ObservedObject private var previews = PreviewStore.shared

    var body: some View {
        switch tab.state {
        case let .connecting(message):
            VStack(spacing: 0) {
                PreviewToolbarPlaceholder(address: tab.title)
                DMStatusView(kind: .loading(message.isEmpty ? "Opening…" : message))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case let .failed(message):
            VStack(spacing: 0) {
                PreviewToolbarPlaceholder(address: tab.title)
                DMErrorStateView(
                    state: DMErrorState(title: "Couldn't open \(tab.title)", message: message),
                    retry: { previews.retry(tab.id) })
                    .padding(m.space.xxl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .ready, .page, .opened:
            PreviewLoadedView(tab: tab, page: PreviewWebViews.shared.page(for: tab.id))
        }
    }
}

private struct PreviewLoadedView: View {
    @Environment(\.dmMetrics) private var m
    let tab: PreviewTab
    @ObservedObject var page: PreviewPage

    var body: some View {
        VStack(spacing: 0) {
            PreviewToolbar(page: page, fallbackAddress: tab.title)
            PreviewPageBody(page: page)
        }
        .onAppear { page.show(tab.state) }
        .onChange(of: tab.state) { _, state in page.show(state) }
    }
}

/// A page under its toolbar: the web view, what it says when a load fails
/// or a link is refused, and ⌘F. Shared by a preview tab and an app's screen.
struct PreviewPageBody: View {
    @Environment(\.dmMetrics) private var m
    @ObservedObject var page: PreviewPage

    var body: some View {
        ZStack(alignment: .top) {
            PreviewWebViewHost(page: page)
            if let failure = page.failure {
                DMErrorStateView(
                    state: DMErrorState(title: "The page didn't load", message: failure),
                    retry: { page.reload() })
                    .padding(m.space.xxl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.dmContentBg)
            }
            if let notice = page.notice {
                DMBanner(message: notice, lineLimit: 2) {
                    DMIconButton(systemImage: "xmark", size: 10, weight: .semibold) { page.dismissNotice() }
                        .help("Dismiss")
                }
                .background(Color.dmSidebarBg)
            }
        }
        .overlay(alignment: .topTrailing) {
            if page.isFinding { PreviewFindBar(page: page) }
        }
    }
}

/// The toolbar of a tab that has no page yet: the same row, nothing to press.
private struct PreviewToolbarPlaceholder: View {
    let address: String
    @ObservedObject private var split = DocumentSplitState.shared

    var body: some View {
        PreviewToolbarRow(
            address: .constant(address), canGoBack: false, canGoForward: false, isLoading: false,
            canOpenInBrowser: false, enabled: false, isMaximized: split.isMaximized,
            onEditingChanged: { _ in }, back: {}, forward: {},
            reloadOrStop: {}, submit: {}, openInBrowser: {}, toggleMaximized: split.toggleMaximized)
    }
}

private struct PreviewToolbar: View {
    @ObservedObject var page: PreviewPage
    let fallbackAddress: String
    @ObservedObject private var split = DocumentSplitState.shared
    @State private var typed = ""
    @State private var editing = false

    private var address: String { page.url?.absoluteString ?? fallbackAddress }

    var body: some View {
        PreviewToolbarRow(
            address: Binding(get: { editing ? typed : address }, set: { typed = $0 }),
            canGoBack: page.canGoBack, canGoForward: page.canGoForward, isLoading: page.isLoading,
            canOpenInBrowser: page.url.map(PreviewURLPolicy.isWeb) == true, enabled: true,
            isMaximized: split.isMaximized,
            onEditingChanged: { isEditing in
                editing = isEditing
                if isEditing { typed = address }
            },
            back: page.goBack, forward: page.goForward,
            reloadOrStop: { page.isLoading ? page.webView.stopLoading() : page.reload() },
            submit: go,
            openInBrowser: {
                if let url = page.url, PreviewURLPolicy.isWeb(url) { NSWorkspace.shared.open(url) }
            },
            toggleMaximized: toggleMaximized)
    }

    /// As a tab the preview stands in the terminal's place, so the keyboard
    /// moves to the page.
    private func toggleMaximized() {
        split.toggleMaximized()
        if split.isMaximized { page.webView.window?.makeFirstResponder(page.webView) }
    }

    /// The address bar is this Mac's browser: `localhost` here is this Mac.
    /// A workspace port is opened from the Preview tab, which tunnels it.
    private func go() {
        guard let input = PreviewInput.parse(typed) else { return }
        switch input {
        case let .url(url): page.go(to: url)
        case let .port(port, path): page.go(to: PreviewResolution.localhost(port, path: path))
        }
    }
}

private struct PreviewToolbarRow: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @Binding var address: String
    let canGoBack: Bool
    let canGoForward: Bool
    let isLoading: Bool
    let canOpenInBrowser: Bool
    let enabled: Bool
    let isMaximized: Bool
    let onEditingChanged: (Bool) -> Void
    let back: () -> Void
    let forward: () -> Void
    let reloadOrStop: () -> Void
    let submit: () -> Void
    let openInBrowser: () -> Void
    let toggleMaximized: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: m.space.xs) {
            DMButton(icon: "chevron.left", label: "Back", size: .small, action: back)
                .disabled(!canGoBack)
            DMButton(icon: "chevron.right", label: "Forward", size: .small, action: forward)
                .disabled(!canGoForward)
            DMButton(icon: isLoading ? "xmark" : "arrow.clockwise", label: isLoading ? "Stop" : "Reload",
                     size: .small, action: reloadOrStop)
                .disabled(!enabled)
            // One stack either way, so the field keeps its place and its
            // text when the setting changes.
            HStack(spacing: m.space.sm) {
                if floats {
                    Image(systemName: isSecure ? "lock.fill" : "globe")
                        .font(.dm(10))
                        .foregroundStyle(isSecure ? Color.dmSuccess : Color.dmMuted)
                        .accessibilityLabel(isSecure ? "Secure connection" : "Not a secure connection")
                }
                TextField("Address", text: $address)
                    .textFieldStyle(.plain)
                    .font(.dm(11.5, design: .monospaced))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
            }
            .padding(.horizontal, floats ? m.pt(10) : m.space.md)
            .padding(.vertical, m.pt(5))
            .dmSurface(Color.dmSelection, radius: floats ? DMRadius.control : DMRadius.row, style: .continuous)
            .focused($focused)
            .onChange(of: focused) { _, isFocused in onEditingChanged(isFocused) }
            .onSubmit {
                submit()
                focused = false
            }
            .disabled(!enabled)
            DMButton("Open in browser", systemImage: "safari", variant: .ghost, size: .small, action: openInBrowser)
                .disabled(!canOpenInBrowser)
            DMButton(
                icon: isMaximized ? "rectangle.split.2x1" : "arrow.up.left.and.arrow.down.right",
                label: isMaximized ? "Show beside the terminal" : "Show as a tab",
                size: .small, action: toggleMaximized)
                .help(isMaximized ? "Show beside the terminal (⇧⌘↩)" : "Show as a tab, in the terminal's place (⇧⌘↩)")
        }
        .padding(.horizontal, m.space.md)
        .padding(.vertical, m.space.sm)
        .background(Color.dmContentBg)
    }

    private var isSecure: Bool { address.lowercased().hasPrefix("https://") }
}

/// ⌘F over a page: WebKit's own find, which highlights the match and
/// scrolls to it. Enter walks forward, ⇧Enter back; Esc in the field closes
/// it and hands the keyboard back to the page.
private struct PreviewFindBar: View {
    @Environment(\.dmMetrics) private var m
    @ObservedObject var page: PreviewPage
    @State private var term = ""
    @State private var missed = false
    @FocusState private var focused: Bool

    var body: some View {
        DMSearchField(
            prompt: "Find", text: $term, focus: $focused, spacing: 6,
            textColor: missed ? Color.dmDanger.opacity(0.9) : Color.dmRowText, fieldWidth: 180
        ) {
            DMIconButton(systemImage: "chevron.up", size: 10, weight: .semibold, tint: .dmRowText,
                         hitSize: DMHitSize.regular) { step(forward: false) }
                .keyboardShortcut(.return, modifiers: .shift)
                .disabled(term.isEmpty)
            DMIconButton(systemImage: "chevron.down", size: 10, weight: .semibold, tint: .dmRowText,
                         hitSize: DMHitSize.regular) { step(forward: true) }
                .disabled(term.isEmpty)
            DMIconButton(systemImage: "xmark", size: 10, weight: .semibold, hitSize: DMHitSize.regular) {
                page.endFind()
            }
            .help("Close")
        }
        .onSubmit { step(forward: true) }
        .onExitCommand { page.endFind() }
        .onChange(of: term) { _, _ in missed = false }
        .padding(.horizontal, m.space.md)
        .padding(.vertical, m.space.sm)
        .dmSurface(Color.dmSidebarBg.opacity(0.96), radius: DMRadius.tile, stroke: .dmDivider, lineWidth: 1)
        .padding(m.space.lg)
        .onAppear {
            term = page.findTerm
            focused = true
        }
    }

    private func step(forward: Bool) {
        page.find(term, forward: forward) { found in missed = !found }
    }
}
