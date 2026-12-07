import SwiftUI
import DevmachineCore

/// The workspaces the sidebar is narrowed to. Empty shows every workspace.
/// The choice is kept between runs; a demo never saves it.
@MainActor
final class WorkspaceFocus: ObservableObject {
    static let shared = WorkspaceFocus()
    static let key = "workspaceFocus"

    /// In the order they were added.
    @Published private(set) var aliases: [String]

    private let defaults: UserDefaults
    private let persists: Bool

    init(defaults: UserDefaults = .standard, persists: Bool = !DemoMode.isActive) {
        self.defaults = defaults
        self.persists = persists
        aliases = persists ? defaults.stringArray(forKey: Self.key) ?? [] : Self.demoAliases
    }

    /// `DEVMACHINE_DEMO_FOCUS=a,b` starts a demo focused on those aliases,
    /// to check how the sidebar draws it.
    private static var demoAliases: [String] {
        #if DEBUG
        let raw = ProcessInfo.processInfo.environment["DEVMACHINE_DEMO_FOCUS"] ?? ""
        return raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        #else
        return []
        #endif
    }

    func contains(_ alias: String) -> Bool { aliases.contains(alias) }

    func toggle(_ alias: String) {
        if contains(alias) { remove(alias) } else { set(aliases + [alias]) }
    }

    func remove(_ alias: String) {
        set(aliases.filter { $0 != alias })
    }

    func clear() { set([]) }

    private func set(_ next: [String]) {
        aliases = next
        if persists { defaults.set(next, forKey: Self.key) }
    }

    /// The items the focus leaves, in their own order. A focus that names
    /// nothing in the list (a workspace removed since) hides nothing: an
    /// empty sidebar with no tag to clear would be a dead end.
    static func filter<Item>(_ items: [Item], focused: [String], alias: (Item) -> String) -> [Item] {
        let kept = items.filter { focused.contains(alias($0)) }
        return kept.isEmpty ? items : kept
    }

    func shown(_ workspaces: [Workspace]) -> [Workspace] {
        Self.filter(workspaces, focused: aliases, alias: \.alias)
    }

    /// The focused workspaces that exist, for the tags over the list.
    func tags(in workspaces: [Workspace]) -> [Workspace] {
        workspaces.filter { aliases.contains($0.alias) }
    }
}

/// The focused workspaces as tags under the sidebar's search field, each
/// with a mark that takes it out of the focus. Nothing while none is.
struct WorkspaceFocusTags: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var focus = WorkspaceFocus.shared
    @Environment(\.dmMetrics) private var m

    var body: some View {
        let tags = focus.tags(in: model.sidebarWorkspaces)
        if !tags.isEmpty {
            FlowLayout(spacing: DMSpace.xs, rowSpacing: DMSpace.xs) {
                ForEach(tags) { workspace in
                    tag(workspace)
                }
            }
            .padding(.horizontal, m.pt(DMRowInset.outer))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Focused workspaces")
        }
    }

    private func tag(_ workspace: Workspace) -> some View {
        HStack(spacing: m.pt(2)) {
            Image(systemName: "scope")
                .font(.dm(9, weight: .semibold))
                .foregroundStyle(Color.dmAccent)
            Text(verbatim: workspace.name)
                .font(.dm(11, weight: .medium))
                .foregroundStyle(Color.dmInk.opacity(0.9))
                .lineLimit(1)
                .padding(.leading, m.pt(3))
            DMIconButton(
                systemImage: "xmark", size: 8, weight: .bold, tint: Color.dmInk.opacity(0.55),
                hitSize: DMHitSize.compact
            ) { focus.remove(workspace.alias) }
            .dmHelp("Show the other workspaces again")
            .accessibilityLabel("Remove \(workspace.name) from the focus")
        }
        .padding(.leading, m.pt(7))
        .padding(.trailing, m.pt(1))
        .dmSurface(Color.dmSelection, radius: DMRadius.keyCap)
    }
}
