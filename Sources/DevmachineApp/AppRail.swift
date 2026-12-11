import SwiftUI
import DevmachineCore

/// The places of the app as a narrow column at the window's left edge, drawn
/// only with floating panels. It takes over from the places at the top of
/// each sidebar and from the sidebar's footer icons.
struct AppRail: View {
    enum Place: String, CaseIterable {
        case home, sessions, chats, schedule, focus, pullRequests, usage, network, settings

        var title: String {
            switch self {
            case .home: return "Home"
            case .sessions: return "Sessions"
            case .chats: return "Chats"
            case .schedule: return "Schedule"
            case .focus: return "All in one"
            case .pullRequests: return "PRs"
            case .usage: return "Stats"
            case .network: return "Publish"
            case .settings: return "Settings"
            }
        }

        var systemImage: String {
            switch self {
            case .home: return "house"
            case .sessions: return "chevron.left.forwardslash.chevron.right"
            case .chats: return "bubble.left.and.bubble.right"
            case .schedule: return "clock"
            case .focus: return "rectangle.stack"
            case .pullRequests: return PRStateKind.open.symbol
            case .usage: return "chart.bar"
            case .network: return "globe"
            case .settings: return "gearshape"
            }
        }

        var shortcut: String? {
            switch self {
            case .sessions: return "⌘1"
            case .chats: return "⌘2"
            case .schedule: return "⌘3"
            case .settings: return "⌘,"
            default: return nil
            }
        }

        static func top(pullRequests: Bool) -> [Place] {
            pullRequests
                ? [.home, .sessions, .chats, .schedule, .focus, .pullRequests]
                : [.home, .sessions, .chats, .schedule, .focus]
        }

        static func bottom(publishes: Bool) -> [Place] {
            publishes ? [.usage, .network, .settings] : [.usage, .settings]
        }

        /// The place the window is showing. A page wins over the mode under
        /// it, and an app's page is no built-in place at all.
        static func current(mode: AppMode, page: AppPage?, hasSelection: Bool) -> Place? {
            switch page {
            case .app: return nil
            case .focus: return .focus
            case .pullRequests: return .pullRequests
            case .stats: return .usage
            case .subdomains: return .network
            case .setup: return .settings
            case .scheduled: return .schedule
            default: break
            }
            switch mode {
            case .chats: return .chats
            case .schedule: return .schedule
            case .code: return !hasSelection && page == nil ? .home : .sessions
            }
        }
    }

    /// The rail's width, in points at 100%.
    static let width: CGFloat = 64

    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m
    @Environment(\.titlebarHeight) private var titlebarHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var apps = AppCatalogStore.shared
    @ObservedObject private var homeBoard = HomeBoardController.shared
    @ObservedObject private var favicons = AppFaviconStore.shared
    @Namespace private var marker
    @State private var lastSession: SidebarItem?

    var body: some View {
        VStack(spacing: m.space.xs) {
            // Under the window buttons, and under the sidebar toggle when the
            // closed sidebar parks it here.
            Color.clear.frame(height: max(titlebarHeight, m.pt(28)) + m.space.md
                + (model.sidebarCollapsed ? m.pt(SidebarTogglePlacement.hit + SidebarTogglePlacement.railGap) : 0))
            // The places scroll once the apps no longer fit above the bottom
            // group, which stays where it is.
            ScrollView(.vertical) {
                VStack(spacing: m.space.xs) {
                    ForEach(Place.top(pullRequests: model.pullRequestsEnabled), id: \.self) { item($0) }
                    ForEach(apps.rail) { appItem($0) }
                    RailAddButton { model.appSheet = .add }
                }
                .padding(.bottom, m.space.lg)
            }
            .scrollIndicators(.never)
            .padding(.bottom, m.space.md)
            ForEach(Place.bottom(publishes: model.hasCaddyMachine), id: \.self) { item($0) }
            Color.clear.frame(height: m.space.md)
        }
        .frame(width: m.pt(Self.width))
        .frame(maxHeight: .infinity)
        .ignoresSafeArea(edges: .top)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.78), value: selection)
        .onChange(of: model.selection, initial: true) { _, selection in
            if let selection { lastSession = selection }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Places")
    }

    private var selection: AppPlaces.Selection {
        AppPlaces.selection(
            place: Place.current(mode: model.appMode, page: model.activePage, hasSelection: model.selection != nil),
            page: model.activePage, homePage: homeBoard.current.name, apps: apps.rail)
    }

    private var current: Place? {
        if case let .place(place) = selection { return place }
        return nil
    }

    private func select(_ place: Place) {
        switch place {
        case .home:
            // Home on an app's page is that app's place, so Home goes back
            // to a page of its own.
            if apps.rail.contains(where: { $0.boardPage != nil && $0.boardPage == homeBoard.current.name }) {
                homeBoard.show(.first)
            }
            model.goHome()
        case .sessions:
            model.appMode = .code
            model.activePage = nil
            if model.selection == nil {
                model.selection = lastSession ?? FocusStore.shared.sessions.min { $0.rank < $1.rank }?.item
                    ?? model.sidebarWorkspaces.lazy
                        .compactMap { workspace in
                            model.sessions(in: workspace.alias).first
                                .map { SidebarItem.session(alias: workspace.alias, name: $0.name) }
                        }
                        .first
            }
        case .chats: SidebarNav.select(.chats, model: model)
        case .schedule: SidebarNav.select(.schedule, model: model)
        case .focus: model.showPage(.focus)
        case .pullRequests: model.showPage(.pullRequests)
        case .usage: model.showPage(.stats)
        case .network: model.showPage(.subdomains)
        case .settings: model.showPage(.setup)
        }
    }

    private func item(_ place: Place) -> some View {
        let selected = current == place
        let waits = place == .sessions && model.codeNeedsAttention && !selected
        return RailItem(
            title: place.title, icon: .symbol(place.systemImage), selected: selected, waits: waits,
            marker: marker
        ) { select(place) }
        .dmHelp(place.shortcut.map { "\(place.title) (\($0))" } ?? place.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(place.title)
        .accessibilityValue(waits ? "A session is waiting for you" : "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(place) }
        .demoClickTarget("rail:\(place.rawValue)")
    }
}

extension AppRail {
    fileprivate func appItem(_ app: AppEntry) -> some View {
        let selected = selection == .app(app.id)
        let help = app.sourceLabel.isEmpty ? app.title : "\(app.title): \(app.sourceLabel)"
        return RailItem(
            title: app.title, icon: AppPlaces.icon(for: app, favicons: favicons), selected: selected, waits: false,
            marker: marker
        ) { model.openApp(app) }
        .contextMenu { AppContextMenu(app: app) }
        .dmHelp(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.openApp(app) }
        .demoClickTarget("rail:app:\(app.id)")
    }
}

/// Which place is lit when apps share the rail with the built-in places.
enum AppPlaces {
    enum Selection: Equatable {
        case place(AppRail.Place)
        case app(String)
        case none
    }

    /// A web app is lit on its own page. A board app is lit while Home
    /// shows its page, and Home is then not: one place at a time.
    static func selection(
        place: AppRail.Place?, page: AppPage?, homePage: String?, apps: [AppEntry]
    ) -> Selection {
        if case let .app(id) = page { return apps.contains { $0.id == id } ? .app(id) : .none }
        if place == .home, let homePage, let app = apps.first(where: { $0.boardPage == homePage }) {
            return .app(app.id)
        }
        return place.map(Selection.place) ?? .none
    }

    static func fallbackSymbol(for app: AppEntry) -> String {
        if case .board = app.screen { return "square.grid.2x2" }
        return "globe"
    }

    /// The app's icon when macOS has a symbol of that name, else its screen
    /// kind's own: the CLI checks how a name is written, not that it exists.
    @MainActor
    static func symbol(for app: AppEntry) -> String {
        NSImage(systemSymbolName: app.icon, accessibilityDescription: nil) == nil ? fallbackSymbol(for: app) : app.icon
    }
}

/// What a right click on an app offers, on the rail and in the sidebar's
/// list. A package's app is the package's file, so it is neither edited nor
/// removed here.
struct AppContextMenu: View {
    @EnvironmentObject private var model: AppModel
    let app: AppEntry

    var body: some View {
        Button("Open") { model.openApp(app) }
        Divider()
        if app.package.isEmpty {
            Button("Edit\u{2026}") { model.appSheet = .edit(app) }
            Button("Remove\u{2026}", role: .destructive) { model.appSheet = .remove(app) }
        } else {
            Text(verbatim: "From the package \(app.package)")
        }
        Divider()
        Button("Add App\u{2026}") { model.appSheet = .add }
    }
}

/// The slot after the last place: empty until the pointer is over it, then
/// a plus that adds an app.
private struct RailAddButton: View {
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.card, style: .continuous)
        Image(systemName: "plus")
            .font(.dm(14, weight: .medium))
            .foregroundStyle(Color.dmRowText)
            .frame(width: m.pt(54), height: m.pt(40))
            .background { shape.fill(Color.dmHover) }
            .opacity(hovering || DemoApps.showsAddButton ? 1 : 0)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
            .dmHelp("Add an app")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Add an app")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
            .demoClickTarget("rail:add-app")
    }
}

private struct RailItem: View {
    let title: String
    let icon: RailIcon
    let selected: Bool
    let waits: Bool
    let marker: Namespace.ID
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.card, style: .continuous)
        VStack(spacing: m.pt(3)) {
            RailIconView(icon: icon, selected: selected)
                .frame(height: m.pt(22), alignment: .bottom)
                .overlay(alignment: .topTrailing) {
                    if waits {
                        Circle()
                            .fill(Color.dmCaution)
                            .frame(width: m.pt(7), height: m.pt(7))
                            .offset(x: m.pt(5), y: -m.pt(2))
                    }
                }
            Text(verbatim: title)
                .font(.dm(10, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(selected ? Color.dmInk : hovering ? Color.dmRowText : Color.dmMuted)
        .frame(width: m.pt(54), height: m.pt(50))
        .background {
            shape.fill(selected ? Color.dmSidebarBg : hovering ? Color.dmHover : Color.clear)
        }
        .overlay {
            if selected { shape.strokeBorder(Color.dmDivider, lineWidth: 1) }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) {
            if selected {
                UnevenRoundedRectangle(
                    bottomTrailingRadius: m.pt(3), topTrailingRadius: m.pt(3), style: .continuous)
                    .fill(Color.dmAccent)
                    .frame(width: m.pt(3), height: m.pt(16))
                    .shadow(color: Color.dmAccent.opacity(0.6), radius: m.pt(6))
                    .matchedGeometryEffect(id: "rail.marker", in: marker)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
    }
}
