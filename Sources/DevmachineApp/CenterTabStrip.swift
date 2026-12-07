import SwiftUI
import AppKit
import DevmachineCore

/// The strip over the terminal: one tab per session of the workspace on
/// screen opened this run, with its harness's icon, and one per file looked
/// at from one of them, then +. Another workspace's tabs wait for it; Home
/// shows none. Closing a tab (its ×, ⌘W) takes it off the strip and nothing
/// else; the session goes on running and stays in the sidebar.
struct CenterTabStrip: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.dmMetrics) private var m
    @Environment(\.collapsedSidebarButtonFrame) private var toggleFrame
    @Environment(\.titleLine) private var titleLine
    @Environment(\.floatingPanels) private var floats
    @ObservedObject private var previews = PreviewStore.shared
    @ObservedObject private var split = DocumentSplitState.shared

    /// A preview stands in the terminal's place: no session or file tab
    /// is the one on screen then.
    private var previewTakesTheCentre: Bool {
        PreviewPlacement.current(model: model, previews: previews, split: split) == .tab
    }

    /// The row with the session's name over it, in points at 100%.
    static let headedRowHeight: CGFloat = 56

    /// The tab row, in points at 100%.
    static let rowHeight: CGFloat = 34
    static let gapAfterToggle: CGFloat = 8

    /// A preview is a tab, so the strip shows while one is open even with
    /// the session tabs turned off in Settings.
    static func shows(enabled: Bool, previewTabs: Int = 0, mode: AppMode) -> Bool {
        (enabled || previewTabs > 0) && mode == .code
    }

    /// With the sidebar closed the window buttons and the sidebar toggle sit
    /// over the strip's corner, so its tabs start after the toggle and the
    /// strip grows so that its row centres on the buttons' line.
    static func leadingInset(toggle: CGRect?, gap: CGFloat) -> CGFloat {
        guard let toggle else { return 0 }
        return toggle.maxX + gap
    }

    static func stripHeight(toggle: CGRect?, titleLine: CGFloat, row: CGFloat) -> CGFloat {
        guard toggle != nil else { return row }
        return max(row, titleLine * 2)
    }

    static func rowTop(row: CGFloat, strip: CGFloat) -> CGFloat {
        max(0, (strip - row) / 2)
    }

    static func fileIcon(path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "md", "markdown": return "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "webp", "svg", "heic": return "photo"
        default: return "doc.text"
        }
    }

    private var row: CGFloat { m.pt(floats ? Self.headedRowHeight : Self.rowHeight) }
    private var strip: CGFloat { Self.stripHeight(toggle: toggleFrame, titleLine: titleLine, row: row) }

    var body: some View {
        HStack(spacing: m.space.xxs) {
            // With floating panels the strip is the session's header: what
            // is open, where it runs, then its tabs in one group.
            if floats, let item = model.selection {
                SessionHead(item: item, icon: harnessIcon(for: item))
                    .padding(.trailing, m.space.xl)
            }
            HStack(spacing: m.space.xxs) {
                ForEach(model.visibleTabs, id: \.self) { tab in
                    chip(tab)
                }
                ForEach(previews.tabs) { tab in
                    previewChip(tab)
                }
            }
            .padding(floats ? m.pt(3) : 0)
            .background {
                let shape = RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous)
                shape.fill(Color.dmBand)
                    .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1) }
                    .opacity(floats && !(model.visibleTabs.isEmpty && previews.tabs.isEmpty) ? 1 : 0)
            }
            DMIconButton(systemImage: "plus", size: 11, hitSize: DMHitSize.compact) { model.requestQuickSession() }
                .dmHelp("New session (⌘N)")
                .accessibilityLabel("New session")
                .titlebarClick { model.requestQuickSession() }
                .padding(.leading, m.space.xs)
            Spacer(minLength: 0)
            if floats, let item = model.selection {
                if case let .session(alias, name) = item {
                    SessionConnection(kind: .remote(alias: alias, session: name))
                        .padding(.trailing, m.space.md)
                }
                SessionHeadActions(item: item)
            }
        }
        .padding(.horizontal, floats ? m.space.lg : 0)
        .frame(height: row)
        .padding(.leading, Self.leadingInset(toggle: toggleFrame, gap: m.pt(Self.gapAfterToggle)))
        .padding(.top, Self.rowTop(row: row, strip: strip))
        .frame(maxWidth: .infinity, minHeight: strip, maxHeight: strip, alignment: .topLeading)
        .background(floats ? Color.dmContentBg : Color.dmSidebarBg)
        .dmThemed()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Open tabs")
    }

    @ViewBuilder
    private func chip(_ tab: CenterTab) -> some View {
        let selected = model.isSelected(tab: tab) && !previewTakesTheCentre
        // Beside the terminal a preview stays where it is; as a tab it
        // gives the centre back to the tab pressed.
        let select = {
            if !split.isSplit { previews.select(nil) }
            model.select(tab: tab)
        }
        switch tab {
        case let .session(item):
            let icon = harnessIcon(for: item)
            DocumentTabChip(
                systemImage: "apple.terminal",
                title: model.title(for: tab),
                selected: selected,
                closeHelp: "Close the tab (⌘W; the session keeps running)",
                select: select,
                close: { model.close(tab: tab) },
                image: icon?.image,
                imageIsTemplate: icon?.isTemplate ?? false,
                iconColor: Color.dmRowText.opacity(0.8))
                .demoClickTarget("tab:session:\(model.title(for: tab))")
        case let .file(_, path):
            DocumentTabChip(
                systemImage: Self.fileIcon(path: path),
                title: model.title(for: tab),
                selected: selected,
                closeHelp: "Close the file tab",
                select: select,
                close: { model.close(tab: tab) })
                .dmHelp(path)
        }
    }

    private func previewChip(_ tab: PreviewTab) -> some View {
        let shown = split.isSplit || model.selection == nil ? previews.shownTab?.id : previews.selectedTabID
        return DocumentTabChip(
            systemImage: "globe",
            title: tab.title,
            selected: shown == tab.id,
            closeHelp: "Close the preview",
            select: { previews.select(tab.id) },
            close: { previews.close(tab.id) })
            .demoClickTarget("tab:preview:\(tab.title)")
    }

    private func harnessIcon(for item: SidebarItem) -> HarnessIcon? {
        guard let id = model.harnessBadges(for: item).first?.id else { return nil }
        return HarnessIconLibrary.bundled.icon(for: id, style: settingsStore.settings?.harnessIconStyle ?? .color)
    }
}

/// The session on screen, at the head of a floating centre panel: its
/// agent on a tile, its name, and the workspace and branch it runs in.
private struct SessionHead: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m
    @ObservedObject private var transports = RemoteTransportStore.shared
    let item: SidebarItem
    let icon: HarnessIcon?

    /// The machine the session runs on, known once its pane has connected.
    private var machine: String? {
        guard case let .session(alias, name) = item else { return nil }
        return transports.panes[.remote(alias: alias, session: name)]?.machine
    }

    private var alias: String {
        switch item {
        case .localSession: return Workspace.local.alias
        case let .session(alias, _): return alias
        }
    }

    private var workspace: String {
        model.sidebarWorkspaces.first { $0.alias == alias }?.name ?? alias
    }

    private var branch: String? {
        switch item {
        case let .localSession(name, _):
            return model.localSessions.first { $0.handle == name }.flatMap { model.indicators(for: $0)?.branch }
        case let .session(alias, name):
            return model.sessions(in: alias).first { $0.name == name }?.indicators?.branch
        }
    }

    var body: some View {
        HStack(spacing: m.space.lg) {
            Group {
                if let icon {
                    Image(nsImage: icon.image)
                        .renderingMode(icon.isTemplate ? .template : .original)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else {
                    Image(systemName: "apple.terminal").resizable().scaledToFit()
                }
            }
            .foregroundStyle(Color.dmRowText)
            .frame(width: m.pt(18), height: m.pt(18))
            .frame(width: m.pt(34), height: m.pt(34))
            .background {
                let shape = RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous)
                shape.fill(Color.dmAccent.opacity(0.12))
                    .overlay { shape.strokeBorder(Color.dmAccent.opacity(0.25), lineWidth: 1) }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: m.pt(1)) {
                Text(verbatim: model.title(for: .session(item)))
                    .font(.dm(16, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                HStack(spacing: m.space.sm) {
                    Text(verbatim: workspace)
                    if let machine, !machine.isEmpty, machine != workspace {
                        Image(systemName: "chevron.right").font(.dm(8, weight: .bold)).opacity(0.6)
                        Text(verbatim: machine)
                    }
                    if let branch, !branch.isEmpty {
                        Image(systemName: "chevron.right").font(.dm(8, weight: .bold)).opacity(0.6)
                        Text(verbatim: branch)
                            .font(.dm(11.5, design: .monospaced))
                            .foregroundStyle(Color.dmRowText)
                    }
                }
                .font(.dm(12))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
            }
        }
        .layoutPriority(1)
        .accessibilityElement(children: .combine)
    }
}

/// What can be done to the session on screen, at the header's right.
private struct SessionHeadActions: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m
    let item: SidebarItem

    var body: some View {
        HStack(spacing: m.space.md) {
            if case let .session(alias, name) = item {
                DMButton("Share", systemImage: "person.2", variant: .outline, size: .small) {
                    model.requestShare(SessionRef(alias: alias, name: name))
                }
            }
            DMIconButton(systemImage: "xmark", size: 12, hitSize: DMHitSize.header) { model.askToEndSession(item) }
                .dmHelp("End session")
                .accessibilityLabel("End session")
        }
    }
}

/// How the session on screen is connected: "mosh" or "ssh" beside a dot.
/// Nothing while the pane is still connecting.
private struct SessionConnection: View {
    @ObservedObject private var store = RemoteTransportStore.shared
    @Environment(\.dmMetrics) private var m
    let kind: TerminalKind

    var body: some View {
        if let pane = store.panes[kind], let transport = pane.transport {
            let tint = transport == .mosh ? Color.dmSuccess : Color.dmMuted
            HStack(spacing: m.space.sm) {
                Circle()
                    .fill(tint)
                    .frame(width: m.pt(6), height: m.pt(6))
                    .background { Circle().fill(tint.opacity(0.2)).padding(-m.pt(3)) }
                Text(verbatim: transport.rawValue)
                    .font(.dm(11.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, m.pt(10))
            .frame(height: m.pt(26))
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: m.radius.row, style: .continuous))
            .help(Text(verbatim: pane.badgeHelp))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: pane.badgeHelp))
        }
    }
}
