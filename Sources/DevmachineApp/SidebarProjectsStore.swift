import SwiftUI
import DevmachineCore

/// The person's sidebar projects, kept between runs. A demo and a test
/// never save them.
@MainActor
final class SidebarProjectsStore: ObservableObject {
    static let shared = SidebarProjectsStore()
    static let key = "sidebarProjects"

    @Published private(set) var projects: SidebarProjects

    private let defaults: UserDefaults
    private let persists: Bool

    init(
        defaults: UserDefaults = .standard,
        persists: Bool = !DemoMode.isActive && NSClassFromString("XCTestCase") == nil
    ) {
        self.defaults = defaults
        self.persists = persists
        if persists {
            projects = defaults.data(forKey: Self.key)
                .flatMap { try? JSONDecoder().decode(SidebarProjects.self, from: $0) } ?? SidebarProjects()
        } else {
            projects = DemoMode.isActive ? SidebarGroupingDemo.projects : SidebarProjects()
        }
    }

    /// The new project's id, or nil when the name cannot be used.
    @discardableResult
    func add(name: String, moving keys: [String] = [], workspaces aliases: [String] = []) -> String? {
        var next = projects
        guard let id = next.add(name: name) else { return nil }
        next.move(keys, to: id)
        next.moveWorkspaces(aliases, to: id)
        set(next)
        return id
    }

    @discardableResult
    func rename(_ id: String, to name: String) -> Bool {
        var next = projects
        guard next.rename(id, to: name) else { return false }
        set(next)
        return true
    }

    func delete(_ id: String) { change { $0.delete(id) } }

    func move(_ keys: [String], to id: String) { change { $0.move(keys, to: id) } }

    /// Only for a session the app ended or the person took out: a session
    /// that is merely not listed keeps its project.
    func remove(_ keys: [String]) { change { $0.remove(keys) } }

    func replace(_ old: String, with new: String) { change { $0.replace(old, with: new) } }

    func moveWorkspaces(_ aliases: [String], to id: String) { change { $0.moveWorkspaces(aliases, to: id) } }

    func removeWorkspaces(_ aliases: [String]) { change { $0.removeWorkspaces(aliases) } }

    private func change(_ edit: (inout SidebarProjects) -> Void) {
        var next = projects
        edit(&next)
        set(next)
    }

    private func set(_ next: SidebarProjects) {
        guard next != projects else { return }
        projects = next
        guard persists, let data = try? JSONEncoder().encode(next) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// What the project name sheet is asked for.
enum ProjectNameRequest: Equatable {
    /// A new project, with the sessions and whole workspaces that go into it.
    case new(sessions: [String] = [], workspaces: [String] = [])
    case rename(id: String, current: String)
}

/// `DEVMACHINE_DEMO_GROUPING=projects|machines` starts a demo with the
/// sidebar grouped that way, to check how it draws; `projects` comes with
/// two invented projects, one of single sessions and one of a whole
/// workspace; the rest is under "All".
enum SidebarGroupingDemo {
    static var grouping: SidebarGrouping? {
        #if DEBUG
        ProcessInfo.processInfo.environment["DEVMACHINE_DEMO_GROUPING"].flatMap(SidebarGrouping.init(rawValue:))
        #else
        nil
        #endif
    }

    /// `machines` needs to know where each demo workspace runs. One is left
    /// unknown, so the last header shows too.
    @MainActor
    static func seedMachines() {
        #if DEBUG
        guard DemoMode.isActive, grouping == .machines else { return }
        var snapshot = DemoMachineReady.snapshot(applied: true, declared: true)
        snapshot.workspaceMachines["umbrella"] = nil
        MachineReadinessStore.shared.seedDemo(snapshot: snapshot)
        #endif
    }

    /// Two workspaces have a "web — dev server": the rows must tell them apart.
    static var projects: SidebarProjects {
        guard grouping == .projects else { return SidebarProjects() }
        func key(_ alias: String, _ session: String) -> String { SessionTurns.key(alias: alias, session: session) }
        return SidebarProjects(projects: [
            SidebarProject(id: "storefront", name: "Storefront", sessions: [
                key("acme-devmachine", "web — dev server"),
                key("umbrella-devmachine", "web — dev server"),
                key(Workspace.local.alias, "claude"),
            ]),
            SidebarProject(id: "dashboard", name: "Dashboard", workspaces: ["globex-devmachine"]),
        ])
    }
}

/// The name of a new project or a new name for one, in the same sheet a
/// session is renamed in. An empty name cancels; a name another project
/// has is refused.
struct ProjectNameSheet: View {
    @Environment(\.dmMetrics) private var m
    @EnvironmentObject var model: AppModel
    @ObservedObject private var store = SidebarProjectsStore.shared
    let request: ProjectNameRequest
    @State private var name: String

    init(request: ProjectNameRequest) {
        self.request = request
        if case let .rename(_, current) = request {
            _name = State(initialValue: current)
        } else {
            _name = State(initialValue: "")
        }
    }

    private var renamedID: String? {
        if case let .rename(id, _) = request { return id }
        return nil
    }

    private var isTaken: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && store.projects.usableName(name, except: renamedID) == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            Text(verbatim: title).font(.headline)
            TextField("project name", text: $name).frame(width: m.pt(240))
            if isTaken {
                Text(verbatim: "Another project has this name.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
            HStack {
                Spacer()
                DMButton("Cancel", variant: .outline) { model.pendingProjectName = nil }
                DMButton(renamedID == nil ? "Create" : "Rename") { model.nameProject(request, name) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isTaken)
            }
        }
        .padding(m.pt(20))
    }

    private var title: String {
        switch request {
        case .new: return "New project"
        case let .rename(_, current): return "Rename \(current)"
        }
    }
}

/// Presents the sheet for `ContentView`, whose own chain of sheets is as
/// long as the type checker takes.
struct ProjectNameSheetHost: ViewModifier {
    @ObservedObject var model: AppModel

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(
            get: { model.pendingProjectName != nil },
            set: { if !$0 { model.pendingProjectName = nil } }
        )) {
            if let request = model.pendingProjectName {
                ProjectNameSheet(request: request).environmentObject(model)
            }
        }
    }
}

extension AppModel {
    /// The sheet's answer. An empty name cancels; a taken one keeps the
    /// sheet open, where it says so.
    func nameProject(_ request: ProjectNameRequest, _ name: String) {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            pendingProjectName = nil
            return
        }
        switch request {
        case let .new(keys, aliases):
            guard sidebarProjects.add(name: name, moving: keys, workspaces: aliases) != nil else { return }
        case let .rename(id, _):
            guard sidebarProjects.rename(id, to: name) else { return }
        }
        pendingProjectName = nil
    }

    /// The project goes; its workspaces and sessions are under "All" again.
    /// Nothing is ended.
    func deleteProject(_ id: String) {
        sidebarProjects.delete(id)
        workspaceCollapse.set(SidebarProjectRow.collapseKey(id), collapsed: false)
    }
}

enum SidebarProjectRow {
    /// A project folds like a workspace, under a key no ssh alias can be.
    static func collapseKey(_ id: String) -> String { "project:\(id)" }

    /// The line under a row's name: its workspace, where no header over
    /// the row says it, then what the row already said there. Two
    /// workspaces can have a session of the same name.
    static func subtitle(place: String?, _ own: String?) -> String? {
        guard let place else { return own }
        return own.map { "\(place) · \($0)" } ?? place
    }

    /// "All", the sessions in no project, folds the same way.
    static let allCollapseKey = "projects:all"
}

/// A quiet label over a set of groups in the sidebar: a machine's name.
struct SidebarGroupLabel: View {
    @Environment(\.dmMetrics) private var m
    let text: String
    let systemImage: String
    var extraTopSpacing = true

    var body: some View {
        HStack(spacing: m.space.sm) {
            Image(systemName: systemImage)
                .font(.dm(9, weight: .semibold))
            Text(verbatim: text)
                .font(.dm(10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(Color.dmMuted.opacity(0.8))
        .padding(.leading, m.pt(DMSectionInset.sidebarGroup.leading))
        .padding(.trailing, m.pt(DMSectionInset.sidebarGroup.trailing))
        .padding(.top, extraTopSpacing ? m.space.xl : m.space.xs)
        .padding(.bottom, m.space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "New project…" over the list while the sidebar is grouped by project,
/// with one line of help until the first project exists.
struct NewProjectSidebarButton: View {
    @Environment(\.dmMetrics) private var m
    let showsHelp: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            DMButton("New project…", systemImage: "plus", variant: .ghost, size: .small, action: action)
            if showsHelp {
                Text(verbatim: "Right-click a session and choose Move to project to put it in one.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, m.space.md)
            }
        }
        .padding(.horizontal, m.space.sm)
    }
}

/// Which workspace something in the sidebar is about, where no workspace
/// header says so: its coloured initial and its name.
struct SidebarWorkspaceTag: View {
    @Environment(\.dmMetrics) private var m
    let name: String

    var body: some View {
        HStack(spacing: m.space.sm) {
            DMInitialTile(name: name, compact: true)
            Text(verbatim: name)
                .font(.dm(11, weight: .medium))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}
