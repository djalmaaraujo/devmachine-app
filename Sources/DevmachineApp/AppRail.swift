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

        /// The place the window is showing. A page wins over the mode under it.
        static func current(mode: AppMode, page: AppPage?, hasSelection: Bool) -> Place {
            switch page {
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
    @Namespace private var marker
    @State private var lastSession: SidebarItem?

    var body: some View {
        VStack(spacing: m.space.xs) {
            // Under the window buttons, and under the sidebar toggle when the
            // closed sidebar parks it here.
            Color.clear.frame(height: max(titlebarHeight, m.pt(28)) + m.space.md
                + (model.sidebarCollapsed ? m.pt(SidebarTogglePlacement.hit + SidebarTogglePlacement.railGap) : 0))
            ForEach(Place.top(pullRequests: model.pullRequestsEnabled), id: \.self) { item($0) }
            Spacer(minLength: m.space.lg)
            ForEach(Place.bottom(publishes: model.hasCaddyMachine), id: \.self) { item($0) }
            Color.clear.frame(height: m.space.md)
        }
        .frame(width: m.pt(Self.width))
        .frame(maxHeight: .infinity)
        .ignoresSafeArea(edges: .top)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.78), value: current)
        .onChange(of: model.selection, initial: true) { _, selection in
            if let selection { lastSession = selection }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Places")
    }

    private var current: Place {
        Place.current(mode: model.appMode, page: model.activePage, hasSelection: model.selection != nil)
    }

    private func select(_ place: Place) {
        switch place {
        case .home: model.goHome()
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
            title: place.title, systemImage: place.systemImage, selected: selected, waits: waits,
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

private struct RailItem: View {
    let title: String
    let systemImage: String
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
            Image(systemName: systemImage)
                .font(.dm(15, weight: .regular))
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
