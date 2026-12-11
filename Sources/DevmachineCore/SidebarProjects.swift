import Foundation

/// How the sidebar gathers its sessions.
public enum SidebarGrouping: String, Codable, CaseIterable, Sendable {
    /// One group per workspace.
    case workspaces
    /// Groups the person makes, then the workspaces with what is left.
    case projects
    /// The workspace groups under one header per machine.
    case machines

    public var title: String {
        switch self {
        case .workspaces: return "Workspaces"
        case .projects: return "Projects"
        case .machines: return "Machines"
        }
    }

    /// The line under the picker in Settings → Appearance.
    public var help: String {
        switch self {
        case .workspaces:
            return "Each workspace lists its own sessions."
        case .projects:
            return "One list with no workspace headers: All, then the projects you make. "
                + "Each row says which workspace it is from."
        case .machines:
            return "Workspaces are gathered under the machine they run on."
        }
    }
}

/// A group the person made: whole workspaces, by ssh alias, and single
/// sessions, by key (`<alias>/<session>`).
public struct SidebarProject: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var workspaces: [String]
    public var sessions: [String]

    public init(id: String, name: String, workspaces: [String] = [], sessions: [String] = []) {
        self.id = id
        self.name = name
        self.workspaces = workspaces
        self.sessions = sessions
    }

    private enum CodingKeys: String, CodingKey { case id, name, workspaces, sessions }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        // Projects saved before a workspace could be in one carry no list.
        workspaces = try values.decodeIfPresent([String].self, forKey: .workspaces) ?? []
        sessions = try values.decodeIfPresent([String].self, forKey: .sessions) ?? []
    }
}

/// The person's projects, in the order they were made. A workspace is in
/// one project at most, and so is a session; a session of its own wins over
/// its workspace's project. A member stays until the app ends or moves it:
/// a session or workspace that is not listed right now (offline, not read
/// yet, gone from the configuration) is still assigned, so nothing here
/// prunes by absence.
public struct SidebarProjects: Codable, Equatable, Sendable {
    public private(set) var projects: [SidebarProject]

    public init(projects: [SidebarProject] = []) {
        self.projects = Self.withoutRepeats(projects)
    }

    private enum CodingKeys: String, CodingKey { case projects }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(projects: try values.decodeIfPresent([SidebarProject].self, forKey: .projects) ?? [])
    }

    /// Saved data edited by hand may name a project, a workspace or a
    /// session twice: the first one wins.
    private static func withoutRepeats(_ projects: [SidebarProject]) -> [SidebarProject] {
        var ids = Set<String>()
        var aliases = Set<String>()
        var keys = Set<String>()
        var kept: [SidebarProject] = []
        for var project in projects where ids.insert(project.id).inserted {
            project.workspaces = project.workspaces.filter { aliases.insert($0).inserted }
            project.sessions = project.sessions.filter { keys.insert($0).inserted }
            kept.append(project)
        }
        return kept
    }

    public var isEmpty: Bool { projects.isEmpty }

    /// The name as it is kept, or nil when it cannot be one: empty, or taken
    /// by another project (compared without case). `except` is the project
    /// being renamed, which may keep its own name.
    public func usableName(_ raw: String, except id: String? = nil) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let taken = projects.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        return taken ? nil : name
    }

    /// Adds a project at the end and returns its id, or nil when the name
    /// cannot be used.
    @discardableResult
    public mutating func add(name: String, id: String = UUID().uuidString) -> String? {
        guard let name = usableName(name), !projects.contains(where: { $0.id == id }) else { return nil }
        projects.append(SidebarProject(id: id, name: name))
        return id
    }

    @discardableResult
    public mutating func rename(_ id: String, to name: String) -> Bool {
        guard let index = projects.firstIndex(where: { $0.id == id }),
              let name = usableName(name, except: id) else { return false }
        projects[index].name = name
        return true
    }

    /// The project goes; its workspaces and sessions are in no project again.
    public mutating func delete(_ id: String) {
        projects.removeAll { $0.id == id }
    }

    /// Puts the sessions at the end of a project, in the order given, and
    /// takes them out of any other. One already in it keeps its place.
    public mutating func move(_ keys: [String], to id: String) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        for other in projects.indices where other != index {
            projects[other].sessions.removeAll { keys.contains($0) }
        }
        for key in keys where !projects[index].sessions.contains(key) {
            projects[index].sessions.append(key)
        }
    }

    public mutating func remove(_ keys: [String]) {
        for index in projects.indices {
            projects[index].sessions.removeAll { keys.contains($0) }
        }
    }

    /// The same as `move(_:to:)`, for whole workspaces.
    public mutating func moveWorkspaces(_ aliases: [String], to id: String) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        for other in projects.indices where other != index {
            projects[other].workspaces.removeAll { aliases.contains($0) }
        }
        for alias in aliases where !projects[index].workspaces.contains(alias) {
            projects[index].workspaces.append(alias)
        }
    }

    public mutating func removeWorkspaces(_ aliases: [String]) {
        for index in projects.indices {
            projects[index].workspaces.removeAll { aliases.contains($0) }
        }
    }

    /// A renamed session keeps its project and its place in it.
    public mutating func replace(_ old: String, with new: String) {
        guard old != new, project(of: old) != nil else { return }
        remove([new])
        for index in projects.indices {
            projects[index].sessions = projects[index].sessions.map { $0 == old ? new : $0 }
        }
    }

    /// The project a session was put in by itself. Its workspace's project
    /// does not count: see `project(ofWorkspace:)`.
    public func project(of key: String) -> SidebarProject? {
        projects.first { $0.sessions.contains(key) }
    }

    public func project(ofWorkspace alias: String) -> SidebarProject? {
        projects.first { $0.workspaces.contains(alias) }
    }

    public func sessions(of id: String) -> [String] {
        projects.first { $0.id == id }?.sessions ?? []
    }

    public func workspaces(of id: String) -> [String] {
        projects.first { $0.id == id }?.workspaces ?? []
    }

    /// The project every one of the members is in, if there is one: what
    /// the "Move to project" menu ticks.
    public func commonProject(sessions keys: [String] = [], workspaces aliases: [String] = []) -> String? {
        let ids = keys.map { project(of: $0)?.id } + aliases.map { project(ofWorkspace: $0)?.id }
        guard let first = ids.first, let id = first else { return nil }
        return ids.allSatisfy { $0 == id } ? id : nil
    }
}

/// The header a workspace group sits under when the sidebar is grouped by
/// machine.
public enum SidebarMachineGroup: Hashable, Sendable {
    case thisMac
    case machine(String)
    /// Workspaces whose machine is not known.
    case other
}

public struct SidebarMachineSection<Item> {
    public let group: SidebarMachineGroup
    public let items: [Item]
}

extension SidebarMachineSection: Equatable where Item: Equatable {}

/// A workspace's sessions that are listed right now, by key, in its order.
public struct SidebarWorkspaceSessions: Equatable, Sendable {
    public let alias: String
    public let keys: [String]

    public init(alias: String, keys: [String]) {
        self.alias = alias
        self.keys = keys
    }
}

/// A project with the sessions the sidebar draws under it.
public struct SidebarProjectSection: Equatable, Sendable {
    public let project: SidebarProject
    public let keys: [String]
}

/// The sidebar grouped by project: one flat list of sessions per section.
public struct SidebarFlatList: Equatable, Sendable {
    /// The sessions in no project, by workspace order then session order.
    public let all: [String]
    public let projects: [SidebarProjectSection]
}

/// What the sidebar draws under each grouping.
public enum SidebarGroups {
    /// The items under one header per machine, in the order the machines
    /// first appear; the items keep their order. Those with no known
    /// machine come last.
    public static func byMachine<Item>(
        _ items: [Item], isLocal: (Item) -> Bool, machine: (Item) -> String?
    ) -> [SidebarMachineSection<Item>] {
        var order: [SidebarMachineGroup] = []
        var members: [SidebarMachineGroup: [Item]] = [:]
        for item in items {
            let group: SidebarMachineGroup = isLocal(item) ? .thisMac : machine(item).map { .machine($0) } ?? .other
            if members[group] == nil, group != .other { order.append(group) }
            members[group, default: []].append(item)
        }
        if members[.other] != nil { order.append(.other) }
        return order.map { SidebarMachineSection(group: $0, items: members[$0] ?? []) }
    }

    /// Where each listed session goes while the sidebar is grouped by
    /// project. A session put in a project by itself is there; else it is
    /// in its workspace's project; else in `all`. A project lists its own
    /// sessions first, in its order, then those of its whole workspaces.
    /// `workspaces` is what the sidebar shows (after the focus), in order;
    /// a member that is not in it is not drawn and stays assigned.
    public static func flat(_ projects: SidebarProjects, workspaces: [SidebarWorkspaceSessions]) -> SidebarFlatList {
        let present = Set(workspaces.flatMap(\.keys))
        func loose(_ workspace: SidebarWorkspaceSessions) -> [String] {
            workspace.keys.filter { projects.project(of: $0) == nil }
        }
        let sections = projects.projects.map { project in
            SidebarProjectSection(
                project: project,
                keys: project.sessions.filter(present.contains) + project.workspaces.flatMap { alias in
                    workspaces.filter { $0.alias == alias }.flatMap(loose)
                })
        }
        let all = workspaces.filter { projects.project(ofWorkspace: $0.alias) == nil }.flatMap(loose)
        return SidebarFlatList(all: all, projects: sections)
    }
}
