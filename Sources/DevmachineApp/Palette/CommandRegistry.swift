import Foundation
import DevmachineCore

/// Every command ⌘K can run: a fixed set, each with the condition that makes
/// it available, plus the ones generated from the workspaces, sessions and
/// machines the app knows right now.
enum CommandRegistry {
    static let docsURL = URL(string: "https://mydevmachine.sh")!

    struct Entry {
        let command: PaletteCommand
        var isAvailable: (PaletteContext) -> Bool = { _ in true }
    }

    static func commands(in context: PaletteContext) -> [PaletteCommand] {
        fixed(context).filter { $0.isAvailable(context) }.map(\.command)
            + sessionCommands(context)
            + workspaceCommands(context)
            + previewCommands(context)
            + machineCommands(context)
            + chatCommands(context)
            + detachedCommands(context)
            + homePageCommands(context)
            + appCommands(context)
            + logCommands(context)
            + settingsCommands()
    }

    /// One "Go to" per Home that is not on screen (only once there is more
    /// than one), and New Home.
    static func homePageCommands(_ context: PaletteContext) -> [PaletteCommand] {
        let keywords = ["home", "page", "dashboard", "desktop", "board", "panel"]
        let others = context.homePages.count > 1 ? context.homePages.filter { $0 != context.currentHome } : []
        return others.map { page in
            PaletteCommand(
                id: "go.home-page." + page.id, title: "Home: \(page.title)", subtitle: "", category: .goTo,
                systemImage: "house", keywords: keywords, action: .showHome(page))
        } + [PaletteCommand(
            id: "action.new-home", title: "New Home…", subtitle: "another page of widgets", category: .action,
            systemImage: "plus.rectangle.on.rectangle", keywords: keywords + ["new", "add"], action: .newHome)]
    }

    /// One "Go to" per app, on the rail or not: an app with `rail: false`
    /// opens only from here.
    static func appCommands(_ context: PaletteContext) -> [PaletteCommand] {
        context.apps.map { app in
            PaletteCommand(
                id: "go.app." + app.id, title: app.title, subtitle: app.sourceLabel, category: .goTo,
                systemImage: AppPlaces.fallbackSymbol(for: app), keywords: ["app", "site", "web", "page", app.id],
                action: .openApp(app.id))
        } + [PaletteCommand(
            id: "action.add-app", title: "Add App\u{2026}", subtitle: "a site or a board in the sidebar", category: .action,
            systemImage: "plus.app", keywords: ["app", "site", "web", "sidebar", "rail", "new", "add", "browser"],
            action: .addApp)]
    }

    /// Open or bring back each place that can live in its own window; the
    /// move only while that window exists.
    static func detachedCommands(_ context: PaletteContext) -> [PaletteCommand] {
        DetachedPlace.allCases.flatMap { place -> [PaletteCommand] in
            let detached = context.detached.contains(place)
            let keywords = ["window", "detach", "display", "screen", "monitor", "pop out", place.rawValue]
            let toggle = PaletteCommand(
                id: "action.detach." + place.rawValue,
                title: detached ? place.bringBackTitle : place.openTitle, subtitle: "", category: .action,
                systemImage: "macwindow.on.rectangle", keywords: keywords, action: .toggleDetached(place))
            guard detached else { return [toggle] }
            return [toggle, PaletteCommand(
                id: "action.detach-move." + place.rawValue, title: place.moveTitle, subtitle: "",
                category: .action, systemImage: "rectangle.on.rectangle", keywords: keywords,
                action: .moveDetached(place))]
        }
    }

    private static let logKeywords = ["logs", "log", "debug", "diagnostics", "support", "bug", "report", "help"]

    /// The same five as Help > Logs; the CLI's log and history only once
    /// they are on disk.
    static func logCommands(_ context: PaletteContext) -> [PaletteCommand] {
        let commands: [(LogAction, String, String, Bool)] = [
            (.openAppLog, "doc.text", "app.log", true),
            (.openCLILog, "terminal", "devmachine.log", context.cliLogExists),
            (.openHistory, "clock.arrow.circlepath", "history.log", context.historyExists),
            (.showInFinder, "folder", "~/Library/Logs/Devmachine", true),
            (.saveAll, "archivebox", "a zip on the Desktop", true),
        ]
        return commands.filter(\.3).map { action, image, subtitle, _ in
            PaletteCommand(
                id: "action.logs." + action.rawValue, title: action.title(), subtitle: subtitle,
                category: .action, systemImage: image, keywords: logKeywords, action: .logs(action))
        }
    }

    private static let chatKeywords = ["chat", "ask", "question", "conversation", "claude", "codex"]

    /// New chat (where Settings → Chats says), New chat in each other
    /// workspace, every chat by title, and the two modes.
    static func chatCommands(_ context: PaletteContext) -> [PaletteCommand] {
        let settings = context.chatSettings
        let defaultPlace = context.chatConfig.defaultPlace(workspaces: context.chatWorkspaces)
        func harness(for place: ChatPlace) -> HarnessID {
            ChatGrouping.sorted(context.chats).first { $0.place == place && settings.harnesses.contains($0.harness) }?
                .harness ?? (settings.harnesses.contains(context.chatConfig.harness)
                    ? context.chatConfig.harness : settings.harnesses[0])
        }
        var commands = [
            PaletteCommand(
                id: "action.new-chat", title: "New chat", subtitle: ChatPlaceLabel.title(defaultPlace),
                category: .action, systemImage: "square.and.pencil", shortcut: settings.hotkey?.display,
                keywords: chatKeywords, action: .newChat(place: nil, harness: nil)),
        ]
        let places = context.chatWorkspaces.map(ChatPlace.workspace) + [.local]
        for place in places where place != defaultPlace {
            let name = ChatPlaceLabel.title(place)
            let chosen = harness(for: place)
            commands.append(PaletteCommand(
                id: "action.new-chat." + (place.workspaceName ?? "local"),
                title: place == .local ? "New chat on This Mac" : "New chat in \(name)",
                subtitle: ChatHarness.title(chosen), category: .action, systemImage: "square.and.pencil",
                keywords: chatKeywords + [name], action: .newChat(place: place, harness: chosen)))
        }
        commands += ChatGrouping.sorted(context.chats).map { chat in
            PaletteCommand(
                id: "chat." + chat.id, title: chat.title, subtitle: ChatPlaceLabel.title(chat.place),
                category: .chats, systemImage: "bubble.left", keywords: chatKeywords + [ChatHarness.title(chat.harness)],
                harness: chat.harness, action: .openChat(id: chat.id))
        }
        commands.append(PaletteCommand(
            id: "go.chats", title: "Chats", subtitle: "switch to Chats", category: .goTo,
            systemImage: "bubble.left.and.bubble.right", shortcut: "⌘2",
            keywords: chatKeywords + ["chats", "switch", "mode"],
            action: .showChats))
        commands.append(PaletteCommand(
            id: "go.code", title: "Code", subtitle: "switch to Code", category: .goTo,
            systemImage: "chevron.left.forwardslash.chevron.right", shortcut: "⌘1",
            keywords: ["code", "sessions", "terminal", "workspaces", "switch", "mode"], action: .showCode))
        return commands
    }

    private static let subdomainKeywords = ["dns", "domains", "subdomains", "caddy", "sites", "apps", "expose", "https", "publish"]
    private static let workspaceKeywords = ["workspace", "account", "linux user", "packages", "sync"]
    private static let statsKeywords = ["ram", "memory", "disk", "cpu", "load", "containers", "usage"]

    private static func fixed(_ context: PaletteContext) -> [Entry] {
        let operatorSession = context.localSessions.first { $0.handle == Workspace.operatorSession }
        let publishWorkspace = context.currentWorkspace.flatMap { $0.isLocal ? nil : $0 }
        return [
            Entry(command: PaletteCommand(
                id: "go.home", title: "Home", subtitle: "", category: .goTo,
                systemImage: "house", shortcut: "⌘0", keywords: ["dashboard", "start"],
                action: .goHome)),
            Entry(command: PaletteCommand(
                id: "go.stats", title: "Stats", subtitle: "", category: .goTo,
                systemImage: "chart.bar", keywords: statsKeywords, action: .showPage(.stats))),
            Entry(command: PaletteCommand(
                id: "go.focus", title: SidebarNav.allInOneTitle, subtitle: "what your coding agents ask", category: .goTo,
                systemImage: SidebarNav.allInOneImage,
                keywords: ["focus", "agents", "questions", "waiting", "attention", "inbox", "answer", "claude"],
                action: .showPage(.focus))),
            Entry(command: PaletteCommand(
                id: "go.scheduled", title: "Schedule", subtitle: "switch to Schedule", category: .goTo,
                systemImage: "clock", shortcut: "⌘3",
                keywords: ["scheduled", "cron", "timer", "routine", "tasks", "recurring", "switch", "mode"],
                action: .showPage(.scheduled))),
            Entry(
                command: PaletteCommand(
                    id: "go.subdomains", title: "Publish", subtitle: "", category: .goTo,
                    systemImage: "globe", keywords: subdomainKeywords, action: .showPage(.subdomains)),
                isAvailable: { $0.hasCaddyMachine }),
            Entry(command: PaletteCommand(
                id: "go.settings", title: "Settings", subtitle: "", category: .goTo,
                systemImage: "gearshape", shortcut: "⌘,",
                keywords: ["prefs", "preferences", "config", "options"],
                action: .openSettings(.general))),
            Entry(command: PaletteCommand(
                id: "go.health", title: "Health", subtitle: "Settings", category: .goTo,
                systemImage: "stethoscope", keywords: ["doctor", "check", "status"],
                action: .openSettings(.healthCheck))),
            Entry(command: PaletteCommand(
                id: "go.shortcuts", title: "Keyboard shortcuts", subtitle: "", category: .goTo,
                systemImage: "keyboard", shortcut: "⌘?", keywords: ["keys", "hotkeys", "help"],
                action: .showShortcuts)),
            Entry(
                command: PaletteCommand(
                    id: "go.operator", title: "Operator session", subtitle: Workspace.local.name,
                    category: .goTo, systemImage: "person.crop.square", keywords: ["ops", "local"],
                    action: .openSession(.localSession(
                        name: Workspace.operatorSession, path: operatorSession?.path ?? NSHomeDirectory()))),
                isAvailable: { _ in operatorSession != nil }),
            Entry(command: PaletteCommand(
                id: "go.workspaces", title: "Workspaces…", subtitle: "", category: .goTo,
                systemImage: "square.grid.2x2", keywords: workspaceKeywords, action: .openSettings(.workspaces))),
            Entry(command: PaletteCommand(
                id: "action.new-workspace", title: "New workspace…", subtitle: "", category: .action,
                systemImage: "person.crop.square.badge.plus", keywords: workspaceKeywords + ["create", "add"],
                action: .newWorkspace)),
            Entry(command: PaletteCommand(
                id: "action.add-machine", title: "Add a machine…", subtitle: "", category: .action,
                systemImage: "server.rack", keywords: ["server", "vps", "machine", "lima", "local", "setup", "new"],
                action: .showPage(.addMachine))),
            Entry(command: PaletteCommand(
                id: "action.new-session", title: "New session…", subtitle: "", category: .action,
                systemImage: "plus.rectangle", shortcut: "⌘N", keywords: ["create", "open", "terminal"],
                action: .newQuickSession)),
            Entry(
                command: PaletteCommand(
                    id: "action.send-file", title: "Send file to current session…", subtitle: "",
                    category: .action, systemImage: "arrow.up.doc",
                    keywords: ["upload", "attach", "image", "scp", "paste", "drop", "drag"],
                    action: .sendFile(context.currentTerminal ?? .local(session: "", path: ""))),
                isAvailable: { $0.currentTerminal != nil }),
            Entry(
                command: PaletteCommand(
                    id: "action.end-session", title: "End session…", subtitle: "",
                    category: .action, systemImage: "xmark.rectangle", shortcut: "⌘W",
                    keywords: ["kill", "close", "stop", "delete", "remove", "quit"],
                    action: .endSession),
                isAvailable: { $0.endableSession != nil }),
            Entry(
                command: PaletteCommand(
                    id: "action.find-file", title: "Find file…", subtitle: "", category: .action,
                    systemImage: "doc.text.magnifyingglass", shortcut: "⌘P",
                    keywords: ["search", "open", "files"], action: .findFile),
                isAvailable: { $0.currentTerminal != nil }),
            Entry(
                command: PaletteCommand(
                    id: "action.publish-port", title: "Publish a port…",
                    subtitle: publishWorkspace?.name ?? "", category: .action,
                    systemImage: "network", keywords: subdomainKeywords + ["port"],
                    action: .publishPort(workspace: publishWorkspace?.name ?? "")),
                isAvailable: { $0.hasCaddyMachine && publishWorkspace != nil }),
            Entry(
                command: PaletteCommand(
                    id: "action.add-subdomain", title: "Add app…",
                    subtitle: context.subdomainsMachine ?? "", category: .action,
                    systemImage: "plus.circle", keywords: subdomainKeywords,
                    action: .addSubdomain(machine: context.subdomainsMachine)),
                isAvailable: { $0.hasCaddyMachine && !$0.machines.isEmpty }),
            Entry(command: PaletteCommand(
                id: "action.add-widget", title: "Add a widget to Home…", subtitle: "", category: .action,
                systemImage: "square.grid.2x2", keywords: ["widget", "home", "dashboard", "board", "canvas"],
                action: .addWidget)),
            Entry(
                command: PaletteCommand(
                    id: "action.open-preview", title: "Open preview…", subtitle: "",
                    category: .action, systemImage: "safari", keywords: previewKeywords,
                    action: .openPreviewField),
                isAvailable: { $0.currentTerminal != nil }),
            Entry(command: PaletteCommand(
                id: "action.refresh", title: "Refresh", subtitle: "Current screen", category: .action,
                systemImage: "arrow.clockwise", keywords: ["reload", "update"], action: .refresh)),
            Entry(command: PaletteCommand(
                id: "action.toggle-sidebar", title: "Toggle sidebar", subtitle: "",
                category: .action, systemImage: "sidebar.left", shortcut: "⌘B",
                keywords: ["hide", "show", "panel", "workspaces"], action: .toggleSidebar)),
            Entry(command: PaletteCommand(
                id: "action.toggle-context", title: "Toggle context panel", subtitle: "",
                category: .action, systemImage: "sidebar.right", shortcut: "⌘J",
                keywords: ["hide", "show", "panel", "context sidebar", "git", "files", "preview", "chat"], action: .toggleContext)),
            Entry(command: PaletteCommand(
                id: "action.back", title: "Back", subtitle: "", category: .action,
                systemImage: "chevron.left", shortcut: "⇧⌘←", keywords: ["previous", "history"],
                action: .back)),
            Entry(command: PaletteCommand(
                id: "action.forward", title: "Forward", subtitle: "", category: .action,
                systemImage: "chevron.right", shortcut: "⇧⌘→", keywords: ["next", "history"],
                action: .forward)),
            Entry(command: PaletteCommand(
                id: "action.previous-session", title: "Previous session", subtitle: "",
                category: .action, systemImage: "arrow.up", shortcut: "⇧⌘↑", action: .previousSession)),
            Entry(command: PaletteCommand(
                id: "action.next-session", title: "Next session", subtitle: "",
                category: .action, systemImage: "arrow.down", shortcut: "⇧⌘↓", action: .nextSession)),
            Entry(
                command: PaletteCommand(
                    id: "action.maximize", title: "Maximize pane", subtitle: "", category: .action,
                    systemImage: "arrow.up.left.and.arrow.down.right", shortcut: "⇧⌘↩",
                    keywords: ["grid", "session grid", "stack", "zoom"], action: .maximizePane),
                isAvailable: { context in
                    if case .sessionGrid = context.activePage { return true }
                    return context.currentTerminal != nil
                }),
            Entry(command: PaletteCommand(
                id: "action.pick-color", title: "Pick a color from the screen", subtitle: "Copies its hex",
                category: .action, systemImage: "eyedropper",
                keywords: ["color", "colour", "eyedropper", "picker", "hex", "sample"], action: .pickColor)),
            Entry(command: PaletteCommand(
                id: "action.docs", title: "Open docs", subtitle: "mydevmachine.sh", category: .action,
                systemImage: "book", keywords: ["help", "manual", "documentation", "website"],
                action: .openURL(docsURL))),
            Entry(command: PaletteCommand(
                id: "action.check-updates", title: "Check for Updates…", subtitle: "Devmachine",
                category: .action, systemImage: "arrow.down.circle",
                keywords: ["update", "upgrade", "version", "release", "new"], action: .checkForUpdates)),
            Entry(
                command: PaletteCommand(
                    id: "action.update-cli", title: "Update the devmachine CLI",
                    subtitle: context.cliUpdate.map { "\($0.installed) installed" } ?? "",
                    category: .action, systemImage: "terminal",
                    keywords: ["upgrade", "version", "brew", "cli", "release"],
                    badgeText: context.cliUpdate?.latest.description, action: .openSettings(.about)),
                isAvailable: { $0.cliUpdate != nil }),
            Entry(command: PaletteCommand(
                id: "action.quit", title: "Quit Devmachine", subtitle: "", category: .action,
                systemImage: "power", shortcut: "⌘Q", keywords: ["exit", "close"], action: .quit)),
        ]
    }

    private static func sessionCommands(_ context: PaletteContext) -> [PaletteCommand] {
        context.sessions.flatMap { item -> [PaletteCommand] in
            var commands = [PaletteCommand(
                id: "session.\(item.id)", title: item.title, subtitle: item.subtitle,
                category: .session, systemImage: "terminal", keywords: ["switch", "jump"],
                badges: item.badges, action: .openSession(item.target))]
            // A session on this Mac runs under zmx, not tmux on a machine, so
            // only a workspace's session can be shared.
            if case let .session(alias, name) = item.target {
                commands.append(PaletteCommand(
                    id: "session.share.\(item.id)", title: "Share \(name)…", subtitle: item.subtitle,
                    category: .session, systemImage: "person.2",
                    keywords: ["share", "invite", "guest", "pair", "link", "watch"],
                    action: .shareSession(SessionRef(alias: alias, name: name))))
            }
            return commands
        }
    }

    private static func workspaceCommands(_ context: PaletteContext) -> [PaletteCommand] {
        (context.workspaces + [.local]).flatMap { workspace in
            workspaceCommands(workspace, context: context)
        }
    }

    private static func workspaceCommands(_ workspace: Workspace, context: PaletteContext) -> [PaletteCommand] {
        let alias = workspace.alias
        let prefix = "ws.\(alias)"
        let keywords = [workspace.name, "workspace"]
        let options = workspace.isLocal ? context.localLaunchOptions ?? context.launchOptions : context.launchOptions
        var commands = options.map { option in
            PaletteCommand(
                id: "\(prefix).new.\(option.id)", title: "New \(option.title) session",
                subtitle: workspace.name, category: .workspace, systemImage: option.systemImage,
                keywords: keywords + ["new", "start", "create", option.shortTitle],
                action: .newSession(alias: alias, choice: option.choice))
        }
        commands += (context.savedCommands[alias] ?? []).map { command in
            PaletteCommand(
                id: "\(prefix).run.\(command)", title: "Run \(command)", subtitle: workspace.name,
                category: .workspace, systemImage: "chevron.forward.square",
                keywords: keywords + ["new", "session", "command", "saved"],
                action: .runSavedCommand(alias: alias, command: command))
        }
        commands.append(PaletteCommand(
            id: "\(prefix).custom", title: "Custom command…", subtitle: workspace.name,
            category: .workspace, systemImage: "square.and.pencil",
            keywords: keywords + ["new", "session", "run", "type"], action: .customCommand(alias: alias)))
        commands.append(PaletteCommand(
            id: "\(prefix).home", title: "Open session grid", subtitle: workspace.name,
            category: .workspace, systemImage: "rectangle.grid.2x2",
            keywords: keywords + ["grid", "session grid", "stack", "home", "workspace home", "all sessions"], action: .openSessionGrid(alias: alias)))
        if workspace.isLocal {
            commands += context.localSessions.map { session in
                PaletteCommand(
                    id: "\(prefix).reveal.\(session.handle)", title: "Reveal \(session.name) in Finder",
                    subtitle: workspace.name, category: .workspace, systemImage: "folder",
                    keywords: keywords + ["finder", "folder", "show"],
                    action: .revealInFinder(path: session.path))
            }
        } else {
            commands.append(PaletteCommand(
                id: "\(prefix).named", title: "New named session…", subtitle: workspace.name,
                category: .workspace, systemImage: "plus.rectangle",
                keywords: keywords + ["new", "create", "session"], action: .newNamedSession(alias: alias)))
            commands.append(PaletteCommand(
                id: "\(prefix).files", title: "Browse files…", subtitle: workspace.name,
                category: .workspace, systemImage: "folder",
                keywords: keywords + ["browse", "upload", "download"], action: .openFiles(alias: alias)))
            if context.hasCaddyMachine {
                commands.append(PaletteCommand(
                    id: "\(prefix).publish", title: "Publish a port…", subtitle: workspace.name,
                    category: .workspace, systemImage: "network",
                    keywords: keywords + subdomainKeywords + ["port"],
                    action: .publishPort(workspace: workspace.name)))
            }
        }
        return commands
    }

    private static let previewKeywords = ["browser", "web", "localhost", "dev server", "port", "tunnel", "open"]

    private static func previewCommands(_ context: PaletteContext) -> [PaletteCommand] {
        context.previewTargets.flatMap { group -> [PaletteCommand] in
            let name: String
            switch group.place {
            case .thisMac: name = "This Mac"
            case let .workspace(workspace): name = workspace
            }
            return group.targets.map { target in
                switch target.kind {
                case let .port(port):
                    return PaletteCommand(
                        id: "preview.\(group.place.key).port.\(port)", title: "Preview \(name) port \(port)",
                        subtitle: target.label, category: .workspace, systemImage: "play.display",
                        keywords: previewKeywords + [name, target.label],
                        action: .preview(PreviewRequest(place: group.place, input: .port(port, path: ""))))
                case let .site(host):
                    return PaletteCommand(
                        id: "preview.\(group.place.key).site.\(host)", title: "Preview \(host)",
                        subtitle: name, category: .workspace, systemImage: "globe",
                        keywords: previewKeywords + [name, "site", "https"],
                        action: .preview(PreviewRequest(
                            place: group.place, input: .url(target.siteURL ?? URL(string: "https://\(host)")!))))
                }
            }
        }
    }

    private static func machineCommands(_ context: PaletteContext) -> [PaletteCommand] {
        var commands = context.machines.flatMap { machine -> [PaletteCommand] in
            var list = [PaletteCommand(
                id: "machine.\(machine).stats", title: "Stats for \(machine)", subtitle: "",
                category: .machine, systemImage: "chart.bar", keywords: [machine] + statsKeywords,
                action: .stats(machine: machine))]
            list.append(PaletteCommand(
                id: "machine.\(machine).host-key", title: "Check SSH host key for \(machine)", subtitle: "",
                category: .machine, systemImage: "key", keywords: [machine, "ssh", "host key", "fingerprint", "trust"],
                action: .hostKey(machine: machine)))
            if context.hasCaddyMachine {
                list.append(PaletteCommand(
                    id: "machine.\(machine).subdomains", title: "Publish on \(machine)",
                    subtitle: "", category: .machine, systemImage: "globe",
                    keywords: [machine] + subdomainKeywords, action: .subdomains(machine: machine)))
                list.append(PaletteCommand(
                    id: "machine.\(machine).add-subdomain", title: "Add app on \(machine)…",
                    subtitle: "", category: .machine, systemImage: "plus.circle",
                    keywords: [machine] + subdomainKeywords, action: .addSubdomain(machine: machine)))
            }
            return list
        }
        commands.append(PaletteCommand(
            id: "machine.health", title: "Run health check", subtitle: "Every machine",
            category: .machine, systemImage: "stethoscope", keywords: ["doctor", "check", "status"],
            action: .runHealthCheck))
        return commands
    }

    private static func settingsCommands() -> [PaletteCommand] {
        SettingsSection.allCases.map { section in
            PaletteCommand(
                id: "settings.\(section.rawValue)", title: section.title, subtitle: "Settings",
                category: .settings, systemImage: section.systemImage,
                keywords: ["settings", "prefs", "preferences", section.subtitle],
                action: .openSettings(section))
        }
    }
}
