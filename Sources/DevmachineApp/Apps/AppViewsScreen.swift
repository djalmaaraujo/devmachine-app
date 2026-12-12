import SwiftUI
import AppKit
import DevmachineCore

/// A views screen, drawn with the app's own parts: the tabs, the list or
/// the fields of the tab on screen, and the panel of the row that is open.
struct AppViewsScreen: View {
    @ObservedObject var store: AppViewsStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if store.approval.canRun {
                HStack(alignment: .top, spacing: 0) {
                    if let tab = store.currentTab {
                        AppViewTabBody(store: store, tab: tab)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if let detail = store.detail {
                        AppViewDetailPanel(store: store, open: detail)
                            .frame(width: m.pt(340))
                    }
                }
            } else {
                AppViewConsent(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.dmContentBg)
        .onAppear { store.appeared() }
        .onDisappear { store.disappeared() }
        .sheet(item: $store.form) { _ in AppViewFormSheet(store: store) }
        .sheet(item: $store.pending) { pending in AppViewConfirmSheet(store: store, pending: pending) }
        .sheet(isPresented: Binding(get: { store.shown != nil }, set: { if !$0 { store.shown = nil } })) {
            if let shown = store.shown { AppViewResultSheet(shown: shown, onClose: { store.shown = nil }) }
        }
        .onChange(of: store.notice) { _, notice in
            guard let notice, !notice.isEmpty else { return }
            model.flashToast(notice)
            store.notice = nil
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                Text(verbatim: store.app.title)
                    .font(.dm(20, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                if !store.app.machine.isEmpty {
                    DMPill(text: store.app.machine, color: Color.dmMuted)
                        .dmHelp("Its commands run on the machine \(store.app.machine)")
                        .accessibilityLabel("On the machine \(store.app.machine)")
                }
                Spacer(minLength: m.space.md)
            }
            if store.views.tabs.count > 1, store.approval.canRun {
                DMTabStrip(
                    tabs: store.views.tabs.map(\.id),
                    selection: Binding(get: { store.tab }, set: { store.select($0) }),
                    title: title(of:))
            }
        }
        .padding(EdgeInsets(top: m.pt(20), leading: m.pt(24), bottom: m.space.md, trailing: m.pt(24)))
    }

    /// A tab's title with its count, when it has one above zero.
    private func title(of id: String) -> String {
        guard let tab = store.views.tabs.first(where: { $0.id == id }) else { return id }
        let count = store.count(for: tab)
        return count > 0 ? "\(tab.title) \(count)" : tab.title
    }
}

/// The body of one tab: its bar of search, filters and the main button,
/// then the rows or the fields.
private struct AppViewTabBody: View {
    @ObservedObject var store: AppViewsStore
    let tab: AppViews.Tab
    @Environment(\.dmMetrics) private var m

    private var state: AppViewsStore.SourceState { store.state(of: tab.source) }

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            bar
            if let failure = state.failure, state.items.isEmpty {
                DMStatusView(kind: .failed(message: failure, retry: { store.refresh([tab.source]) }))
            } else if !state.loaded {
                DMStatusView(kind: .loading("Loading \(tab.title.lowercased())\u{2026}"))
            } else if tab.isList {
                list
            } else {
                ScrollView {
                    AppViewLines(lines: tab.fields ?? [], item: state.items.first ?? .object([:]), store: store)
                        .padding(.horizontal, m.pt(24))
                }
            }
        }
    }

    @ViewBuilder
    private var bar: some View {
        let hasBar = tab.search == true || !(tab.filters ?? []).isEmpty || tab.actions?.primary != nil
        if hasBar {
            HStack(spacing: m.space.md) {
                if tab.search == true {
                    DMSearchField(
                        prompt: "Search \(tab.title.lowercased())",
                        text: Binding(get: { store.search[tab.id] ?? "" }, set: { store.setSearch($0, in: tab) }),
                        fieldWidth: 220)
                        .padding(.horizontal, m.space.md)
                        .padding(.vertical, m.pt(5))
                        .dmSurface(Color.dmSelection, radius: DMRadius.control, style: .continuous)
                }
                ForEach(tab.filters ?? [], id: \.key) { filter in
                    AppViewFilterControl(filter: filter, value: Binding(
                        get: { store.filters[tab.id]?[filter.key] ?? "" },
                        set: { store.setFilter($0, for: filter.key, in: tab) }))
                }
                Spacer(minLength: m.space.md)
                if let total = store.total(of: tab) {
                    Text(verbatim: AppViewCopy.total(total, of: tab.title))
                        .font(.dm(11.5))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                        .accessibilityLabel(Text(verbatim: AppViewCopy.total(total, of: tab.title)))
                }
                if state.loading { ProgressView().controlSize(.small) }
                if let primary = tab.actions?.primary {
                    AppViewActionButton(action: primary, busy: false, prominent: true) {
                        store.perform(primary, path: AppActionPath.primary(tab: tab.id), item: .object([:]))
                    }
                }
            }
            .padding(.horizontal, m.pt(24))
        }
    }

    @ViewBuilder
    private var list: some View {
        let rows = store.rows(of: tab)
        if rows.isEmpty {
            let unfiltered = state.items.isEmpty
            DMStatusView(kind: .empty(
                systemImage: "tray",
                text: unfiltered ? [tab.empty?.title ?? "Nothing here yet", tab.empty?.detail].compactMap { $0 }.joined(separator: "\n")
                    : "Nothing matches."))
        } else {
            // One lazy stack for headings and rows alike: a stack per
            // section built every row of it at once, which with thousands
            // of rows took the window seconds to draw.
            let entries = AppViewEntry.entries(AppViewList.sections(rows, grouped: tab.group != nil))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: m.space.xs) {
                    ForEach(entries) { entry in
                        switch entry {
                        case let .heading(title):
                            DMSectionLabel(text: title.uppercased())
                                .padding(.top, m.space.md)
                        case let .row(row):
                            AppViewRowView(store: store, tab: tab, row: row)
                        }
                    }
                    if state.more {
                        HStack(spacing: m.space.sm) {
                            ProgressView().controlSize(.small)
                            Text(verbatim: "Loading more\u{2026}").font(.dm(11.5)).foregroundStyle(Color.dmMuted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, m.space.md)
                        .onAppear { store.loadMore(tab) }
                        .id(state.page)
                    }
                }
                .padding(.horizontal, m.pt(24))
                .padding(.bottom, m.pt(24))
            }
        }
    }
}

private struct AppViewRowView: View {
    @ObservedObject var store: AppViewsStore
    let tab: AppViews.Tab
    let row: AppViewRow
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    private var isOpen: Bool { store.detail?.item.value(at: "id")?.text == row.id && tab.open != nil }

    var body: some View {
        HStack(spacing: m.space.lg) {
            icon
            VStack(alignment: .leading, spacing: m.pt(2)) {
                HStack(spacing: m.space.sm) {
                    Text(verbatim: row.title)
                        .font(.dm(13, weight: .semibold))
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                    ForEach(Array(row.badges.enumerated()), id: \.offset) { _, badge in
                        DMPill(text: badge.text, color: AppViewTone.color(badge.tone))
                    }
                }
                if !row.detail.isEmpty {
                    Text(verbatim: row.detail)
                        .font(.dm(11.5))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: m.space.md)
            // The quiet control sits before the filled button, so the filled
            // buttons of every row line up on the right edge.
            if row.menu.count == 1, let only = row.menu.first {
                // One more action is not a menu: its own icon does it at once.
                Button {
                    store.perform(only.action, path: AppActionPath.row(tab: tab.id, index: only.index), item: row.item)
                } label: {
                    Image(systemName: Self.symbol(of: only.action))
                        .font(.dm(13, weight: .semibold))
                        .foregroundStyle(only.action.isDestructive ? Color.dmDanger : Color.dmMuted)
                        .frame(width: m.pt(26), height: m.pt(24))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(only.action.title)
                .accessibilityLabel("\(only.action.title), \(row.title)")
            } else if !row.menu.isEmpty {
                Menu {
                    ForEach(row.menu, id: \.index) { entry in
                        Button(entry.action.title, role: entry.action.isDestructive ? .destructive : nil) {
                            store.perform(
                                entry.action, path: AppActionPath.row(tab: tab.id, index: entry.index), item: row.item)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.dm(12, weight: .semibold))
                        .foregroundStyle(Color.dmMuted)
                        .frame(width: m.pt(26), height: m.pt(24))
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More actions for \(row.title)")
            }
            if let button = row.button {
                let path = AppActionPath.row(tab: tab.id, index: button.index)
                AppViewActionButton(action: button.action, busy: store.busy.contains(path), prominent: true) {
                    store.perform(button.action, path: path, item: row.item)
                }
            }
        }
        .padding(.horizontal, m.space.lg)
        .padding(.vertical, m.pt(10))
        .background(
            isOpen ? Color.dmSelection : hovering ? Color.dmHover : Color.dmStripe,
            in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.openRow(row, in: tab) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: ([row.title, row.detail] + row.badges.map(\.text)).filter { !$0.isEmpty }.joined(separator: ", ")))
    }

    /// The icon of a row's only other action: its own, or an exclamation mark.
    static func symbol(of action: AppViews.Action) -> String {
        if let icon = action.icon, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil { return icon }
        return "exclamationmark.circle"
    }

    @ViewBuilder
    private var icon: some View {
        if !row.icon.isEmpty, NSImage(systemSymbolName: row.icon, accessibilityDescription: nil) != nil {
            Image(systemName: row.icon)
                .font(.dm(14))
                .foregroundStyle(Color.dmRowText)
                .frame(width: m.pt(28), height: m.pt(28))
                .background(Color.dmSelection, in: RoundedRectangle(cornerRadius: m.radius.row, style: .continuous))
        } else if tab.row?.icon != nil {
            DMInitialTile(name: row.title)
        }
    }
}

/// One filter of a list: a menu, or a row of buttons when it is segmented.
private struct AppViewFilterControl: View {
    let filter: AppViews.Filter
    @Binding var value: String
    @Environment(\.dmMetrics) private var m

    private var title: String { filter.title ?? (filter.field ?? "").capitalized }

    var body: some View {
        if filter.isSegmented {
            DMTabStrip(
                tabs: [""] + filter.options.map(\.value), selection: $value,
                title: { chosen in chosen.isEmpty ? "All" : filter.options.first { $0.value == chosen }?.title ?? chosen },
                fontSize: 12, horizontalPadding: 10, verticalPadding: 3, grouped: true)
                .fixedSize()
                .accessibilityLabel(title)
        } else {
            Picker(title, selection: $value) {
                Text(verbatim: "All").tag("")
                ForEach(filter.options, id: \.value) { Text(verbatim: $0.title).tag($0.value) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .font(.dm(12))
        }
    }
}

/// A short list inside a detail panel.
private struct AppViewSublistView: View {
    let list: AppViews.Sublist
    let items: [AppJSON]?
    let failure: String?
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            Text(verbatim: list.title)
                .font(.dm(11, weight: .semibold))
                .foregroundStyle(Color.dmMuted)
            if let failure {
                Text(verbatim: failure).font(.dm(11.5)).foregroundStyle(Color.dmDanger)
            } else if let items {
                if items.isEmpty {
                    Text(verbatim: list.empty?.title ?? "None")
                        .font(.dm(12))
                        .foregroundStyle(Color.dmMuted)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let context = AppViewContext(item: item)
                    let detail = context.fill(list.row.detail ?? "")
                    HStack(spacing: m.space.sm) {
                        VStack(alignment: .leading, spacing: m.pt(1)) {
                            Text(verbatim: context.fill(list.row.title))
                                .font(.dm(12.5, weight: .medium))
                                .foregroundStyle(Color.dmInk)
                                .lineLimit(1)
                            if !detail.isEmpty {
                                Text(verbatim: detail).font(.dm(11)).foregroundStyle(Color.dmMuted).lineLimit(1)
                            }
                        }
                        Spacer(minLength: m.space.sm)
                        ForEach(Array((list.row.badges ?? []).enumerated()), id: \.offset) { _, badge in
                            let text = context.fill(badge.text)
                            if context.holds(badge.when ?? ""), !text.isEmpty {
                                DMPill(text: text, color: AppViewTone.color(badge.tones?[text] ?? "neutral"))
                            }
                        }
                    }
                    .padding(.horizontal, m.space.md)
                    .padding(.vertical, m.pt(6))
                    .background(Color.dmStripe, in: RoundedRectangle(cornerRadius: m.radius.row, style: .continuous))
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }
}

/// One line of a list as the lazy stack takes it: a heading, or a row.
enum AppViewEntry: Identifiable {
    case heading(String)
    case row(AppViewRow)

    var id: String {
        switch self {
        case let .heading(title): return "heading." + title
        case let .row(row): return "row." + row.id
        }
    }

    static func entries(_ sections: [AppViewSection]) -> [AppViewEntry] {
        sections.flatMap { section in
            (section.title.isEmpty ? [] : [AppViewEntry.heading(section.title)]) + section.rows.map(AppViewEntry.row)
        }
    }
}

enum AppViewCopy {
    /// "3,486 connectors", grouped the way this Mac writes numbers.
    static func total(_ total: Int, of title: String) -> String {
        let number = NumberFormatter.localizedString(from: NSNumber(value: total), number: .decimal)
        return "\(number) \(title.lowercased())"
    }
}

enum AppViewTone {
    static func color(_ tone: String) -> Color {
        switch tone {
        case "ok": return .dmSuccess
        case "warn": return .dmWarning
        case "bad": return .dmDanger
        case "info": return .dmInfo
        default: return .dmMuted
        }
    }
}

/// A screen's button. A primary one is filled, a destructive one is red.
struct AppViewActionButton: View {
    let action: AppViews.Action
    let busy: Bool
    /// On a row and at the top right a primary action is the filled button;
    /// anywhere else the styles are quieter.
    var prominent = false
    let perform: () -> Void

    private var hasIcon: Bool {
        action.icon.map { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? false
    }

    var body: some View {
        DMButton(
            action.title, systemImage: hasIcon ? action.icon : nil,
            variant: action.isDestructive ? .dangerOutline : action.isPrimary && prominent ? .primary : .outline,
            size: .small, isLoading: busy, action: perform)
            .disabled(busy)
    }
}

/// Labelled values of one item, each with its copy button and, for a
/// secret, hidden until it is asked for.
struct AppViewLines: View {
    let lines: [AppViews.Line]
    let item: AppJSON
    var store: AppViewsStore?
    var onCopy: ((String) -> Void)?
    @Environment(\.dmMetrics) private var m
    @State private var revealed: Set<Int> = []

    var body: some View {
        let context = AppViewContext(item: item)
        VStack(alignment: .leading, spacing: m.space.lg) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                let value = context.fill(line.value)
                if context.holds(line.when ?? ""), !value.isEmpty {
                    VStack(alignment: .leading, spacing: m.pt(3)) {
                        Text(verbatim: line.title)
                            .font(.dm(11, weight: .semibold))
                            .foregroundStyle(Color.dmMuted)
                        HStack(spacing: m.space.sm) {
                            let hidden = line.secret == true && !revealed.contains(index)
                            Text(verbatim: hidden ? String(repeating: "\u{2022}", count: min(24, max(8, value.count))) : value)
                                .font(.dm(12.5, design: line.copy == true || line.secret == true ? .monospaced : .default))
                                .foregroundStyle(Color.dmInk)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: m.space.sm)
                            if line.secret == true {
                                DMIconButton(systemImage: hidden ? "eye" : "eye.slash", size: 11) {
                                    if hidden { revealed.insert(index) } else { revealed.remove(index) }
                                }
                                .dmHelp(hidden ? "Show" : "Hide")
                                .accessibilityLabel(hidden ? "Show \(line.title)" : "Hide \(line.title)")
                            }
                            if line.copy == true {
                                DMIconButton(systemImage: "doc.on.doc", size: 11) {
                                    if let onCopy { onCopy(value) } else {
                                        AppModel.copyToClipboard(value)
                                        store?.notice = "Copied"
                                    }
                                }
                                .dmHelp("Copy")
                                .accessibilityLabel("Copy \(line.title)")
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The panel of the row that is open, beside its list.
private struct AppViewDetailPanel: View {
    @ObservedObject var store: AppViewsStore
    let open: AppViewOpenDetail
    @Environment(\.dmMetrics) private var m

    var body: some View {
        let context = AppViewContext(item: open.item)
        VStack(alignment: .leading, spacing: m.space.lg) {
            HStack(alignment: .top) {
                Text(verbatim: context.fill(open.detail.title))
                    .font(.dm(16, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                Spacer(minLength: m.space.md)
                if open.loading { ProgressView().controlSize(.small) }
                DMIconButton(systemImage: "xmark", size: 11, weight: .semibold) { store.detail = nil }
                    .dmHelp("Close")
                    .accessibilityLabel("Close")
            }
            if let failure = open.failure {
                DMBanner(message: failure, tint: Color.dmDanger, lineLimit: 3) { EmptyView() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: m.pt(18)) {
                    AppViewLines(lines: open.detail.fields ?? [], item: open.item, store: store)
                    ForEach(Array((open.detail.lists ?? []).enumerated()), id: \.offset) { index, list in
                        AppViewSublistView(list: list, items: open.lists[index], failure: open.listFailures[index])
                    }
                }
            }
            let actions = Array((open.detail.actions ?? []).enumerated()).filter { context.holds($0.element.when ?? "") }
            if !actions.isEmpty {
                FlowLayout(spacing: m.space.sm) {
                    ForEach(actions, id: \.offset) { index, action in
                        let path = AppActionPath.detail(open.name, index: index)
                        AppViewActionButton(action: action, busy: store.busy.contains(path), prominent: true) {
                            store.perform(action, path: path, item: open.item)
                        }
                    }
                }
            }
        }
        .padding(m.pt(20))
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color.dmSidebarBg)
    }
}

/// Before the first command of a screen runs: what would run, and the two
/// answers. Nothing is called until the person allows it.
private struct AppViewConsent: View {
    @ObservedObject var store: AppViewsStore
    @Environment(\.dmMetrics) private var m

    static func headline(_ app: AppEntry, denied: Bool) -> String {
        if denied { return "\(app.title) is paused: you did not allow its commands." }
        return app.package.isEmpty
            ? "\(app.title) runs these commands on this Mac. Allow them?"
            : "\(app.title) comes from a third-party package and runs these commands on \(app.machine.isEmpty ? "a machine" : app.machine). Allow them?"
    }

    var body: some View {
        let denied = { if case .denied = store.approval { return true } else { return false } }()
        VStack(alignment: .leading, spacing: m.space.lg) {
            Label {
                Text(verbatim: Self.headline(store.app, denied: denied))
            } icon: {
                Image(systemName: denied ? "pause.circle" : "hand.raised")
            }
            .font(.dm(14, weight: .semibold))
            .foregroundStyle(Color.dmInk)
            VStack(alignment: .leading, spacing: m.pt(3)) {
                ForEach(store.views.commands, id: \.self) { command in
                    Text(verbatim: command)
                        .font(.dm(12, design: .monospaced))
                        .foregroundStyle(Color.dmInk.opacity(0.9))
                        .textSelection(.enabled)
                }
            }
            .padding(m.space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.dmInset, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            Text(verbatim: "You are asked again when one of them changes.")
                .font(.dm(11.5))
                .foregroundStyle(Color.dmMuted)
            HStack(spacing: m.space.md) {
                DMButton("Allow", systemImage: "checkmark") { store.decide(.allowed) }
                if !denied { DMButton("Don't allow", variant: .outline) { store.decide(.denied) } }
            }
        }
        .padding(m.pt(24))
        .frame(maxWidth: m.pt(620), alignment: .leading)
    }
}
