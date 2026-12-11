import SwiftUI
import DevmachineCore

/// One of the sidebar's three places: Workspaces, Chats, Schedule.
struct SidebarNavItem: Identifiable, Equatable {
    let mode: AppMode
    let title: String
    let systemImage: String
    let shortcut: String

    var id: AppMode { mode }
}

/// The sidebar's first block in every mode: the three places as rows, always
/// on screen, the current one lit. The same ⌘1, ⌘2 and ⌘3 the menu bar has.
enum SidebarNav {
    static let items = [
        SidebarNavItem(
            mode: .code, title: "Workspaces", systemImage: "chevron.left.forwardslash.chevron.right", shortcut: "⌘1"),
        SidebarNavItem(mode: .chats, title: "Chats", systemImage: "bubble.left.and.bubble.right", shortcut: "⌘2"),
        SidebarNavItem(mode: .schedule, title: "Schedule", systemImage: "clock", shortcut: "⌘3"),
    ]

    static let allInOneTitle = "All in one"
    static let allInOneImage = "rectangle.stack"

    @MainActor
    static func select(_ mode: AppMode, model: AppModel) {
        switch mode {
        case .code: model.appMode = .code
        case .chats: model.showChats()
        case .schedule: model.showPage(.scheduled)
        }
    }

    static func sectionTitle(_ mode: AppMode) -> String {
        switch mode {
        case .code: return "WORKSPACES"
        case .chats: return "CHATS"
        case .schedule: return "SCHEDULE"
        }
    }

    static func name(_ mode: AppMode) -> String {
        switch mode {
        case .code: return "Code"
        case .chats: return "Chats"
        case .schedule: return "Schedule"
        }
    }

    static func accessibilityValue(_ mode: AppMode, codeWaits: Bool) -> String {
        let current = "current: " + name(mode)
        return mode != .code && codeWaits ? current + ", a session in Code is waiting" : current
    }

    /// The dot by Workspaces: a session there waits for the person while
    /// they are somewhere else.
    static func showsCodeWaits(item: SidebarNavItem, mode: AppMode, codeWaits: Bool) -> Bool {
        item.mode == .code && mode != .code && codeWaits
    }
}

struct SidebarNavView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var apps = AppCatalogStore.shared
    @ObservedObject private var homeBoard = HomeBoardController.shared
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(SidebarNav.items) { item in
                row(item)
            }
            allInOneRow
            ForEach(apps.rail) { appRow($0) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Places")
        .accessibilityValue(SidebarNav.accessibilityValue(model.appMode, codeWaits: model.codeNeedsAttention))
    }

    private var showsAllInOne: Bool { model.activePage == .focus }

    /// The app whose place is on screen: with one lit, no mode's row is.
    private var shownApp: String? {
        let place = AppRail.Place.current(
            mode: model.appMode, page: model.activePage, hasSelection: model.selection != nil)
        let lit = AppPlaces.selection(
            place: place, page: model.activePage, homePage: homeBoard.current.name, apps: apps.rail)
        if case let .app(id) = lit { return id }
        return nil
    }

    private func appRow(_ app: AppEntry) -> some View {
        let selected = shownApp == app.id
        return DMRow(
            systemImage: AppPlaces.symbol(for: app),
            iconColor: selected ? Color.dmRowText : Color.dmMuted,
            iconSize: DMIconSize.navGlyph,
            title: app.title,
            selected: selected,
            trailing: nil,
            tap: { model.openApp(app) }
        )
        .contextMenu { AppContextMenu(app: app) }
        .dmHelp(app.sourceLabel.isEmpty ? app.title : "\(app.title): \(app.sourceLabel)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.openApp(app) }
    }

    private var allInOneRow: some View {
        DMRow(
            systemImage: SidebarNav.allInOneImage,
            iconColor: showsAllInOne ? Color.dmRowText : Color.dmMuted,
            iconSize: DMIconSize.navGlyph,
            title: SidebarNav.allInOneTitle,
            selected: showsAllInOne,
            trailing: nil,
            tap: { model.showPage(.focus) }
        )
        .dmHelp(SidebarNav.allInOneTitle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SidebarNav.allInOneTitle)
        .accessibilityAddTraits(showsAllInOne ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.showPage(.focus) }
    }

    private func row(_ item: SidebarNavItem) -> some View {
        let selected = model.appMode == item.mode && !showsAllInOne && shownApp == nil
        let waits = SidebarNav.showsCodeWaits(item: item, mode: model.appMode, codeWaits: model.codeNeedsAttention)
        return DMRow(
            systemImage: item.systemImage,
            iconColor: selected ? Color.dmRowText : Color.dmMuted,
            iconSize: DMIconSize.navGlyph,
            title: item.title,
            selected: selected,
            trailing: waits ? AnyView(
                Circle()
                    .fill(Color.dmInfo)
                    .frame(width: m.pt(6), height: m.pt(6))
                    .dmHelp("A session in Code is waiting for you")
            ) : nil,
            tap: { SidebarNav.select(item.mode, model: model) }
        )
        .dmHelp("\(item.title) (\(item.shortcut))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityHint("Shortcut \(item.shortcut)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { SidebarNav.select(item.mode, model: model) }
        .demoClickTarget("nav:\(item.mode.rawValue)")
    }
}

/// A section's label with its icons at the right: refresh and +, where the
/// wide "New …" button used to be.
struct SidebarSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        DMSection(
            padding: EdgeInsets(top: 4, leading: 10, bottom: 0, trailing: 10),
            label: {
                Text(verbatim: floats ? DMSectionLabel.sentence(title) : title)
                    .font(.dm(floats ? 15 : 11, weight: floats ? .bold : .semibold))
                    .kerning(floats ? 0 : 0.8)
                    .foregroundStyle(floats ? Color.dmInk : Color.dmMuted)
            },
            trailing: trailing
        )
    }
}

/// What the three sidebars put at the top: the places, then the section's
/// label with its icons, under the window buttons.
struct SidebarTopBlock<Trailing: View>: View {
    let title: String
    var bottomGap = true
    /// Off where the sidebar has a search field of its own.
    var showsGoTo = true
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(10)) {
            // Floating panels list the places on the rail instead.
            if !floats { SidebarNavView() }
            SidebarSectionHeader(title: title, trailing: trailing)
            if floats && showsGoTo {
                SidebarSearchField()
                WorkspaceFocusTags()
            }
        }
        .padding(.bottom, bottomGap ? m.pt(SidebarHeaderSpacing.blockGap) : 0)
        .modifier(SidebarHeaderTop())
    }
}

/// The field under a floating sidebar's title: a click opens the command
/// palette, which is where a session or a workspace is looked up.
struct SidebarSearchField: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        Button {
            model.showCommandPalette = true
        } label: {
            HStack(spacing: m.space.md) {
                Image(systemName: "magnifyingglass")
                    .font(.dm(11, weight: .semibold))
                    .foregroundStyle(Color.dmMuted)
                Text("Go to session or workspace")
                    .font(.dm(12.5))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(verbatim: "⌘K")
                    .font(.dm(10.5, weight: .medium))
                    .foregroundStyle(Color.dmMuted)
                    .padding(.horizontal, m.pt(5))
                    .padding(.vertical, m.pt(2))
                    .background(Color.dmSelection, in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
            }
            .padding(.leading, m.pt(9))
            .padding(.trailing, m.pt(6))
            .frame(height: m.pt(32))
            .background {
                let shape = RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous)
                shape.fill(Color.dmContentBg)
                    .overlay { shape.strokeBorder(hovering ? Color.dmStroke : Color.dmDivider, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .padding(.horizontal, m.pt(DMRowInset.outer))
        .accessibilityLabel("Go to session or workspace")
    }
}

/// The refresh icon every section header starts with.
struct SidebarRefreshButton: View {
    let action: () -> Void

    var body: some View {
        DMIconButton(systemImage: "arrow.clockwise", size: 11, hitSize: DMHitSize.header, action: action)
            .dmHelp("Refresh")
            .accessibilityLabel("Refresh")
    }
}

/// The + at a section header's right.
struct SidebarPlusButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        DMIconButton(systemImage: "plus", size: 11, hitSize: DMHitSize.header, action: action)
            .dmHelp(help)
            .accessibilityLabel(help)
    }
}
