import SwiftUI
import AppKit
import DevmachineCore

/// The context panel's Preview tab: what the selected session's workspace
/// can show in a browser, and a field for anything else.
struct PreviewSidebarTab: View {
    @Environment(\.dmMetrics) private var m
    let place: PreviewPlace
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var stats: StatsStore
    @ObservedObject private var targets = PreviewTargetsStore.shared
    @ObservedObject private var previews = PreviewStore.shared
    @ObservedObject private var tunnels = TunnelManager.shared
    @State private var address = ""
    @State private var hoveredEssential: String?
    @FocusState private var fieldFocused: Bool
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if floats { header }
            field
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    listBody
                    tunnelsSection
                    essentialsSection
                    hint
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            load(force: false)
            takePendingFocus()
        }
        .onChange(of: place) { _, _ in load(force: false) }
        .onChange(of: model.pendingPreviewField) { _, _ in takePendingFocus() }
    }

    private var parsed: PreviewInput? { PreviewInput.parse(address) }

    private var placeName: String {
        switch place {
        case .thisMac: return "this Mac"
        case let .workspace(name): return name
        }
    }

    /// Whose previews these are, with the one Refresh for the whole tab.
    private var header: some View {
        HStack(spacing: m.space.xs) {
            (Text(verbatim: "Previews for ").foregroundStyle(Color.dmMuted)
                + Text(verbatim: placeName).foregroundStyle(Color.dmInk).fontWeight(.semibold))
                .font(.dm(12.5))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: m.space.xs)
            DMAgeLabel(
                since: targets.refreshedAt[place.key],
                staleAfter: CachePolicy.standard.ttl(for: .ports),
                isRefreshing: targets.isRefreshing(place))
            DMIconButton(systemImage: "arrow.clockwise", size: 11, hitSize: DMHitSize.regular) { load(force: true) }
                .help("Look again")
        }
        .padding(.leading, m.pt(18))
        .padding(.trailing, m.space.lg)
        .padding(.top, m.space.md)
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: m.pt(5)) {
            HStack(spacing: m.space.sm) {
                TextField("Port or URL", text: $address)
                    .dmField()
                    .font(.dm(12, design: .monospaced))
                    .focused($fieldFocused)
                    .onSubmit { openTyped() }
                DMButton("Open", variant: .outline, size: .small) { openTyped() }
                    .disabled(parsed == nil)
            }
            if !address.isEmpty, parsed == nil {
                Text(verbatim: "Type a port like 3000, or an http(s) address.")
                    .font(.dm(10.5))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .padding(.horizontal, m.pt(14))
        .padding(.top, floats ? m.space.sm : m.pt(10))
        .padding(.bottom, m.space.xs)
    }

    @ViewBuilder
    private var listBody: some View {
        switch targets.phase(for: place) {
        case .loading, nil:
            DMStatusView(kind: .loading("Looking for sites and dev servers…"))
                .frame(minHeight: m.pt(160))
        case let .failed(message):
            DMStatusView(kind: .failed(
                title: "Couldn't list what to preview", message: message, retry: { load(force: true) }))
                .frame(minHeight: m.pt(200))
        case let .loaded(list):
            let sites = list.filter { $0.siteURL != nil }
            let ports = list.filter { $0.siteURL == nil }
            if !sites.isEmpty {
                section(
                    floats ? "PUBLISHED" : "SITES", count: sites.count,
                    tile: DMSectionTile(systemImage: "globe", tint: .dmSuccess)
                ) {
                    if floats {
                        VStack(alignment: .leading, spacing: m.space.lg) {
                            ForEach(Array(sites.enumerated()), id: \.element.id) { index, site in
                                publishedSite(site, showsPage: index < SiteThumbnail.limit)
                            }
                        }
                    } else {
                        ForEach(sites) { targetRow($0) }
                    }
                }
            }
            section(
                floats ? "LISTENING" : place == .thisMac ? "LISTENING ON THIS MAC" : "DEV SERVERS",
                count: ports.count, refreshes: true,
                tile: DMSectionTile(systemImage: "dot.radiowaves.left.and.right", tint: .dmInfo)
            ) {
                if ports.isEmpty {
                    Text(verbatim: "Nothing is listening yet. Start a dev server, or type its port above.")
                        .font(.dm(11.5))
                        .foregroundStyle(Color.dmMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, m.space.xs)
                } else if floats {
                    ForEach(ports) { port in
                        PreviewPortRow(
                            target: port, hasTunnel: hasTunnel(port),
                            open: { open(port, inverted: NSEvent.modifierFlags.contains(.option)) },
                            openInApp: { open(port, forced: .inApp) },
                            openInBrowser: { open(port, forced: .defaultBrowser) })
                    }
                } else {
                    ForEach(ports) { targetRow($0) }
                }
                if floats, case let .workspace(name) = place {
                    DMButton("Publish a port…", systemImage: "square.and.arrow.up", variant: .ghost, size: .small) {
                        model.requestPublish(workspace: name)
                    }
                    .padding(.top, m.space.xs)
                }
            }
        }
    }

    /// One published site on the card: the page as it looks now, its
    /// address, and the two places it opens in.
    private func publishedSite(_ target: PreviewTarget, showsPage: Bool) -> some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            if showsPage, let url = target.siteURL {
                SiteThumbnail(url: url, host: target.title)
                    .frame(height: m.pt(150))
                    .onTapGesture { open(target, inverted: NSEvent.modifierFlags.contains(.option)) }
            }
            HStack(spacing: m.space.sm) {
                Image(systemName: "lock.fill")
                    .font(.dm(9))
                    .foregroundStyle(Color.dmSuccess)
                    .accessibilityHidden(true)
                Text(verbatim: target.title)
                    .font(.dm(12))
                    .foregroundStyle(Color.dmLink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: m.space.xs)
                if !target.label.isEmpty { DMKindLabel(text: target.label) }
            }
            .contentShape(Rectangle())
            .onTapGesture { open(target, inverted: NSEvent.modifierFlags.contains(.option)) }
            HStack(spacing: m.space.xs) {
                DMButton("Open in a tab", systemImage: "plus.rectangle.on.rectangle", variant: .outline, size: .small) {
                    open(target, forced: .inApp)
                }
                DMButton("Browser", systemImage: "arrow.up.forward.square", variant: .ghost, size: .small) {
                    open(target, forced: .defaultBrowser)
                }
                Spacer(minLength: 0)
            }
        }
        .contextMenu {
            Button("Open in Devmachine") { open(target, forced: .inApp) }
            Button("Open in Default Browser") { open(target, forced: .defaultBrowser) }
        }
    }

    @ViewBuilder
    private var tunnelsSection: some View {
        let open = tunnels.openTunnels.filter { place == .workspace($0.key.workspace) }
        if !open.isEmpty {
            section(
                "TUNNELS", count: open.count,
                tile: DMSectionTile(systemImage: "arrow.left.arrow.right", tint: .dmSpecial)
            ) {
                ForEach(open) { tunnel in
                    HStack(spacing: m.space.md) {
                        Image(systemName: tunnel.state == .open ? "arrow.left.arrow.right" : "hourglass")
                            .font(.dm(10))
                            .foregroundStyle(tunnel.state == .open ? Color.dmSuccess : Color.dmMuted)
                            .frame(width: m.pt(14))
                        Text(verbatim: "localhost:\(tunnel.localPort) → \(tunnel.key.remotePort)")
                            .font(.dm(12, design: .monospaced))
                            .foregroundStyle(Color.dmRowText)
                            .lineLimit(1)
                        Spacer(minLength: m.space.xs)
                        DMIconButton(systemImage: "stop.circle", size: 12) { tunnels.stop(tunnel.key) }
                            .help("Close the tunnel")
                    }
                    .padding(.vertical, m.space.xs)
                }
            }
        }
    }

    @ViewBuilder
    private var essentialsSection: some View {
        let essentials = model.settings?.previewEssentials ?? PreviewEssential.defaults
        if !essentials.isEmpty {
            section(
                "ESSENTIALS", count: essentials.count,
                tile: DMSectionTile(systemImage: "bookmark", tint: .dmInfo)
            ) {
                ForEach(essentials) { essentialRow($0) }
            }
        }
    }

    private func essentialRow(_ essential: PreviewEssential) -> some View {
        HStack(spacing: m.pt(8)) {
            Text(verbatim: essential.title)
                .font(.dm(12.5, weight: .medium)).foregroundStyle(Color.dmRowText).lineLimit(1)
            Text(verbatim: essential.url.host ?? "")
                .font(.dm(11.5)).foregroundStyle(Color.dmMuted).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            DMIconButton(systemImage: "rectangle.split.2x1", size: 12, tint: nil) { open(essential, forced: .inApp) }
                .help("Open beside the terminal")
            DMIconButton(systemImage: "arrow.up.forward.square", size: 12, tint: nil) {
                open(essential, forced: .defaultBrowser)
            }
            .help("Open in the browser")
        }
        .padding(.vertical, m.pt(6))
        .padding(.horizontal, m.pt(6))
        .background(hoveredEssential == essential.id ? Color.dmHover : Color.clear,
                    in: RoundedRectangle(cornerRadius: m.pt(9), style: .continuous))
        .padding(.horizontal, -m.pt(6))
        .contentShape(Rectangle())
        .onHover { hoveredEssential = $0 ? essential.id : (hoveredEssential == essential.id ? nil : hoveredEssential) }
        .onTapGesture {
            previews.open(PreviewRequest(place: place, input: .url(essential.url)),
                          inverted: NSEvent.modifierFlags.contains(.option))
        }
        .contextMenu {
            Button("Open in Devmachine") { open(essential, forced: .inApp) }
            Button("Open in Default Browser") { open(essential, forced: .defaultBrowser) }
        }
    }

    private func open(_ essential: PreviewEssential, forced: LinkOpening) {
        let preference = model.settings?.linkOpening ?? .defaultBrowser
        previews.open(PreviewRequest(place: place, input: .url(essential.url)), inverted: preference != forced)
    }

    private var hint: some View {
        let preference = model.settings?.linkOpening ?? .defaultBrowser
        return Text(verbatim: PreviewHint.text(preference: preference, detailed: floats))
            .font(.dm(floats ? 11 : 10.5))
            .foregroundStyle(Color.dmMuted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, floats ? m.pt(18) : m.pt(14))
            .padding(.vertical, m.space.lg)
    }

    /// A titled group of rows; on its own card, with its tile, while panels
    /// float. The header then holds the tab's one Refresh, so a card has none.
    private func section<Content: View>(
        _ title: String, count: Int, refreshes: Bool = false, tile: DMSectionTile,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DMSection(
            contentSpacing: floats ? DMSpace.md : 6,
            padding: floats ? DMSectionInset.panel : EdgeInsets(top: 12, leading: 14, bottom: 8, trailing: 14),
            label: { DMSectionLabel(text: title) },
            trailing: {
                HStack(spacing: m.space.sm) {
                    if refreshes, !floats {
                        DMAgeLabel(
                            since: targets.refreshedAt[place.key],
                            staleAfter: CachePolicy.standard.ttl(for: .ports),
                            isRefreshing: targets.isRefreshing(place))
                        DMIconButton(systemImage: "arrow.clockwise", size: 10, weight: .semibold) { load(force: true) }
                            .help("Look again")
                    }
                    DMSectionValue(text: "\(count)")
                }
            },
            content: { VStack(alignment: .leading, spacing: 0) { content() } })
            .environment(\.dmSectionTile, tile)
            .dmContextCard()
    }

    private func targetRow(_ target: PreviewTarget) -> some View {
        HStack(spacing: m.space.md) {
            Image(systemName: target.siteURL == nil ? "play.display" : "globe")
                .font(.dm(11))
                .foregroundStyle(Color.dmLink)
                .frame(width: m.pt(14))
            Text(verbatim: target.title)
                .font(.dm(12, design: target.siteURL == nil ? .monospaced : .default))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(1)
                .truncationMode(.middle)
            if !target.label.isEmpty {
                Text(verbatim: target.siteURL == nil ? "· \(target.label)" : "→ \(target.label)")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: m.space.xs)
            if hasTunnel(target) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.dm(9))
                    .foregroundStyle(Color.dmSuccess)
                    .help("A tunnel to this port is open")
            }
        }
        .padding(.vertical, m.pt(5))
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onTapGesture {
            open(target, inverted: NSEvent.modifierFlags.contains(.option))
        }
        .contextMenu {
            Button("Open in Devmachine") { open(target, forced: .inApp) }
            Button("Open in Default Browser") { open(target, forced: .defaultBrowser) }
        }
    }

    private func hasTunnel(_ target: PreviewTarget) -> Bool {
        guard case let .port(port) = target.kind, case let .workspace(name) = place else { return false }
        return tunnels.tunnel(for: TunnelKey(workspace: name, remotePort: port))?.state == .open
    }

    private func request(for target: PreviewTarget) -> PreviewRequest {
        switch target.kind {
        case let .port(port):
            return PreviewRequest(place: place, input: .port(port, path: ""))
        case .site:
            return PreviewRequest(place: place, input: .url(target.siteURL!))
        }
    }

    private func open(_ target: PreviewTarget, inverted: Bool) {
        previews.open(request(for: target), inverted: inverted)
    }

    private func open(_ target: PreviewTarget, forced: LinkOpening) {
        let preference = model.settings?.linkOpening ?? .defaultBrowser
        previews.open(request(for: target), inverted: preference != forced)
    }

    private func openTyped() {
        guard let parsed else { return }
        previews.open(PreviewRequest(place: place, input: parsed),
                      inverted: NSEvent.modifierFlags.contains(.option))
        address = ""
    }

    private func load(force: Bool) {
        targets.load(place, stats: stats, force: force)
    }

    private func takePendingFocus() {
        guard model.pendingPreviewField else { return }
        model.pendingPreviewField = false
        DispatchQueue.main.async { fieldFocused = true }
    }
}

/// The line under the lists that says where a click opens.
enum PreviewHint {
    static func text(preference: LinkOpening, detailed: Bool) -> String {
        let other = preference.opposite
        guard detailed else {
            return "⌥-click opens in \(other == .inApp ? "Devmachine" : "the default browser")."
        }
        return "A click opens \(place(preference)); ⌥-click opens \(place(other)), once."
    }

    private static func place(_ opening: LinkOpening) -> String {
        opening == .inApp ? "in a tab" : "in your default browser"
    }
}

/// A listening port on the floating card: the port, what answers on it, and
/// the two places it opens in.
private struct PreviewPortRow: View {
    let target: PreviewTarget
    let hasTunnel: Bool
    let open: () -> Void
    let openInApp: () -> Void
    let openInBrowser: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    private var port: String {
        if case let .port(port) = target.kind { return ":\(port)" }
        return target.title
    }

    var body: some View {
        HStack(spacing: m.space.md) {
            Text(verbatim: port)
                .font(.dm(12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.dmInk)
                .frame(minWidth: m.pt(48), alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: target.label.isEmpty ? "dev server" : target.label)
                    .font(.dm(12))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                if hasTunnel {
                    Text(verbatim: "tunnel open")
                        .font(.dm(10.5))
                        .foregroundStyle(Color.dmSuccess)
                }
            }
            Spacer(minLength: m.space.xs)
            DMIconButton(systemImage: "plus.rectangle.on.rectangle", size: 12, hitSize: DMHitSize.strip, action: openInApp)
                .help("Open in a tab")
                .accessibilityLabel("Open in a tab")
            DMIconButton(systemImage: "arrow.up.forward.square", size: 12, hitSize: DMHitSize.strip, action: openInBrowser)
                .help("Open in the default browser")
                .accessibilityLabel("Open in the default browser")
        }
        .padding(.vertical, m.space.sm)
        .padding(.horizontal, m.space.sm)
        .background(
            hovering ? Color.dmHover : Color.clear, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
        .padding(.horizontal, -m.space.xs)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .contextMenu {
            Button("Open in Devmachine", action: openInApp)
            Button("Open in Default Browser", action: openInBrowser)
        }
    }
}
