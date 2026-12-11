import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DevmachineCore

struct WorkspacesWidgetView: View {
    @Environment(\.dmMetrics) private var m
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var filesStore: FilesStore
    @EnvironmentObject var settingsStore: SettingsStore
    @EnvironmentObject var savedCommands: RecentCommandStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.harnessSettingsFacade) private var harnessSettingsFacade
    @ObservedObject private var readiness = MachineReadinessStore.shared
    @ObservedObject private var machines = MachinesStore.shared
    @ObservedObject private var shares = SessionShareStore.shared
    @ObservedObject private var focus = WorkspaceFocus.shared
    @ObservedObject private var projects = SidebarProjectsStore.shared
    @State private var dragging: SidebarDragItem?
    @Environment(\.floatingPanels) private var floats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.hasLoadedWorkspaces {
                workspaceList
                    .transition(.opacity)
            } else {
                SidebarSkeleton()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.hasLoadedWorkspaces)
        .animation(.easeOut(duration: 0.2), value: model.answeredAliases)
        .animation(floats && !reduceMotion ? .easeOut(duration: 0.25) : nil, value: collapsedGroups)
    }

    /// Which groups are folded, so floating panels can ease a group open
    /// and shut.
    private var collapsedGroups: [Bool] {
        listed.map { model.workspaceCollapse.isCollapsed($0.alias) }
            + (grouping == .projects ? projects.projects.projects : []).map {
                model.workspaceCollapse.isCollapsed(SidebarProjectRow.collapseKey($0.id))
            }
    }

    private var grouping: SidebarGrouping { settingsStore.settings?.sidebarGrouping ?? .workspaces }

    /// The workspaces the list shows: all of them, or the focused ones.
    private var listed: [Workspace] { focus.shown(model.sidebarWorkspaces) }

    /// The same narrowing, for the cards a machine gets once, under the
    /// first of its workspaces the sidebar shows.
    private var listedVisible: [Workspace] { focus.shown(model.visibleWorkspaces) }

    private var workspaceList: some View {
        VStack(alignment: .leading, spacing: 1) {
            // Without floating panels the sidebar has no search field to
            // put the tags under.
            if !floats { WorkspaceFocusTags() }
            switch grouping {
            case .workspaces:
                ForEach(Array(listed.enumerated()), id: \.element.id) { index, ws in
                    workspaceGroup(ws, index: index)
                }
            case .machines:
                machineSections
            case .projects:
                projectSections
            }
        }
        .padding(.vertical, m.space.sm)
    }

    /// The workspace groups under one quiet header per machine.
    @ViewBuilder
    private var machineSections: some View {
        let sections = SidebarGroups.byMachine(listed, isLocal: \.isLocal) {
            readiness.machine(forWorkspace: $0.name)
        }
        ForEach(Array(sections.enumerated()), id: \.element.group) { position, section in
            switch section.group {
            case .thisMac:
                SidebarGroupLabel(
                    text: ChatPlaceLabel.thisMac, systemImage: "laptopcomputer", extraTopSpacing: position > 0)
            case let .machine(name):
                SidebarGroupLabel(text: name, systemImage: "server.rack", extraTopSpacing: position > 0)
            case .other:
                SidebarGroupLabel(text: "Other", systemImage: "questionmark.circle", extraTopSpacing: position > 0)
            }
            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, ws in
                workspaceGroup(ws, index: index)
            }
        }
    }

    /// The person's projects, then the workspaces that are in none. A
    /// session put in a project by itself is drawn there only.
    @ViewBuilder
    private var projectSections: some View {
        let store = projects.projects
        let entries = projectEntries
        let aliases = listed.map(\.alias)
        let sections = SidebarGroups.projectSections(store, shown: aliases, present: Set(entries.keys))
        let shows: (String) -> Bool = { store.project(of: $0) == nil }
        NewProjectSidebarButton(showsHelp: store.isEmpty) { model.pendingProjectName = .new() }
        ForEach(sections, id: \.project.id) { section in
            let folded = model.workspaceCollapse.isCollapsed(SidebarProjectRow.collapseKey(section.project.id))
            projectHeader(section, entries: entries, shows: shows, folded: folded)
            if !folded {
                ForEach(section.keys, id: \.self) { key in
                    switch entries[key] {
                    case let .remote(ws, session): sessionRow(alias: ws.alias, session: session, place: ws.name)
                    case let .local(session): localSessionRow(session: session, place: Workspace.local.name)
                    case nil: EmptyView()
                    }
                }
            }
            // A folded project folds its workspaces' sessions; their
            // headers stay, with any card that asks for something.
            ForEach(Array(section.workspaces.enumerated()), id: \.element) { index, alias in
                if let ws = listed.first(where: { $0.alias == alias }) {
                    workspaceGroup(ws, index: index, shows: shows, folded: folded)
                }
            }
        }
        let rest = SidebarGroups.unassignedWorkspaces(aliases, in: store)
        if !store.isEmpty, !rest.isEmpty {
            SidebarGroupLabel(text: "Not in a project", systemImage: "tray")
        }
        ForEach(Array(listed.filter { rest.contains($0.alias) }.enumerated()), id: \.element.id) { index, ws in
            workspaceGroup(ws, index: index, shows: shows)
        }
    }

    private enum ProjectEntry {
        case remote(Workspace, TmuxSession)
        case local(LocalSession)
    }

    /// Every session listed right now in a workspace the sidebar shows, by
    /// key. A project draws the ones it names; the rest of its keys wait.
    private var projectEntries: [String: ProjectEntry] {
        var entries: [String: ProjectEntry] = [:]
        for ws in listed {
            if ws.isLocal {
                for s in model.localSessions {
                    entries[SessionTurns.key(alias: ws.alias, session: s.handle)] = .local(s)
                }
            } else {
                for s in model.sessions(in: ws.alias) {
                    entries[SessionTurns.key(alias: ws.alias, session: s.name)] = .remote(ws, s)
                }
            }
        }
        return entries
    }

    private func projectHeader(
        _ section: SidebarProjectSection, entries: [String: ProjectEntry], shows: @escaping (String) -> Bool,
        folded: Bool
    ) -> some View {
        let project = section.project
        let collapseKey = SidebarProjectRow.collapseKey(project.id)
        let own: [SessionIndicators?] = section.keys.compactMap { key in
            switch entries[key] {
            case let .remote(_, session): return .some(session.indicators)
            case let .local(session): return .some(model.indicators(for: session))
            case nil: return nil
            }
        }
        let all = own + section.workspaces.flatMap { indicators(alias: $0, shows) }
        return DMSection(
            padding: EdgeInsets(top: 16, leading: 10, bottom: 4, trailing: 10),
            label: {
                WorkspaceGroupTitle(
                    title: project.name, collapsed: folded, count: all.count, disabled: false, need: need(all),
                    systemImage: "folder"
                ) {
                    model.toggleWorkspaceCollapsed(collapseKey)
                }
            },
            trailing: { Color.clear.frame(width: m.hit.header.width, height: m.hit.header.height) }
        )
        .contentShape(Rectangle())
        .contextMenu {
            Button(folded ? "Expand" : "Collapse") { model.toggleWorkspaceCollapsed(collapseKey) }
            Divider()
            Button("Rename…") { model.pendingProjectName = .rename(id: project.id, current: project.name) }
            Button("Delete project", role: .destructive) { model.deleteProject(project.id) }
        }
    }

    /// "Move to project" for sessions or whole workspaces, only while the
    /// sidebar is grouped by project.
    @ViewBuilder
    private func projectMenu(sessions keys: [String] = [], workspaces aliases: [String] = []) -> some View {
        if grouping == .projects {
            let store = projects.projects
            let current = store.commonProject(sessions: keys, workspaces: aliases)
            let assigned = keys.contains { store.project(of: $0) != nil }
                || aliases.contains { store.project(ofWorkspace: $0) != nil }
            Divider()
            Menu("Move to project") {
                ForEach(store.projects) { project in
                    Toggle(isOn: Binding(
                        get: { current == project.id },
                        set: { _ in
                            projects.move(keys, to: project.id)
                            projects.moveWorkspaces(aliases, to: project.id)
                        })
                    ) { Text(verbatim: project.name) }
                }
                if !store.isEmpty { Divider() }
                Button("New project…") { model.pendingProjectName = .new(sessions: keys, workspaces: aliases) }
                if assigned {
                    Divider()
                    Button("Remove from project") {
                        projects.remove(keys)
                        projects.removeWorkspaces(aliases)
                    }
                }
            }
        }
    }

    /// A workspace's sessions, without the ones `shows` leaves out (those
    /// drawn under a project). Nil draws them all.
    private func localSessions(_ shows: ((String) -> Bool)?) -> [LocalSession] {
        guard let shows else { return model.localSessions }
        return model.localSessions.filter { shows(SessionTurns.key(alias: Workspace.local.alias, session: $0.handle)) }
    }

    private func sessions(in alias: String, _ shows: ((String) -> Bool)?) -> [TmuxSession] {
        guard let shows else { return model.sessions(in: alias) }
        return model.sessions(in: alias).filter { shows(SessionTurns.key(alias: alias, session: $0.name)) }
    }

    private func shownCount(_ workspace: Workspace, _ shows: ((String) -> Bool)?) -> Int {
        workspace.isLocal ? localSessions(shows).count : sessions(in: workspace.alias, shows).count
    }

    /// One workspace's group: its header, the cards it carries and its
    /// sessions. Every grouping draws a workspace through this; `shows`
    /// leaves out sessions drawn elsewhere, and `folded` hides the rows of
    /// a workspace inside a folded project.
    @ViewBuilder
    private func workspaceGroup(
        _ ws: Workspace, index: Int, shows: ((String) -> Bool)? = nil, folded: Bool = false
    ) -> some View {
        if ws.isLocal, AddMachinePrompt.shows(remoteMachines: machines.remoteMachineNames) {
            AddMachineSidebarButton { model.showPage(.addMachine) }
                .padding(.horizontal, m.space.md)
                .padding(.top, m.space.sm)
        }
        let activity = firstSyncActivity(for: ws)
        let showsSessions = !folded && !model.workspaceCollapse.isCollapsed(ws.alias)
        groupHeader(
            ws.name,
            alias: ws.alias,
            offline: !ws.isLocal && model.offlineAliases.contains(ws.alias),
            collapsed: !showsSessions,
            count: shows == nil ? model.sessionCount(alias: ws.alias) : shownCount(ws, shows),
            action: ws.isLocal ? pickLocalFolder : { model.newSession(alias: ws.alias) },
            filesButton: !ws.isLocal,
            extraTopSpacing: index > 0,
            disabled: activity != nil,
            shows: shows
        )
        .sidebarDraggable(.workspace(ws.alias), dragging: $dragging, model: model)
        if let activity {
            FirstSyncActivityRow(activity: activity)
                .transition(.opacity)
        } else if let machine = firstSyncMachine(for: ws), let problem = model.sessionProblems[ws.alias] {
            SessionProblemView(
                presentation: problem.firstSyncPresentation(workspace: ws.name, machine: machine),
                retry: { model.retry(alias: ws.alias) })
        } else if let machine = readinessCardMachine(for: ws) {
            MachineReadinessCard(store: readiness, machine: machine, compact: true)
                .dmSurface(Color.dmBand, radius: DMRadius.panel)
                .padding(.horizontal, m.space.md)
                .padding(.vertical, m.space.xs)
        }
        if let machine = loginHoldCardMachine(for: ws), let hold = model.loginHolds.hold(for: machine) {
            LoginHoldView(hold: hold, retry: { model.loginHolds.retry(machine: machine) })
                .padding(m.space.md)
        } else if let pause = pollPauseCard(for: ws) {
            PollPauseSidebarCard(
                notice: pause.notice(workspace: ws.name), reason: pause.reason,
                retry: { model.retry(alias: ws.alias) })
                .dmSurface(Color.dmBand, radius: DMRadius.panel)
                .padding(.horizontal, m.space.md)
                .padding(.vertical, m.space.xs)
        }
        if let machine = loginWaitingCardMachine(for: ws) {
            LoginWaitingSidebarCard(machine: machine)
                .dmSurface(Color.dmBand, radius: DMRadius.panel)
                .padding(.horizontal, m.space.md)
                .padding(.vertical, m.space.xs)
        }
        if let machine = hostKeyCardMachine(for: ws) {
            HostKeySidebarCard(machine: machine)
                .dmSurface(Color.dmBand, radius: DMRadius.panel)
                .padding(.horizontal, m.space.md)
                .padding(.vertical, m.space.xs)
        }
        if !showsSessions {
            EmptyView()
        } else if ws.isLocal {
            ForEach(localSessions(shows)) { s in
                localSessionRow(session: s)
            }
        } else if activity != nil || firstSyncMachine(for: ws) != nil {
            EmptyView()
        } else if model.loginHold(alias: ws.alias) != nil {
            ForEach(sessions(in: ws.alias, shows)) { s in
                sessionRow(alias: ws.alias, session: s)
            }
        } else if let problem = model.sessionProblems[ws.alias], model.pollPauses[ws.alias] == nil,
                  !(problem.isHostKeyRejected && hostKeyMachine(for: ws) != nil),
                  !(problem.isLoginWaiting && loginWaitingMachine(for: ws) != nil),
                  (model.sessionsByAlias[ws.alias] ?? []).isEmpty {
            // A refused host key with no machine to review it under
            // (the configuration unread) still says why.
            SessionProblemView(
                presentation: problem.presentation(workspace: ws.name),
                retry: { model.retry(alias: ws.alias) })
        } else if model.showsSessionSkeleton(alias: ws.alias) {
            SidebarSkeleton.sessionRows(count: 2, seed: index)
                .transition(.opacity)
        } else {
            ForEach(sessions(in: ws.alias, shows)) { s in
                sessionRow(alias: ws.alias, session: s)
            }
        }
    }

    /// A sync on its way for a workspace that waits for its first one.
    private func firstSyncActivity(for workspace: Workspace) -> FirstSyncActivity? {
        guard !workspace.isLocal else { return nil }
        return model.firstSyncActivity(
            alias: workspace.alias, machine: readiness.machine(forWorkspace: workspace.name))
    }

    /// A machine that needs Prepare gets its card once, under the first of
    /// its workspaces the sidebar shows.
    private func readinessCardMachine(for workspace: Workspace) -> String? {
        guard !workspace.isLocal, let machine = readiness.machine(forWorkspace: workspace.name),
              readiness.state(for: machine).needsAttention || readiness.prepareStatus(machine) != nil
        else { return nil }
        let first = listedVisible.first { readiness.machine(forWorkspace: $0.name) == machine }
        return first?.alias == workspace.alias ? machine : nil
    }

    /// The machine whose readiness card would sit under `workspace`, when
    /// that workspace's account and the machine's package both wait for the
    /// first sync: the two become one card.
    private func firstSyncMachine(for workspace: Workspace) -> String? {
        guard let machine = readinessCardMachine(for: workspace),
              SessionProblem.mergesIntoFirstSync(
                  state: readiness.state(for: machine), status: readiness.prepareStatus(machine),
                  problem: model.sessionProblems[workspace.alias])
        else { return nil }
        return machine
    }

    /// A paused workspace says so under its name. A machine paused as a
    /// whole (unreachable, or several refused logins) gets one card, under the
    /// first of its workspaces the sidebar shows.
    private func pollPauseCard(for workspace: Workspace) -> PollPause? {
        guard let pause = model.pollPauses[workspace.alias] else { return nil }
        if pause.reason == .agentLocked {
            let first = listedVisible.first { model.pollPauses[$0.alias]?.reason == .agentLocked }
            return first?.alias == workspace.alias ? pause : nil
        }
        guard pause.reason.coversMachine, let machine = pause.machine else { return pause }
        let first = listedVisible.first {
            let other = model.pollPauses[$0.alias]
            return other?.reason == pause.reason && other?.machine == machine
        }
        return first?.alias == workspace.alias ? pause : nil
    }

    /// A machine whose server refused the login gets one card, under the
    /// first of its workspaces the sidebar shows: nothing on it is asked
    /// until Retry.
    private func loginHoldCardMachine(for workspace: Workspace) -> String? {
        guard !workspace.isLocal, model.loginHold(alias: workspace.alias) != nil,
              let machine = model.machine(forAlias: workspace.alias) else { return nil }
        let first = listedVisible.first { model.machine(forAlias: $0.alias) == machine }
        return first?.alias == workspace.alias ? machine : nil
    }

    /// A machine whose host key ssh refused gets one card, under the first
    /// of its workspaces the sidebar shows, whether or not older sessions
    /// are still listed: none of them can be opened until it is reviewed.
    private func hostKeyCardMachine(for workspace: Workspace) -> String? {
        guard let machine = hostKeyMachine(for: workspace) else { return nil }
        let first = listedVisible.first { readiness.machine(forWorkspace: $0.name) == machine }
        return first?.alias == workspace.alias ? machine : nil
    }

    /// A machine waiting for the SSH agent to approve the key gets one card,
    /// under the first of its workspaces the sidebar shows, even while older
    /// sessions are still listed: it is the one thing to do.
    private func loginWaitingCardMachine(for workspace: Workspace) -> String? {
        guard let machine = loginWaitingMachine(for: workspace) else { return nil }
        let first = listedVisible.first { readiness.machine(forWorkspace: $0.name) == machine }
        return first?.alias == workspace.alias ? machine : nil
    }

    private func loginWaitingMachine(for workspace: Workspace) -> String? {
        guard !workspace.isLocal, let machine = readiness.machine(forWorkspace: workspace.name) else { return nil }
        let onMachine = listedVisible.filter { readiness.machine(forWorkspace: $0.name) == machine }
        return onMachine.contains { model.sessionProblems[$0.alias]?.isLoginWaiting == true } ? machine : nil
    }

    /// The machine of `workspace` when any workspace on it has a refused
    /// host key.
    private func hostKeyMachine(for workspace: Workspace) -> String? {
        guard !workspace.isLocal, let machine = readiness.machine(forWorkspace: workspace.name) else { return nil }
        let onMachine = listedVisible.filter { readiness.machine(forWorkspace: $0.name) == machine }
        return onMachine.contains { model.sessionProblems[$0.alias]?.isHostKeyRejected == true } ? machine : nil
    }

    @ViewBuilder
    private func groupHeader(
        _ title: String,
        alias: String,
        offline: Bool,
        collapsed: Bool,
        count: Int,
        action: (() -> Void)?,
        filesButton: Bool = true,
        extraTopSpacing: Bool,
        disabled: Bool = false,
        shows: ((String) -> Bool)? = nil
    ) -> some View {
        // With floating panels the header's buttons show under the pointer,
        // and stay for the workspace whose session is open.
        let holdsSelection = WorkspaceGroupActions.holdsSelection(model.selection, alias: alias)
        GroupHover { hovering in
        DMSection(
            padding: EdgeInsets(top: extraTopSpacing ? 16 : 4, leading: 10, bottom: 4, trailing: 10),
            label: {
                WorkspaceGroupTitle(
                    title: title, collapsed: collapsed, count: count, disabled: disabled, need: need(indicators(alias: alias, shows))
                ) {
                    model.toggleWorkspaceCollapsed(alias)
                }
                .demoClickTarget("workspace:\(alias)")
                if offline {
                    Circle()
                        .fill(Color.dmDanger)
                        .frame(width: m.pt(5), height: m.pt(5))
                        .help("Offline")
                }
            },
            trailing: {
                Group {
                    DMIconButton(
                        systemImage: model.isWorkspaceInSessionGrid(alias) ? "rectangle.grid.2x2.fill" : "rectangle.grid.2x2",
                        size: 11,
                        tint: model.isWorkspaceInSessionGrid(alias) ? Color.dmAccent : Color.dmMuted,
                        hitSize: DMHitSize.header
                    ) { model.openSessionGrid(alias) }
                    .help("Session grid")
                    .demoClickTarget("grid:\(alias)")

                    if filesButton {
                        DMIconButton(systemImage: "folder", size: 11, hitSize: DMHitSize.header) {
                            openFiles(alias: alias)
                        }
                        .help("Browse files…")
                    }

                    DMIconButton(
                        systemImage: "scope", size: 11,
                        tint: focus.contains(alias) ? Color.dmAccent : Color.dmMuted,
                        hitSize: DMHitSize.header
                    ) { withAnimation(.easeOut(duration: 0.18)) { focus.toggle(alias) } }
                    .help(focus.contains(alias) ? "Take out of the focus" : "Focus: show only this workspace")
                    .accessibilityLabel(focus.contains(alias) ? "Take \(title) out of the focus" : "Focus on \(title)")

                    if let action {
                        newSessionButton(alias: alias, action: action)
                    }
                }
                .disabled(disabled)
                .opacity(disabled ? 0.4 : 1)
                .opacity(WorkspaceGroupActions.shows(floats: floats, hovering: hovering, holdsSelection: holdsSelection) ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: hovering)
            }
        )
        }
        .contextMenu {
            Button(collapsed ? "Expand" : "Collapse") { model.toggleWorkspaceCollapsed(alias) }
            Divider()
            Button(focus.contains(alias) ? "Take out of the focus" : "Focus on this workspace") { focus.toggle(alias) }
            Button("Open session grid") { model.openSessionGrid(alias) }
            Button("Browse files…") { openFiles(alias: alias) }
            if alias != Workspace.local.alias, model.hasCaddyMachine {
                Button("Publish a port…") {
                    model.requestPublish(workspace: title)
                }
            }
            projectMenu(workspaces: [alias])
        }
    }

    /// How many of a workspace's sessions wait for an answer or, when none
    /// does, how many work.
    private func need(_ all: [SessionIndicators?]) -> SidebarNeed? {
        let settings = settingsStore.settings ?? .empty
        let shown = all.map { SessionRowIndicators($0, settings: settings).leading }
        return SidebarNeed(asking: shown.filter { $0 == .attention }.count, running: shown.filter { $0 == .spinner }.count)
    }

    private func indicators(alias: String, _ shows: ((String) -> Bool)?) -> [SessionIndicators?] {
        alias == Workspace.local.alias
            ? localSessions(shows).map { model.indicators(for: $0) }
            : sessions(in: alias, shows).map(\.indicators)
    }

    /// Picks what the new session runs: a plain shell, one of the enabled
    /// harnesses, a saved command, or a command typed by hand. "New session…"
    /// keeps the named, folder-first flow that runs the workspace's
    /// configured program.
    private func newSessionButton(alias: String, action: @escaping () -> Void) -> some View {
        Menu {
            ForEach(harnessSettingsFacade.launchOptions(
                for: settingsStore.settings ?? .empty,
                on: alias == Workspace.local.alias ? .thisMac : .remote)) { option in
                Button {
                    model.openSession(in: alias, startup: .program(option.choice))
                } label: {
                    Label(option.title, systemImage: option.systemImage)
                }
            }
            let commands = savedCommands.recents(for: alias)
            if !commands.isEmpty {
                Divider()
                ForEach(commands, id: \.self) { command in
                    Button {
                        savedCommands.record(command, for: alias)
                        model.openSession(in: alias, startup: .command(command))
                    } label: {
                        Label(command, systemImage: "chevron.forward.square")
                    }
                }
            }
            Divider()
            Button {
                model.pendingCustomCommandAlias = alias
            } label: {
                Label("Custom command…", systemImage: "square.and.pencil")
            }
            Divider()
            Button(alias == Workspace.local.alias ? "New session in folder…" : "New named session…", action: action)
        } label: {
            Image(systemName: "plus")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: m.hit.header.width, height: m.hit.header.height)
        .help("New session…")
    }

    private func openFiles(alias: String) {
        filesStore.open(.host(alias: alias))
        openWindow(id: "files")
    }

    /// `place` names the workspace on a row drawn under a project, where
    /// the row is not dragged: its order there is the project's.
    private func localSessionRow(session s: LocalSession, place: String? = nil) -> some View {
        let item = SidebarItem.localSession(name: s.handle, path: s.path)
        let isOpen = model.activePage == nil && model.selection == item
        let live = model.localSessionIsLive(s)
        return row(
            title: s.name,
            badges: model.badges(for: s),
            // A session the multiplexer does not have yet is a name waiting for
            // a shell, so it carries no client count.
            windows: live ? 1 : nil,
            selected: isOpen,
            indicators: model.indicators(for: s),
            turnKey: SessionTurns.key(alias: Workspace.local.alias, session: s.handle), isOpen: isOpen,
            place: place
        )
            .contentShape(Rectangle())
            .demoClickTarget("local:\(s.handle)")
            .onTapGesture { model.clickLocalSession(item) }
            .help(live ? s.path : "\(s.path) — not started")
            .sidebarDraggable(
                .session(s.handle, in: Workspace.local.alias), dragging: $dragging, model: model, enabled: place == nil)
            .contextMenu {
                Button("Rename…") {
                    model.pendingLocalRename = (handle: s.handle, current: s.name)
                }
                if s.handle != Workspace.operatorSession {
                    Button("Remove", role: .destructive) {
                        model.askToEndSession(.localSession(name: s.handle, path: s.path))
                    }
                }
                projectMenu(sessions: [SessionTurns.key(alias: Workspace.local.alias, session: s.handle)])
            }
    }

    /// Asks for the folder the shell starts in. The name comes from the folder,
    /// so there is nothing else to fill in.
    private func pickLocalFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.addLocalSession(path: url.path)
    }

    private func sessionRow(alias: String, session s: TmuxSession, place: String? = nil) -> some View {
        let ref = SessionRef(alias: alias, name: s.name)
        // A page (stats/subdomains/session grid) covers the terminal, so the old
        // selection is not "where you are" — only sessions in the session grid are.
        let isOpen = model.activePage == nil && model.selection == .session(alias: alias, name: s.name)
        let isMultiSelected = model.selectedSessions.contains(ref)
        let shared = shares.liveShare(alias: alias, session: s.name)
        return row(
            title: s.name,
            badges: model.badges(for: s),
            windows: s.windows,
            selected: isOpen || isMultiSelected || model.isInSessionGrid(ref),
            shared: shared,
            indicators: s.indicators,
            turnKey: SessionTurns.key(alias: alias, session: s.name), isOpen: isOpen,
            place: place
        )
        .contentShape(Rectangle())
        .demoClickTarget("session:\(alias)/\(s.name)")
        .onTapGesture {
            let mods = NSEvent.modifierFlags
            if mods.contains(.command) {
                model.cmdClickSession(ref)
            } else if mods.contains(.shift) {
                model.shiftClickSession(ref)
            } else {
                model.clickSession(ref)
            }
        }
        .sidebarDraggable(.session(s.name, in: alias), dragging: $dragging, model: model, enabled: place == nil)
        .contextMenu {
            if model.selectedSessions.count > 1 && model.selectedSessions.contains(ref) {
                Button("Show in session grid") {
                    model.showSessionGrid(Array(model.selectedSessions))
                }
                Button("End \(model.selectedSessions.count) sessions", role: .destructive) {
                    model.pendingBulkDelete = Array(model.selectedSessions)
                }
                projectMenu(sessions: model.selectedSessions.map { SessionTurns.key(alias: $0.alias, session: $0.name) }.sorted())
            } else {
                Button("Open") {
                    model.clickSession(ref)
                }
                Button("Rename…") {
                    model.pendingRename = (alias: alias, old: s.name)
                }
                Divider()
                if let shared {
                    Button("Open chat") { model.openChat(ref) }
                    if let url = shared.url {
                        Button("Copy share link") { Pasteboard.copy(url) }
                    }
                    Button("Add 30 minutes") { Task { await shares.extend(shared) } }
                    Button("Stop sharing") { Task { await shares.stop(shared) } }
                } else {
                    Button("Share…") { model.requestShare(ref) }
                }
                Divider()
                Button("End session", role: .destructive) {
                    model.askToEndSession(.session(alias: alias, name: s.name))
                }
                projectMenu(sessions: [SessionTurns.key(alias: alias, session: s.name)])
            }
        }
    }

    /// Harness badges appear before the client count only under the pointer: a
    /// sidebar full of marks is noise, while hover makes one row easy to check.
    /// Settings → Coding agents can move a harness's icon before the name instead.
    private func row(
        title: String,
        badges: [HarnessBadgePresentation],
        windows: Int?,
        selected: Bool,
        shared: SessionShareRecord? = nil,
        indicators: SessionIndicators? = nil,
        turnKey: String,
        isOpen: Bool,
        place: String? = nil
    ) -> some View {
        let icons = HarnessIconLibrary.bundled
        let shown = SessionRowIndicators(indicators, settings: settingsStore.settings ?? .empty)
        let glyph = SessionRowGlyph(
            showsHarnessIcons: settingsStore.settings?.showsHarnessIcons ?? false,
            badges: badges,
            hasIcon: icons.hasIcon(for:))
        let settings = settingsStore.settings ?? .empty
        let reservesSlot = glyph.reservesLeadingSlot || settings.showsBusySpinner || settings.showsAttention
        let turns = SessionTurnTracker.shared
        // A working agent reads idle between bursts: the floating row holds
        // Running through the pause instead of flipping on every poll.
        let leading: SessionRowIndicators.Leading =
            shown.leading == .none && floats && turns.turns.running.contains(turnKey) ? .spinner : shown.leading
        let state: (label: String, color: Color)? = switch leading {
        case .spinner: ("Running", Color.dmInfo)
        case .attention: ("Needs you", Color.dmCaution)
        case .none: nil
        }
        // A finished turn says so with a dot only: a boxed row for each one
        // hid which session is open.
        let done = floats && leading == .none && turns.turns.ended.contains(turnKey)
        let guide = m.pt(DMSectionInset.sidebarGroup.leading) + m.size(DMHitSize.compact).width / 2
        return DMRow(
            leading: reservesSlot ? AnyView(
                Group {
                    switch leading {
                    case .spinner:
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(DMIconSize.sessionGlyph / 16.0)
                    case .attention:
                        Circle()
                            .fill(Color.dmWarning)
                            .frame(width: m.pt(8), height: m.pt(8))
                            .help("The agent asked for attention")
                    case .none where glyph.reservesLeadingSlot:
                        SidebarHarnessIcon(
                            icon: glyph.icon.flatMap {
                                icons.icon(for: $0, style: settingsStore.settings?.harnessIconStyle ?? .color)
                            },
                            showsTerminal: glyph.showsTerminal,
                            help: badges.first { $0.id == glyph.icon }?.helpText)
                    case .none:
                        Color.clear
                    }
                }
                .frame(width: m.pt(DMIconSize.sessionGlyph), height: m.pt(DMIconSize.sessionGlyph))
            ) : nil,
            title: title,
            subtitle: shown.subtitle,
            titleColor: floats && leading == .attention ? .dmInk : .dmRowText,
            selected: selected,
            contentLeading: DMRowInset.horizontal - DMRowInset.outer,
            trailing: (windows != nil || shared != nil || shown.age != nil || done || place != nil || (floats && state != nil)) ? AnyView(
                HStack(spacing: m.space.xs) {
                    if let place {
                        // Two workspaces can have a session of the same name.
                        Text(verbatim: place).font(.dm(11)).foregroundStyle(Color.dmMuted).lineLimit(1)
                    }
                    if let shared { SessionShareBadge(record: shared) }
                    if done {
                        Circle()
                            .fill(Color.dmSuccess)
                            .frame(width: m.pt(7), height: m.pt(7))
                            .help("The agent finished")
                            .accessibilityLabel("Done")
                    }
                    if floats, let state {
                        Text(verbatim: state.label).font(.dm(11, weight: .semibold)).foregroundStyle(state.color)
                    } else if let age = shown.age {
                        Text(verbatim: age).font(.dm(11)).foregroundStyle(Color.dmMuted)
                    }
                    if let windows {
                        Text(verbatim: "\(windows)")
                            .font(.dm(floats ? 10.5 : 11))
                            .foregroundStyle(Color.dmMuted)
                            .padding(.horizontal, floats ? m.pt(4) : 0)
                            .frame(minWidth: floats ? m.pt(16) : nil, minHeight: floats ? m.pt(16) : nil)
                            .background(
                                Color.dmBand.opacity(floats ? 1 : 0),
                                in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
                    }
                }
            ) : nil,
            trailingHover: glyph.hoverBadges.isEmpty ? nil : AnyView(
                HStack(spacing: m.space.xs) {
                    ForEach(glyph.hoverBadges) { badge in
                        Image(systemName: badge.systemImage)
                            .font(.dm(5))
                            .foregroundStyle(badge.color)
                            .help(badge.helpText)
                    }
                }
            ),
            leadingOnTitleLine: true,
            // Only a session that waits for the person keeps a box.
            tone: leading == .attention ? Color.dmCaution.opacity(0.3) : nil,
            working: leading == .spinner,
            toneFill: leading == .attention ? Color.dmCaution.opacity(0.08) : nil,
            pulses: leading == .attention,
            accentSelection: true
        )
        .onChange(of: indicators?.busy ?? false, initial: true) { _, busy in
            turns.observe(turnKey, busy: busy, selected: isOpen)
        }
        .onChange(of: isOpen) { _, open in
            if open { turns.markSeen(turnKey) } else { turns.markLeft(turnKey) }
        }
        // With floating panels a workspace's sessions hang from a line
        // under its tile.
        .padding(.leading, floats ? guide - m.pt(DMRowInset.outer) + m.pt(6) : 0)
        .background(alignment: .leading) {
            Rectangle()
                .fill(Color.dmDivider)
                .frame(width: 1)
                .padding(.leading, guide)
                .padding(.vertical, -1)
                .opacity(floats ? 1 : 0)
        }
    }
}

/// When a workspace header's buttons are drawn.
enum WorkspaceGroupActions {
    static func shows(floats: Bool, hovering: Bool, holdsSelection: Bool) -> Bool {
        !floats || hovering || holdsSelection
    }

    static func holdsSelection(_ selection: SidebarItem?, alias: String) -> Bool {
        switch selection {
        case let .session(selected, _): return selected == alias
        case .localSession: return alias == Workspace.local.alias
        default: return false
        }
    }
}

/// Tells its content whether the pointer is over it.
private struct GroupHover<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var hovering = false

    var body: some View {
        content(hovering).onHover { hovering = $0 }
    }
}

/// What a workspace's header says about its sessions: how many wait for
/// an answer, or how many work when none waits.
struct SidebarNeed: Equatable {
    let count: Int
    let asking: Bool
    /// Both counts, for a header that shows one mark for each.
    let waiting: Int
    let running: Int

    init?(asking: Int, running: Int) {
        guard asking > 0 || running > 0 else { return nil }
        count = asking > 0 ? asking : running
        self.asking = asking > 0
        waiting = asking
        self.running = running
    }
}

/// A workspace's name in its group header: a click folds its sessions away
/// or brings them back. The chevron shows on hover and while folded; the
/// count shows only while folded, where the rows it stands for are not.
private struct WorkspaceGroupTitle: View {
    @Environment(\.dmMetrics) private var m
    let title: String
    let collapsed: Bool
    let count: Int
    let disabled: Bool
    var need: SidebarNeed?
    /// A project's glyph, in place of a workspace's initial.
    var systemImage: String?
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        HStack(spacing: floats ? m.space.sm : m.space.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.dm(11, weight: .semibold))
                    .foregroundStyle(Color.dmMuted)
                    .frame(width: floats ? m.size(DMHitSize.compact).width : nil)
            } else if floats {
                DMInitialTile(name: title)
            }
            Text(title)
                .font(.dm(floats ? 12 : 11, weight: .semibold))
                .foregroundStyle(floats ? Color.dmRowText : Color.dmMuted)
            if floats, let need {
                if need.waiting > 0 { mark(need.waiting, Color.dmCaution, "\(need.waiting) waiting for you") }
                if need.running > 0 { mark(need.running, Color.dmInfo, "\(need.running) running") }
            }
            if collapsed {
                Text(verbatim: WorkspaceCollapse.countLabel(count))
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted.opacity(0.7))
            }
            Image(systemName: "chevron.right")
                .font(.dm(8, weight: .bold))
                .foregroundStyle(Color.dmMuted.opacity(0.7))
                .rotationEffect(.degrees(collapsed ? 0 : 90))
                .opacity(hovering || collapsed ? 1 : 0)
        }
        .opacity(disabled ? 0.5 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: toggle)
        .animation(.easeOut(duration: 0.12), value: collapsed)
        .dmHelp(collapsed ? "Show the sessions" : "Hide the sessions")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(collapsed ? "collapsed, \(WorkspaceCollapse.countLabel(count)) sessions" : "expanded")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }

    private func mark(_ count: Int, _ tint: Color, _ help: String) -> some View {
        Text(verbatim: "\(count)")
            .font(.dm(10.5, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, m.pt(6))
            .frame(height: m.pt(16))
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
            .help(help)
    }
}

/// The slot before a session's name, a terminal when no harness runs in
/// it, so every name in the list starts at the same place.
private struct SidebarHarnessIcon: View {
    @Environment(\.dmMetrics) private var m
    let icon: HarnessIcon?
    let showsTerminal: Bool
    let help: String?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon.image)
                    .renderingMode(icon.isTemplate ? .template : .original)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .foregroundStyle(Color.dmRowText)
                    .help(help ?? "")
            } else if showsTerminal {
                Image(systemName: "apple.terminal")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.dmRowText)
                    .help("A terminal session")
            } else {
                Color.clear
            }
        }
        .frame(width: m.pt(DMIconSize.sessionGlyph), height: m.pt(DMIconSize.sessionGlyph))
    }
}

private extension View {
    /// Makes a sidebar header or row both a drag source and a drop target.
    /// The order changes while the pointer moves, so the rows open up under
    /// it; the drop itself only ends the drag.
    @ViewBuilder
    func sidebarDraggable(
        _ item: SidebarDragItem, dragging: Binding<SidebarDragItem?>, model: AppModel, enabled: Bool = true
    ) -> some View {
        if enabled {
            onDrag {
                dragging.wrappedValue = item
                return NSItemProvider(object: item.token as NSString)
            }
            .onDrop(of: [.plainText], delegate: SidebarDropDelegate(target: item, dragging: dragging, model: model))
        } else {
            self
        }
    }
}

private struct SidebarDropDelegate: DropDelegate {
    let target: SidebarDragItem
    @Binding var dragging: SidebarDragItem?
    let model: AppModel

    private var action: SidebarDrop.Action? {
        dragging.map { SidebarDrop.action(dragging: $0, over: target) }
    }

    func validateDrop(info: DropInfo) -> Bool {
        action != nil
    }

    func dropEntered(info: DropInfo) {
        guard let dragging else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            _ = model.moveInSidebar(dragging, over: target)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let action else { return nil }
        return DropProposal(operation: action == .refuse ? .forbidden : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { dragging = nil }
        return action.map { $0 != .refuse } ?? false
    }
}
