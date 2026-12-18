import SwiftUI
import AppKit
import DevmachineCore

/// The panes of Settings. One column held every field before, which made a
/// change to the font size a scroll past every wallpaper.
enum SettingsSection: String, CaseIterable {
    case general, machines, workspaces, packages, hub, dnsProviders, harnesses, chats, shares, appearance, healthCheck, about

    var title: String {
        switch self {
        case .general: return "General"
        case .machines: return "Machines"
        case .workspaces: return "Workspaces"
        case .hub: return "Hub"
        case .packages: return "Packages"
        case .dnsProviders: return "DNS providers"
        case .harnesses: return "Coding agents"
        case .chats: return "Chats"
        case .shares: return "Shares"
        case .appearance: return "Appearance"
        case .healthCheck: return "Health check"
        case .about: return "About"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "The devmachine configuration this app reads, your domain, ssh, previews and logging."
        case .machines: return "The servers and local machines in the devmachine configuration."
        case .workspaces: return "Every workspace by machine: which ones the app reaches, and new, edit, forget or destroy."
        case .hub: return "The hubs that answer for your network, and the sentinel on each machine."
        case .packages: return "Browse the catalog, and add or remove packages on a machine or workspace."
        case .dnsProviders: return "Which registrar answers for your domain names, per machine, and the tokens they use."
        case .harnesses: return "Choose what new sessions start with."
        case .chats: return "Quick questions to Claude or Codex, apart from your coding sessions."
        case .shares: return "Sessions this Mac shared: who can still join, and until when."
        case .appearance: return "The theme, the size of the interface, the wallpaper, and how a terminal looks."
        case .healthCheck: return "Checks that this Mac, the devmachine CLI and your machines work together. It runs devmachine doctor."
        case .about: return "This app's version and updates, and the devmachine CLI's."
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .machines: return "server.rack"
        case .workspaces: return "square.grid.2x2"
        case .hub: return "point.3.connected.trianglepath.dotted"
        case .packages: return "shippingbox"
        case .dnsProviders: return "globe"
        case .harnesses: return "sparkles"
        case .chats: return "bubble.left.and.bubble.right"
        case .shares: return "person.2"
        case .appearance: return "photo"
        case .healthCheck: return "stethoscope"
        case .about: return "info.circle"
        }
    }

    /// Every field that can fail validation lives in General, so that is the
    /// pane the rail marks when something is wrong.
    var showsValidation: Bool { self == .general }
}

private enum LaunchChoiceTag: Hashable {
    case terminal
    case harness(HarnessID)
    case custom(String)
    case typing

    init(_ choice: SessionLaunchChoice) {
        switch choice {
        case .terminal:
            self = .terminal
        case let .harness(id):
            self = .harness(id)
        case let .custom(raw):
            self = CustomSessionCommand.normalized(raw).map(LaunchChoiceTag.custom) ?? .typing
        }
    }

    func choice(replacing current: SessionLaunchChoice) -> SessionLaunchChoice {
        switch self {
        case .terminal:
            return .terminal
        case let .harness(id):
            return .harness(id)
        case let .custom(command):
            return .custom(command)
        case .typing:
            if case .custom = current { return current }
            return .custom("")
        }
    }
}

struct SetupPage: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settingsStore: SettingsStore
    @EnvironmentObject var wallpapers: WallpaperStore
    @EnvironmentObject var savedCommands: RecentCommandStore
    @Environment(\.harnessSettingsFacade) private var harnessSettingsFacade
    @ObservedObject private var machinesStore = MachinesStore.shared
    @ObservedObject private var form: SettingsPageDraft

    @State private var confirmsHomeReset = false
    @State private var homeResetError: String?
    @State private var confirmsStackReset: String?
    @State private var stackResetErrors: [String: String] = [:]
    /// Bumped once the CLIs on this Mac were looked up again, to redraw
    /// what depends on them.
    @State private var cliAvailabilityRead = 0

    private var draft: AppSettings {
        AppSettings(
            opsRepoPath: form.opsRepoPath.trimmingCharacters(in: .whitespaces),
            hostAlias: form.hostAlias.trimmingCharacters(in: .whitespaces),
            publicIP: form.publicIP.trimmingCharacters(in: .whitespaces),
            baseDomain: form.baseDomain.trimmingCharacters(in: .whitespaces),
            sshAgentSocket: form.sshAgentSocket.trimmingCharacters(in: .whitespaces),
            wallpaper: form.wallpaper,
            terminalOpacity: form.terminalOpacity,
            terminalFontSize: form.terminalFontSize,
            uiFontScale: form.uiFontScale,
            theme: form.appTheme,
            keptTerminals: form.keptTerminals,
            debugLogging: form.debugLogging,
            remoteTerminalMode: form.remoteTerminalMode,
            copyOnSelect: form.copyOnSelect,
            showsHarnessIcons: form.showsHarnessIcons,
            showsBusySpinner: form.showsBusySpinner,
            showsBranch: form.showsBranch,
            showsSessionAge: form.showsSessionAge,
            showsAttention: form.showsAttention,
            harnessIconStyle: form.harnessIconStyle,
            showsSessionTabs: form.showsSessionTabs,
            floatingPanels: form.floatingPanels,
            sidebarGrouping: form.sidebarGrouping,
            hiddenWorkspaces: form.hiddenWorkspaces,
            autoConnectWorkspaces: settingsStore.settings?.autoConnectWorkspaces ?? [],
            enabledHarnesses: form.enabledHarnesses,
            localSessionProgram: form.localSessionProgram,
            remoteSessionProgram: form.remoteSessionProgram,
            workspaceSessionPrograms: form.workspaceSessionPrograms,
            linkOpening: form.linkOpening,
            operatorProgram: form.operatorProgram,
            operatorSessionEnabled: form.operatorSessionEnabled,
            pullRequestsEnabled: form.pullRequestsEnabled,
            chats: form.chats
        )
    }

    private var issues: [SettingsIssue] { Self.issues(for: draft, cliConfigDirectory: model.detected.opsRepoPath) }

    /// The demo's folder and CLI are invented, so they are never looked up on
    /// this Mac: a screenshot must not warn about the owner's own disk.
    static func issues(
        for draft: AppSettings, cliConfigDirectory: String? = nil, demo: Bool = DemoMode.isActive
    ) -> [SettingsIssue] {
        guard !demo else {
            let remedy = DemoSnapshots.settingsIssueRemedy
            return AppSettings.validate(
                draft, fileExists: { remedy != .runSetup || !$0.hasSuffix(AppSettings.opsRepoMarker) },
                cliExecutableFound: remedy != .installCLI)
        }
        return AppSettings.validate(
            draft, cliExecutableFound: (try? DevmachineCLI.resolve()) != nil, cliConfigDirectory: cliConfigDirectory)
    }

    private var notices: [SettingsNotice] {
        Self.notices(for: draft, cliConfigDirectory: model.detected.opsRepoPath)
    }

    static func notices(
        for draft: AppSettings, cliConfigDirectory: String? = nil, demo: Bool = DemoMode.isActive
    ) -> [SettingsNotice] {
        guard !demo else {
            guard DemoSnapshots.settingsNoMachine else { return [] }
            return AppSettings.notices(draft, fileExists: { _ in false }, cliConfigDirectory: draft.opsRepoPath)
        }
        return AppSettings.notices(
            draft, cliExecutableFound: (try? DevmachineCLI.resolve()) != nil, cliConfigDirectory: cliConfigDirectory)
    }

    private var isFirstRun: Bool { !settingsStore.isConfigured }

    /// `form` comes from `SettingsStore.settingsPageDraft(initialSection:)`,
    /// which outlives the window rebuild a font size preview makes.
    init(form: SettingsPageDraft) {
        self.form = form
    }

    /// A central page like any other, with the sidebar beside it: Settings →
    /// Machines → Add a machine stays one place instead of a window over the app.
    var body: some View {
        card
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.dmContentBg)
            .onAppear {
                if !form.isLoaded {
                    load()
                    form.isLoaded = true
                }
                openRequestedSection()
            }
            .task {
                // The CLI may have been installed or set up since launch.
                await model.refreshDetected()
                fillFromDetected()
            }
            .task {
                let facade = harnessSettingsFacade
                await Task.detached { facade.refreshAvailability() }.value
                cliAvailabilityRead += 1
            }
            .onChange(of: model.requestedSettingsSection) { _, _ in openRequestedSection() }
            .onChange(of: form.section) { _, next in if next != .packages { form.packagesPage = nil } }
    }

    private func openRequestedSection() {
        if let page = PackagesPageState.requested(
            machine: model.requestedPackagesMachine, workspace: model.requestedPackagesWorkspace
        ) {
            form.packagesPage = page
            model.requestedPackagesMachine = nil
            model.requestedPackagesWorkspace = nil
        }
        guard let requested = model.requestedSettingsSection else { return }
        form.section = requested
        model.requestedSettingsSection = nil
    }

    private var card: some View {
        HStack(spacing: 0) {
            rail
                .background(Color.dmBand)
            VStack(spacing: 0) {
                sectionBody
                if Self.showsFooter(for: form.section, floating: floats) { footer }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .dmThemed()
    }

    /// The list of sections. Everything used to be one column, so a change to
    /// the font size meant scrolling past every wallpaper.
    private var rail: some View {
        VStack(alignment: .leading, spacing: m.space.xxs) {
            VStack(alignment: .leading, spacing: m.pt(3)) {
                Text(isFirstRun ? "Welcome" : "Settings")
                    .font(.dm(18, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                Text(isFirstRun ? "Tell the app where the host is." : "Devmachine")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmInk.opacity(0.5))
            }
            .padding(.horizontal, m.pt(14))
            .padding(.top, m.pt(18))
            .padding(.bottom, m.pt(14))

            ForEach(SettingsSection.allCases, id: \.self) { item in
                railRow(item)
            }
            Spacer(minLength: 0)
        }
        .frame(width: m.pt(208))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func railRow(_ item: SettingsSection) -> some View {
        let selected = form.section == item
        let broken = item.showsValidation && !issues.isEmpty
        return HStack(spacing: m.space.md) {
            Image(systemName: item.systemImage)
                .font(.dm(11))
                .frame(width: m.pt(16))
                .foregroundStyle(selected ? Color.dmInk : Color.dmInk.opacity(0.6))
            Text(item.title)
                .font(.dm(12.5))
                .foregroundStyle(selected ? Color.dmInk : Color.dmInk.opacity(0.75))
            Spacer(minLength: m.space.xs)
            if broken {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.dm(10))
                    .foregroundStyle(Color.dmWarning)
            }
        }
        .padding(.horizontal, m.pt(10))
        .padding(.vertical, m.pt(7))
        .background(
            DMRowBackground(
                selected: selected, cornerRadius: DMRadius.control, style: .continuous,
                selectedColor: Color.dmInk.opacity(0.14)))
        .padding(.horizontal, m.space.md)
        .contentShape(Rectangle())
        .onTapGesture { form.section = item }
    }

    /// Packages scrolls its own rows so its Apply bar stays in view, and
    /// Workspaces so a flow's buttons stay at the bottom; every other
    /// section scrolls whole.
    @ViewBuilder
    private var sectionBody: some View {
        if form.section == .packages {
            VStack(alignment: .leading, spacing: m.pt(18)) {
                if !Self.drawsOwnHeader(.packages, floating: floats) { sectionTitle }
                PackagesSettingsView(page: form.packagesPage ?? DemoSnapshots.packagesInitialPage)
            }
            .padding(m.space.xxl)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if form.section == .workspaces {
            WorkspacesSettingsView(hiddenWorkspaces: form.hiddenWorkspaces, setActive: setWorkspaceActive)
                .padding(m.space.xxl)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: m.pt(18)) {
                    if !Self.drawsOwnHeader(form.section, floating: floats) { sectionTitle }
                    switch form.section {
                    case .general: generalBlock
                    case .machines: MachinesSettingsView()
                    case .workspaces: EmptyView()
                    case .hub: HubSettingsView()
                    case .packages: EmptyView()
                    case .dnsProviders: DNSProvidersSettingsView()
                    case .harnesses: harnessesBlock.task { await machinesStore.load() }
                    case .chats:
                        ChatsSettingsView(
                            chats: $form.chats, config: $form.chatConfig, workspaces: ChatStore.shared.workspaces)
                            .task {
                                await ChatStore.shared.loadConfig()
                                form.chatConfig = ChatStore.shared.config
                            }
                    case .shares: SharesSettingsView()
                    case .appearance: appearanceBlock
                    case .healthCheck: HealthCheckView()
                    case .about: UpdatesSettingsView()
                    }
                }
                .padding(m.space.xxl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var sectionTitle: some View {
        if floats {
            DMPageHeader(
                systemImage: form.section.systemImage, title: form.section.title, subtitle: form.section.subtitle
            ) {
                if form.section == .appearance {
                    DMButton("Reload", systemImage: "arrow.clockwise", variant: .outline) {
                        ThemeStore.shared.reloadSoon()
                    }
                    .help("Read the themes your packages carry again.")
                }
            }
            .padding(.bottom, m.space.md)
        } else {
            plainSectionTitle
        }
    }

    private var plainSectionTitle: some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            Text(form.section.title)
                .font(.dm(15, weight: .semibold))
                .foregroundStyle(Color.dmInk)
            Text(form.section.subtitle)
                .font(.dm(11))
                .foregroundStyle(Color.dmInk.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// On floating panels these pages draw the header themselves, because it
    /// carries their buttons.
    static func drawsOwnHeader(_ section: SettingsSection, floating: Bool) -> Bool {
        floating && [.machines, .packages, .shares].contains(section)
    }

    /// The Save bar shows where Save has something to write. On floating
    /// panels the pages that only act at once go without it too.
    static func showsFooter(for section: SettingsSection, floating: Bool = false) -> Bool {
        if floating, [.machines, .shares, .healthCheck].contains(section) { return false }
        return ![.packages, .workspaces, .dnsProviders].contains(section)
    }

    private var footer: some View {
        HStack(spacing: m.pt(10)) {
            if let issue = issues.first {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmWarning)
                Text(issue.message)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmInk.opacity(0.7))
                    .lineLimit(1)
                if issue.remedy != nil {
                    DMButton("Run the setup", systemImage: "play.fill", variant: .outline, size: .small) {
                        model.openOnboarding()
                    }
                }
            } else if let notice = notices.first {
                Image(systemName: "info.circle.fill")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmInfo)
                Text(notice.message)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmInk.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer()
            if !isFirstRun {
                DMButton("Cancel", variant: .outline) { model.activePage = nil }
                    .keyboardShortcut(.cancelAction)
            }
            DMButton(isFirstRun ? "Start devmachine" : "Save") { save() }
                .disabled(!issues.isEmpty)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.regular)
        .padding(.horizontal, m.pt(20))
        .padding(.vertical, m.pt(14))
    }

    static func domainHint(hasCaddyMachine: Bool) -> String {
        let base = "Optional. The base domain for your whole network: a machine with Caddy publishes "
            + "ports and apps under it, as app.example.com. One domain serves every machine."
        return hasCaddyMachine
            ? base
            : base + " No machine has Caddy yet, so nothing uses it until you add the caddy package to one."
    }

    static let sshAgentHint = "Optional. Empty uses the ssh agent this Mac already runs. "
        + "If the 1Password ssh agent is set up, it is used instead. Type a socket path to use another agent."

    private var generalBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(28)) {
            if floats {
                subsection("Connection") { connectionBlock }
            } else {
                connectionBlock
            }
            subsection("Operator session") { operatorSessionToggle }
            subsection("Pull requests") { pullRequestsToggle }
            subsection("Previews") { previewsBlock }
            subsection("Logging") { debugLoggingBlock }
        }
    }

    @ViewBuilder
    private var appearanceBlock: some View {
        if floats { floatingAppearanceBlock } else { plainAppearanceBlock }
    }

    /// On floating panels: the themes as a grid of their own cards, then one
    /// titled card per group with each setting a row.
    private var floatingAppearanceBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(22)) {
            DMSettingsGroup("Theme", carded: false) {
                ThemeSettingsView(selected: $form.appTheme, store: ThemeStore.shared)
            }
            DMSettingsGroup("Text") {
                sliderRow(
                    "App font size", hint: "Every size in the app scales with it; the terminal keeps its own.",
                    value: $form.uiFontScale, range: Appearance.uiFontScaleRange, step: 0.05,
                    reading: "\(Int((form.uiFontScale * 100).rounded()))%", showsLetters: true,
                    onRelease: { [form, settingsStore] in settingsStore.preview(uiFontScale: form.uiFontScale) })
            }
            DMSettingsGroup("Panels") {
                DMSettingSwitchRow(
                    "Draw the sidebar, the centre and the context panel as separate panels",
                    hint: "Each column becomes a rounded panel with a thin edge, and the window's own "
                        + "colour shows between them. Off, the columns stay joined edge to edge.",
                    isOn: $form.floatingPanels)
            }
            DMSettingsGroup("Sidebar") {
                DMSettingRow("Group sessions by", hint: form.sidebarGrouping.help) { sidebarGroupingPicker }
            }
            DMSettingsGroup("Home background") { backgroundChoices }
            DMSettingsGroup("Home") { homeLayoutBlock }
            DMSettingsGroup("Sidebar and Context tab") {
                stackResetBlock(DefaultStackBoard.surfaces, hint: StackBoardCopy.resetHint)
            }
            DMSettingsGroup("Menu bar") {
                stackResetBlock(DefaultStackBoard.menubarSurfaces, hint: StackBoardCopy.menubarResetHint)
            }
            DMSettingsGroup("Terminal") {
                sliderRow(
                    "Terminal transparency", value: $form.terminalOpacity, range: Appearance.terminalOpacityRange,
                    reading: "\(Int(((1 - form.terminalOpacity) * 100).rounded()))%")
                sliderRow(
                    "Terminal font size", value: $form.terminalFontSize, range: Appearance.terminalFontSizeRange,
                    step: 1, reading: "\(Int(form.terminalFontSize.rounded())) pt")
                sliderRow(
                    "Sessions kept connected",
                    hint: "A session you are not looking at stays connected, so switching back to it is instant. "
                        + "Each one costs a client process and its scrollback. Past this many, the one left alone "
                        + "the longest is disconnected; the session on the other side keeps running and reconnects "
                        + "when you return. Keep it above your number of workspaces.",
                    value: Binding(
                        get: { Double(form.keptTerminals) },
                        set: { form.keptTerminals = Appearance.clampKeptTerminals(Int($0.rounded())) }),
                    range: Appearance.keptTerminalsSliderRange, step: 1, reading: "\(form.keptTerminals)")
                DMSettingSwitchRow(
                    "Copy on select",
                    hint: "Text you select with the mouse goes to the clipboard when you let go, in every session. "
                        + "\u{2318}C copies it too. A click clears the selection, a double-click selects a word "
                        + "and a triple-click a line.",
                    isOn: $form.copyOnSelect)
                DMSettingRow(
                    "Remote terminals",
                    hint: "mosh keeps a session through sleep, a new Wi-Fi and a slow link. It needs mosh-server "
                        + "on the machine and UDP 60000\u{2013}61000 open to this Mac. Automatic tries it and "
                        + "switches a pane to ssh within five seconds when nothing comes back, then uses ssh for "
                        + "that machine for 30 minutes. A change applies to panes opened after it."
                ) {
                    Picker("", selection: $form.remoteTerminalMode) {
                        ForEach(RemoteTerminalMode.allCases, id: \.self) { mode in
                            Text(verbatim: mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: m.pt(260))
                }
                DMSettingSwitchRow(
                    "Show open sessions and files as tabs",
                    hint: "A strip above the terminal lists the sessions you opened in the selected workspace and "
                        + "the files you looked at. Closing a tab (its ×, or ⌘W) only takes it off the strip; the "
                        + "session keeps running. ⇧⌘W ends the session.",
                    isOn: $form.showsSessionTabs)
            }
        }
    }

    /// A slider as a floating settings row: its name and note on the left,
    /// the slider and what it reads on the right.
    private func sliderRow(
        _ title: String, hint: String? = nil, value: Binding<Double>, range: ClosedRange<Double>,
        step: Double = 0.01, reading: String, showsLetters: Bool = false, onRelease: @escaping () -> Void = {}
    ) -> some View {
        DMSettingRow(title, hint: hint) {
            HStack(spacing: m.space.md) {
                if showsLetters {
                    Text(verbatim: "A").font(.dm(11)).foregroundStyle(Color.dmMuted)
                }
                Slider(value: value, in: range, step: step) { editing in
                    if !editing { onRelease() }
                }
                .tint(Color.dmAccent)
                .frame(width: m.pt(220))
                if showsLetters {
                    Text(verbatim: "A").font(.dm(16)).foregroundStyle(Color.dmMuted)
                }
                Text(verbatim: reading)
                    .font(.dm(12))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmMuted)
                    .frame(width: m.pt(44), alignment: .trailing)
            }
        }
    }

    private var plainAppearanceBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(28)) {
            subsection("Theme") { ThemeSettingsView(selected: $form.appTheme, store: ThemeStore.shared) }
            subsection("Panels") { floatingPanelsToggle }
            subsection("Sidebar") {
                VStack(alignment: .leading, spacing: m.space.sm) {
                    HStack(spacing: m.space.lg) {
                        Text(verbatim: "Group sessions by")
                            .font(.dm(12))
                            .foregroundStyle(Color.dmInk.opacity(0.85))
                        sidebarGroupingPicker.controlSize(.small)
                    }
                    note(form.sidebarGrouping.help)
                }
            }
            wallpaperBlock
            subsection("Home") { homeLayoutBlock }
            subsection("Sidebar and Context tab") { stackResetBlock(DefaultStackBoard.surfaces, hint: StackBoardCopy.resetHint) }
            subsection("Menu bar") {
                stackResetBlock(DefaultStackBoard.menubarSurfaces, hint: StackBoardCopy.menubarResetHint)
            }
            subsection("Terminal") { terminalBlock }
        }
    }

    private var homeLayoutBlock: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            if floats {
                DMSettingRow("Home layout", hint: HomeBoardCopy.resetHint) {
                    DMButton("Reset Home layout", variant: .dangerOutline, size: .small) { confirmsHomeReset = true }
                }
            } else {
                note(HomeBoardCopy.resetHint)
                DMButton("Reset Home layout", variant: .dangerOutline, size: .small) { confirmsHomeReset = true }
            }
            if let homeResetError {
                DMErrorStateView(state: DMErrorState(title: "Could not reset Home", message: homeResetError))
            }
        }
        .confirmationDialog("Reset Home layout?", isPresented: $confirmsHomeReset) {
            Button("Reset", role: .destructive) { resetHome() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: HomeBoardCopy.resetConfirmation)
        }
    }

    private func resetHome() {
        do {
            try HomeBoardController.shared.resetHome()
            homeResetError = nil
        } catch {
            homeResetError = error.localizedDescription
        }
    }

    private func stackResetBlock(_ surfaces: [String], hint: String) -> some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            let buttons = HStack(spacing: m.space.md) {
                ForEach(surfaces, id: \.self) { surface in
                    DMButton(StackBoardCopy.resetTitle(surface), variant: .dangerOutline, size: .small) {
                        confirmsStackReset = surface
                    }
                }
            }
            if floats {
                DMSettingRow("Layout", hint: hint) { buttons }
            } else {
                note(hint)
                buttons
            }
            ForEach(surfaces, id: \.self) { surface in
                if let error = stackResetErrors[surface] {
                    DMErrorStateView(state: DMErrorState(title: StackBoardCopy.resetFailed(surface), message: error))
                }
            }
        }
        .confirmationDialog(
            confirmsStackReset.map { "\(StackBoardCopy.resetTitle($0))?" } ?? "",
            isPresented: Binding(
                get: { confirmsStackReset.map(surfaces.contains) ?? false }, set: { if !$0 { confirmsStackReset = nil } }),
            presenting: confirmsStackReset
        ) { surface in
            Button("Reset", role: .destructive) { resetStack(surface) }
            Button("Cancel", role: .cancel) {}
        } message: { surface in
            Text(verbatim: StackBoardCopy.resetConfirmation(surface))
        }
    }

    private func resetStack(_ surface: String) {
        let controller: StackBoardController
        switch surface {
        case DefaultStackBoard.sidebar: controller = .sidebar
        case DefaultStackBoard.contextSidebar: controller = .contextSidebar
        case DefaultStackBoard.menubar: controller = MenubarController.shared.slots
        case DefaultStackBoard.menubarPanel: controller = MenubarController.shared.panel
        default: return
        }
        do {
            try controller.reset()
            stackResetErrors[surface] = nil
        } catch {
            stackResetErrors[surface] = error.localizedDescription
        }
    }

    private func subsection(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            Text(verbatim: title)
                .font(.dm(floats ? 14 : 13, weight: .semibold))
                .foregroundStyle(Color.dmInk)
            // With floating panels each group of settings sits on a card.
            content().dmSettingsCard()
        }
    }

    private var connectionBlock: some View {
        VStack(alignment: .leading, spacing: m.space.xl) {
            field(
                title: "Configuration folder",
                hint: "Where the devmachine CLI keeps \(AppSettings.opsRepoMarker). The CLI chose it; "
                    + "change it only to use another configuration.",
                field: .opsRepoPath
            ) {
                valueRow(
                    form.opsRepoPath.isEmpty ? nil : Self.displayPath(form.opsRepoPath),
                    empty: "Not set up yet",
                    button: form.opsRepoPath.isEmpty ? "Choose…" : "Change…",
                    action: chooseFolder)
            }

            editableField(
                title: "Base domain",
                hint: Self.domainHint(hasCaddyMachine: model.hasCaddyMachine),
                field: .baseDomain, text: $form.baseDomain, placeholder: "example.com")

            sshAgentField
        }
    }

    /// Like `field`, for a setting that has no check of its own.
    private var sshAgentField: some View {
        let layout = floats
            ? AnyLayout(HStackLayout(alignment: .top, spacing: m.pt(32)))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: m.pt(5)))
        return layout {
            VStack(alignment: .leading, spacing: m.pt(4)) {
                Text(verbatim: "SSH agent socket")
                    .font(.dm(floats ? 13 : 11, weight: floats ? .medium : .semibold))
                    .foregroundStyle(floats ? Color.dmInk : Color.dmInk.opacity(0.7))
                if floats { note(Self.sshAgentHint) }
            }
            .frame(maxWidth: floats ? .infinity : nil, alignment: .leading)
            TextField("Leave empty to detect it automatically", text: $form.sshAgentSocket)
                .dmField()
                .frame(minWidth: floats ? m.pt(280) : nil, maxWidth: floats ? m.pt(400) : nil)
            if !floats { note(Self.sshAgentHint) }
        }
    }

    /// A value shown as it is, with one button to change it. Detected values
    /// are rarely edited, so they read as facts, not as blank inputs.
    private func valueRow(
        _ value: String?, empty: String, button: String, action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: m.space.md) {
            Text(verbatim: value ?? empty)
                .font(.dm(12, design: value == nil ? .default : .monospaced))
                .foregroundStyle(value == nil ? Color.dmInk.opacity(0.45) : Color.dmInk.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: m.space.md)
            DMButton(button, variant: .outline, size: .small, action: action)
        }
        .padding(.leading, m.row.horizontal)
        .padding(.trailing, m.space.xs)
        .padding(.vertical, m.space.xs)
        .dmSurface(Color.dmSelection, radius: DMRadius.row, style: .continuous)
    }

    /// Read-only with "Edit" when it has a value; a text field when it has
    /// none yet or the person asked to change it.
    @ViewBuilder
    private func editableField(
        title: String, hint: String, field: SettingsIssue.Field, text: Binding<String>,
        placeholder: String, emptyValue: String? = nil
    ) -> some View {
        self.field(title: title, hint: hint, field: field) {
            let value = text.wrappedValue
            if form.editing.contains(field) || (value.isEmpty && emptyValue == nil) {
                TextField(placeholder, text: text)
                    .dmField()
            } else {
                valueRow(value.isEmpty ? emptyValue : value, empty: placeholder, button: "Edit") {
                    form.editing.insert(field)
                }
            }
        }
    }

    /// `~` for the home folder: a full `/Users/<name>/.config/…` path is
    /// longer and says nothing more.
    static func displayPath(_ path: String, home: String = NSHomeDirectory()) -> String {
        guard path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    @ViewBuilder
    private func field<Content: View>(
        title: String,
        hint: String,
        field: SettingsIssue.Field,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let layout = floats
            ? AnyLayout(HStackLayout(alignment: .top, spacing: m.pt(32)))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: m.pt(5)))
        layout {
            // With floating panels the name and its note take the left of
            // the row and the control the right.
            VStack(alignment: .leading, spacing: m.pt(4)) {
                Text(title)
                    .font(.dm(floats ? 13 : 11, weight: floats ? .medium : .semibold))
                    .foregroundStyle(floats ? Color.dmInk : Color.dmInk.opacity(0.7))
                if floats { fieldStatus(hint: hint, field: field) }
            }
            .frame(maxWidth: floats ? .infinity : nil, alignment: .leading)
            content()
                .frame(minWidth: floats ? m.pt(280) : nil, maxWidth: floats ? m.pt(400) : nil)
            if !floats { fieldStatus(hint: hint, field: field) }
        }
    }

    @ViewBuilder
    private func fieldStatus(hint: String, field: SettingsIssue.Field) -> some View {
        if let issue = issues.first(where: { $0.field == field }) {
            Text(issue.message)
                .font(.dm(11))
                .foregroundStyle(Color.dmWarning)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let remedy = issue.remedy {
                DMButton(
                    remedy == .installCLI ? "Set up devmachine" : "Run devmachine setup",
                    systemImage: "play.fill", size: .small
                ) { model.openOnboarding() }
            }
        } else if let notice = notices.first(where: { $0.field == field }) {
            Text(notice.message)
                .font(.dm(11))
                .foregroundStyle(Color.dmInk.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: m.space.sm) {
                DMButton("Run setup", systemImage: "play.fill", size: .small) { model.openOnboarding() }
                DMButton("Add a machine", systemImage: "plus", variant: .outline, size: .small) {
                    model.showPage(.addMachine)
                }
            }
        } else if isDetected(field) {
            Text("Detected from the devmachine CLI.")
                .font(.dm(11))
                .foregroundStyle(Color.dmInfo)
                .fixedSize(horizontal: false, vertical: true)
            if field == .baseDomain {
                Text(hint)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmInk.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(hint)
                .font(.dm(11))
                .foregroundStyle(Color.dmInk.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A list of what to hide, never of what to show: a workspace that appears
    /// in the configuration later is on without anyone opening Settings. The
    /// switch saves at once; the draft follows so a later Save keeps it.
    private func setWorkspaceActive(_ alias: String, _ active: Bool) {
        form.hiddenWorkspaces = WorkspaceVisibility.setting(alias, active: active, in: form.hiddenWorkspaces)
        model.setHiddenWorkspaces(form.hiddenWorkspaces)
    }

    private func harnessLabel(_ descriptor: HarnessDescriptor, detail: String) -> some View {
        HStack(spacing: m.space.md) {
            Image(systemName: descriptor.systemImage)
                .font(.dm(10))
                .foregroundStyle(descriptor.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: descriptor.title)
                    .font(.dm(12.5, weight: .medium))
                    .foregroundStyle(Color.dmInk.opacity(0.9))
                Text(verbatim: detail)
                    .font(.dm(10))
                    .foregroundStyle(Color.dmInk.opacity(0.45))
                if let note = remoteOnlyNote(descriptor.id) {
                    Text(verbatim: note)
                        .font(.dm(10))
                        .foregroundStyle(Color.dmInk.opacity(0.45))
                }
            }
        }
    }

    @ViewBuilder
    private var harnessesBlock: some View {
        if floats { floatingHarnessesBlock } else { plainHarnessesBlock }
    }

    /// On floating panels: one titled card per group, each setting a row
    /// with its name and note on the left and its control on the right.
    private var floatingHarnessesBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(22)) {
            DMSettingsGroup("Available coding agents") {
                let activatable = Set(harnessSettingsFacade.activatable(
                    available: machinesStore.workspacePackageNames).map(\.id))
                ForEach(harnessSettingsFacade.harnesses) { descriptor in
                    let canTurnOn = activatable.contains(descriptor.id)
                    VStack(alignment: .leading, spacing: m.space.xs) {
                        DMSettingRow(
                            descriptor.title,
                            hint: Self.harnessHint(descriptor, canTurnOn: canTurnOn, note: remoteOnlyNote(descriptor.id)),
                            leading: { ChatHarnessGlyph(harness: descriptor.id, size: 22) },
                            control: {
                                if canTurnOn {
                                    Toggle(isOn: harnessEnabledBinding(descriptor.id)) {
                                        Text(verbatim: descriptor.title)
                                    }
                                    .labelsHidden()
                                    .toggleStyle(DMSettingsSwitchStyle(bare: true))
                                    .fixedSize()
                                }
                            })
                        if let message = form.harnessErrors[descriptor.id] {
                            Text(verbatim: message)
                                .font(.dm(12))
                                .foregroundStyle(Color.dmWarning)
                                .padding(.leading, m.pt(34))
                        }
                    }
                }
                floatingNote("Turning a coding agent on adds it to the launch choices and to a new workspace's "
                    + "coding agents. Starting it on this Mac needs its CLI here; a remote workspace "
                    + "never asks. Every coding agent is recognized in a session either way.")
            }
            DMSettingsGroup("Session defaults") {
                sessionDefaultRows
                floatingNote("A coding agent or a custom command is typed into the new shell, "
                    + "exactly as written. Leaving it keeps the session open, and "
                    + "sessions that already exist are never touched. An empty "
                    + "custom command opens a plain terminal.")
            }
            DMSettingsGroup("In the sidebar") {
                DMSettingSwitchRow(
                    "Show coding agent icon in sidebar sessions",
                    hint: "A session running a coding agent shows its icon before the name. Terminal sessions show none.",
                    isOn: $form.showsHarnessIcons)
                DMSettingRow("Icon style") {
                    Picker("", selection: $form.harnessIconStyle) {
                        ForEach(HarnessIconStyle.allCases, id: \.self) { style in
                            Text(verbatim: style.title).tag(style)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                .disabled(!form.showsHarnessIcons)
                .opacity(form.showsHarnessIcons ? 1 : 0.5)
                DMSettingSwitchRow(
                    "Show a spinner while the agent works", hint: "Works for remote sessions.",
                    isOn: $form.showsBusySpinner)
                DMSettingSwitchRow("Show branch or folder", isOn: $form.showsBranch)
                DMSettingSwitchRow("Show how long the session has run", isOn: $form.showsSessionAge)
                DMSettingSwitchRow(
                    "Show a dot when the agent asks for attention",
                    hint: "Works for remote sessions. Attention needs the agent to ring the terminal bell.",
                    isOn: $form.showsAttention)
            }
        }
    }

    static func harnessHint(_ descriptor: HarnessDescriptor, canTurnOn: Bool, note: String?) -> String {
        let detail = canTurnOn
            ? "Make \(descriptor.shortTitle) available for session defaults and new workspaces."
            : "Recognized in sessions. No package in this release installs it, so it cannot be turned on."
        return note.map { "\(detail) \($0)." } ?? detail
    }

    /// A paragraph under a floating card's rows.
    private func floatingNote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(12))
            .foregroundStyle(Color.dmMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var plainHarnessesBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(30)) {
            VStack(alignment: .leading, spacing: m.pt(10)) {
                settingsHeading("Available coding agents")
                let activatable = Set(harnessSettingsFacade.activatable(
                    available: machinesStore.workspacePackageNames).map(\.id))
                ForEach(harnessSettingsFacade.harnesses) { descriptor in
                    VStack(alignment: .leading, spacing: m.space.xs) {
                        if activatable.contains(descriptor.id) {
                            Toggle(isOn: harnessEnabledBinding(descriptor.id)) {
                                harnessLabel(
                                    descriptor, detail: "Make \(descriptor.shortTitle) available for session defaults "
                                        + "and new workspaces.")
                            }
                            .toggleStyle(DMSettingsSwitchStyle())
                            .controlSize(.small)
                        } else {
                            harnessLabel(
                                descriptor, detail: "Recognized in sessions. No package in this release installs it, "
                                    + "so it cannot be turned on.")
                        }

                        if let message = form.harnessErrors[descriptor.id] {
                            Text(verbatim: message)
                                .font(.dm(10))
                                .foregroundStyle(Color.dmWarning)
                                .padding(.leading, m.space.xxl)
                        }
                    }
                }
                note("Turning a coding agent on adds it to the launch choices and to a new workspace's "
                    + "coding agents. Starting it on this Mac needs its CLI here; a remote workspace "
                    + "never asks. Every coding agent is recognized in a session either way.")
            }
            .dmSettingsCard()

            harnessIconToggle.dmSettingsCard()

            VStack(alignment: .leading, spacing: m.pt(10)) {
                settingsHeading("Session defaults")
                sessionDefaultRows

                note("A coding agent or a custom command is typed into the new shell, "
                    + "exactly as written. Leaving it keeps the session open, and "
                    + "sessions that already exist are never touched. An empty "
                    + "custom command opens a plain terminal.")
            }
            .dmSettingsCard()
        }
    }

    /// Where each kind of new session starts: this Mac, the Operator session,
    /// the remote fallback, then one row per workspace.
    @ViewBuilder
    private var sessionDefaultRows: some View {
        launchChoicePicker(
            title: "Local",
            detail: "New local sessions",
            savedFor: Workspace.local.alias,
            place: .thisMac,
            selection: $form.localSessionProgram
        )
        if form.operatorSessionEnabled {
            launchChoicePicker(
                title: "Operator session",
                detail: form.operatorProgram == nil
                    ? "Not chosen yet: its first open asks" : "Your configuration folder",
                savedFor: Workspace.operatorSession,
                options: operatorLaunchOptions,
                selection: Binding(
                    get: { form.operatorProgram ?? .terminal },
                    set: { form.operatorProgram = $0 })
            )
        }
        launchChoicePicker(
            title: "Remote fallback",
            detail: "New workspaces inherit this choice",
            savedFor: RecentCommandStore.remoteFallback,
            selection: $form.remoteSessionProgram
        )

        if model.visibleWorkspaces.isEmpty {
            note("Workspace overrides appear for workspaces enabled above.")
        } else {
            ForEach(model.visibleWorkspaces) { workspace in
                launchChoicePicker(
                    title: workspace.name,
                    detail: workspace.alias,
                    savedFor: workspace.alias,
                    showsCommandField: form.workspaceSessionPrograms[workspace.alias] != nil,
                    selection: workspaceChoiceBinding(workspace.alias)
                )
                if form.workspaceSessionPrograms[workspace.alias] != nil {
                    DMButton("Use remote fallback", variant: .link, size: .small) {
                        form.workspaceSessionPrograms.removeValue(forKey: workspace.alias)
                    }
                }
            }
        }
    }

    private func settingsHeading(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.dm(11, weight: .semibold))
            .foregroundStyle(Color.dmInk.opacity(0.7))
    }

    private func launchChoicePicker(
        title: String,
        detail: String,
        savedFor alias: String,
        place: LaunchPlace = .remote,
        showsCommandField: Bool = true,
        options offered: [HarnessLaunchOption]? = nil,
        selection: Binding<SessionLaunchChoice>
    ) -> some View {
        let options = offered ?? launchOptions(on: place)
        return VStack(alignment: .trailing, spacing: m.space.sm) {
            HStack(spacing: m.space.lg) {
                VStack(alignment: .leading, spacing: floats ? m.pt(3) : 1) {
                    Text(verbatim: title)
                        .font(.dm(floats ? 13 : 12, weight: floats ? .medium : .regular))
                        .foregroundStyle(floats ? Color.dmInk : Color.dmInk.opacity(0.85))
                    Text(verbatim: detail)
                        .font(.dm(floats ? 12 : 10))
                        .foregroundStyle(floats ? Color.dmMuted : Color.dmInk.opacity(0.4))
                }
                Spacer(minLength: m.space.md)
                Picker("", selection: Binding(
                    get: { LaunchChoiceTag(Self.offered(selection.wrappedValue, in: options)) },
                    set: { selection.wrappedValue = $0.choice(replacing: selection.wrappedValue) }
                )) {
                    ForEach(options) { option in
                        Text(verbatim: option.title)
                            .tag(LaunchChoiceTag(option.choice))
                    }
                    let commands = commandChoices(savedFor: alias, current: selection.wrappedValue)
                    if !commands.isEmpty {
                        Divider()
                        ForEach(commands, id: \.self) { command in
                            Text(verbatim: command)
                                .tag(LaunchChoiceTag.custom(command))
                        }
                    }
                    Divider()
                    Text(verbatim: "Custom command…")
                        .tag(LaunchChoiceTag.typing)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: m.pt(floats ? 220 : 170))
            }
            if showsCommandField, case let .custom(command) = selection.wrappedValue {
                TextField("command to run, e.g. npm run dev", text: Binding(
                    get: { command },
                    set: { selection.wrappedValue = .custom($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.dm(12, design: .monospaced))
                .controlSize(.small)
                .frame(maxWidth: m.pt(360))
            }
        }
    }

    /// The saved commands for a row, plus the one it runs now when that is
    /// being typed or came from a list it does not own (an inherited fallback).
    private func commandChoices(savedFor alias: String, current: SessionLaunchChoice) -> [String] {
        let saved = savedCommands.recents(for: alias)
        guard case let .custom(raw) = current,
              let command = CustomSessionCommand.normalized(raw),
              !saved.contains(command) else { return saved }
        return saved + [command]
    }

    /// A custom default saved here becomes one click away in the same
    /// workspace's "+" menu.
    private func rememberCustomDefaults(_ settings: AppSettings) {
        if case let .custom(command) = settings.localSessionProgram {
            savedCommands.remember(command, for: Workspace.local.alias)
        }
        if case let .custom(command) = settings.remoteSessionProgram {
            savedCommands.remember(command, for: RecentCommandStore.remoteFallback)
        }
        for (alias, choice) in settings.workspaceSessionPrograms {
            if case let .custom(command) = choice {
                savedCommands.remember(command, for: alias)
            }
        }
    }

    private func launchOptions(on place: LaunchPlace) -> [HarnessLaunchOption] {
        _ = cliAvailabilityRead
        return SettingsDraft(value: draft).launchOptions(using: harnessSettingsFacade, on: place)
    }

    /// Every harness on this Mac, turned on or not, as the first open offers.
    private var operatorLaunchOptions: [HarnessLaunchOption] {
        _ = cliAvailabilityRead
        return harnessSettingsFacade.operatorLaunchOptions
    }

    private func remoteOnlyNote(_ id: HarnessID) -> String? {
        _ = cliAvailabilityRead
        return harnessSettingsFacade.remoteOnlyNote(for: id, in: draft)
    }

    /// A harness this list does not offer (its CLI is not on this Mac) shows
    /// as the plain shell it falls back to.
    static func offered(_ choice: SessionLaunchChoice, in options: [HarnessLaunchOption]) -> SessionLaunchChoice {
        guard case .harness = choice, !options.contains(where: { $0.choice == choice }) else { return choice }
        return .terminal
    }

    private func harnessEnabledBinding(_ id: HarnessID) -> Binding<Bool> {
        Binding(
            get: { form.enabledHarnesses.contains(id) },
            set: { setHarness(id, enabled: $0) }
        )
    }

    private func workspaceChoiceBinding(_ alias: String) -> Binding<SessionLaunchChoice> {
        Binding(
            get: { form.workspaceSessionPrograms[alias] ?? form.remoteSessionProgram },
            set: { form.workspaceSessionPrograms[alias] = $0 }
        )
    }

    private func setHarness(_ id: HarnessID, enabled: Bool) {
        var candidate = SettingsDraft(value: draft)
        let result = candidate.setHarness(id, enabled: enabled, using: harnessSettingsFacade)
        switch result {
        case .success:
            form.harnessErrors[id] = nil
            applyHarnessSettings(candidate.value)
        case let .failure(error):
            form.harnessErrors[id] = harnessActivationMessage(error)
        }
    }

    private func applyHarnessSettings(_ settings: AppSettings) {
        form.enabledHarnesses = settings.enabledHarnesses
        form.localSessionProgram = settings.localSessionProgram
        form.remoteSessionProgram = settings.remoteSessionProgram
        form.workspaceSessionPrograms = settings.workspaceSessionPrograms
    }

    private func harnessActivationMessage(_ error: HarnessActivationError) -> String {
        switch error {
        case .harnessNotRegistered:
            return "This coding agent is not available."
        }
    }

    private var terminalBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(14)) {
            slider(
                title: "Terminal transparency",
                value: $form.terminalOpacity,
                range: Appearance.terminalOpacityRange,
                // Shown the way you read it: more transparency, less opacity.
                reading: "\(Int(((1 - form.terminalOpacity) * 100).rounded()))%"
            )
            slider(
                title: "Terminal font size",
                value: $form.terminalFontSize,
                range: Appearance.terminalFontSizeRange,
                step: 1,
                reading: "\(Int(form.terminalFontSize.rounded())) pt"
            )
            slider(
                title: "Sessions kept connected",
                value: Binding(
                    get: { Double(form.keptTerminals) },
                    set: { form.keptTerminals = Appearance.clampKeptTerminals(Int($0.rounded())) }
                ),
                range: Appearance.keptTerminalsSliderRange,
                step: 1,
                reading: "\(form.keptTerminals)"
            )
            note("A session you are not looking at stays connected, so switching "
                + "back to it is instant. Each one costs a client process and its "
                + "scrollback. Past this many, the one left alone the longest is "
                + "disconnected; the session on the other side keeps running and "
                + "reconnects when you return. Keep it above your number of "
                + "workspaces.")
            copyOnSelectToggle
            remoteTerminalPicker
            sessionTabsToggle
        }
    }

    /// Saved as it is picked: the sidebar beside the page regroups at once.
    private var sidebarGroupingPicker: some View {
        Picker("", selection: Binding(
            get: { form.sidebarGrouping },
            set: { grouping in
                form.sidebarGrouping = grouping
                settingsStore.setSidebarGrouping(grouping)
                model.settings?.sidebarGrouping = grouping
            })
        ) {
            ForEach(SidebarGrouping.allCases, id: \.self) { grouping in
                Text(verbatim: grouping.title).tag(grouping)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var floatingPanelsToggle: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            Toggle(isOn: $form.floatingPanels) {
                Text(verbatim: "Draw the sidebar, the centre and the context panel as separate panels")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note("Each column becomes a rounded panel with a thin edge, and the window's own "
                + "colour shows between them. Off, the columns stay joined edge to edge.")
        }
    }

    private var sessionTabsToggle: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            settingsHeading("Tabs")
            Toggle(isOn: $form.showsSessionTabs) {
                Text(verbatim: "Show open sessions and files as tabs")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note("A strip above the terminal lists the sessions you opened in the selected "
                + "workspace and the files you looked at. Closing a tab (its ×, or ⌘W) only takes it "
                + "off the strip; the session keeps running. ⇧⌘W ends the session.")
        }
    }

    private var harnessIconToggle: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            settingsHeading("Sidebar")
            Toggle(isOn: $form.showsHarnessIcons) {
                Text(verbatim: "Show coding agent icon in sidebar sessions")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note("A session running a coding agent shows its icon before the name. "
                + "Terminal sessions show none.")
            HStack(spacing: m.space.lg) {
                Text(verbatim: "Icon style")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(form.showsHarnessIcons ? 0.85 : 0.4))
                Picker("", selection: $form.harnessIconStyle) {
                    ForEach(HarnessIconStyle.allCases, id: \.self) { style in
                        Text(verbatim: style.title).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }
            .disabled(!form.showsHarnessIcons)
            Toggle(isOn: $form.showsBusySpinner) {
                Text(verbatim: "Show a spinner while the agent works")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            Toggle(isOn: $form.showsBranch) {
                Text(verbatim: "Show branch or folder")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            Toggle(isOn: $form.showsSessionAge) {
                Text(verbatim: "Show how long the session has run")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            Toggle(isOn: $form.showsAttention) {
                Text(verbatim: "Show a dot when the agent asks for attention")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note("Spinner and attention work for remote sessions. "
                + "Attention needs the agent to ring the terminal bell.")

        }
    }

    static let operatorSessionNote = "Your workshop for devmachine itself: a session in your configuration "
        + "folder where you, or your coding agent, add machines, write packages and change the setup. "
        + "Turning it off hides it from the sidebar and \u{2318}K; a session already running keeps running."

    private var operatorSessionToggle: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            Toggle(isOn: $form.operatorSessionEnabled) {
                Text(verbatim: "Enable Operator session")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note(Self.operatorSessionNote)
        }
    }

    static let pullRequestsNote = "Every open pull request as a page of its own, under PRs in the sidebar. "
        + "Turning it off takes the page and its sidebar item away; a session's Context tab and the menu bar "
        + "keep their own lists."

    private var pullRequestsToggle: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            Toggle(isOn: $form.pullRequestsEnabled) {
                Text(verbatim: "Enable Pull requests page")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note(Self.pullRequestsNote)
        }
    }

    private var copyOnSelectToggle: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            Toggle(isOn: $form.copyOnSelect) {
                Text(verbatim: "Copy on select")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note("Text you select with the mouse goes to the clipboard when you let "
                + "go, in every session. \u{2318}C copies it too. A click clears the "
                + "selection, a double-click selects a word and a triple-click a line.")
        }
    }

    private var remoteTerminalPicker: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            HStack(spacing: m.space.lg) {
                Text(verbatim: "Remote terminals")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
                Spacer(minLength: m.space.md)
                Picker("", selection: $form.remoteTerminalMode) {
                    ForEach(RemoteTerminalMode.allCases, id: \.self) { mode in
                        Text(verbatim: mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: m.pt(260))
            }
            note("mosh keeps a session through sleep, a new Wi-Fi and a slow link. "
                + "It needs mosh-server on the machine and UDP 60000\u{2013}61000 open "
                + "to this Mac. Automatic tries it and switches a pane to ssh within "
                + "five seconds when nothing comes back, then uses ssh for that "
                + "machine for 30 minutes. A change applies to panes opened after it.")
        }
    }

    private var previewsBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(10)) {
            HStack(spacing: m.space.lg) {
                Text(verbatim: "Open previews and links in")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
                Spacer(minLength: m.space.md)
                Picker("", selection: $form.linkOpening) {
                    ForEach(LinkOpening.allCases, id: \.self) { choice in
                        Text(verbatim: choice.title).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: m.pt(190))
            }
            note("Applies to the Preview tab's sites and dev servers and to the pull "
                + "requests and links in the Context tab. ⌥-click opens the other way, "
                + "once. In Devmachine, a preview is a tab with the session's tabs; its "
                + "cookies and logins last until the app quits. A dev server on a "
                + "workspace is reached through devmachine tunnel, bound to this Mac "
                + "only, and the tunnel closes with its tab or when the app quits.")
        }
    }

    private var debugLoggingBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(10)) {
            Toggle(isOn: $form.debugLogging) {
                Text(verbatim: "Debug logging")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            .toggleStyle(DMSettingsSwitchStyle())
            .controlSize(.small)
            note("The app always keeps a log in ~/Library/Logs/Devmachine (Help > Logs). "
                + "On, it also writes every check it repeats, and what happens around a "
                + "terminal — the size a program is given, when it starts, when a pane is "
                + "put away and brought back — to terminal.log in the same folder. Turn it "
                + "on only while chasing something. Secrets are taken out of every line.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(10))
            .foregroundStyle(Color.dmInk.opacity(0.45))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func slider(
        title: String, value: Binding<Double>, range: ClosedRange<Double>,
        step: Double = 0.01, reading: String, onRelease: @escaping () -> Void = {}
    ) -> some View {
        VStack(alignment: .leading, spacing: m.space.xxs) {
            HStack {
                Text(verbatim: title)
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
                Spacer()
                Text(verbatim: reading)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmInk.opacity(0.55))
            }
            Slider(value: value, in: range, step: step) { editing in
                if !editing { onRelease() }
            }
        }
    }

    private var wallpaperBlock: some View {
        VStack(alignment: .leading, spacing: m.pt(14)) {
            slider(
                title: "App font size",
                value: $form.uiFontScale,
                range: Appearance.uiFontScaleRange,
                step: 0.05,
                reading: "\(Int((form.uiFontScale * 100).rounded()))%",
                // Resizing rebuilds the window, slider included; doing it mid-drag
                // re-reads the held mouse at the new size and keeps growing.
                onRelease: { [form, settingsStore] in settingsStore.preview(uiFontScale: form.uiFontScale) }
            )
            Text(verbatim: "Background")
                .font(.dm(11, weight: .semibold))
                .foregroundStyle(Color.dmInk.opacity(0.7))
            backgroundChoices
        }
    }

    /// What sits behind Home: the kinds, then the photos or gradients of the
    /// picked kind, and whose picture it is.
    @ViewBuilder
    private var backgroundChoices: some View {
        LazyVGrid(columns: Self.kindColumns(m), alignment: .leading, spacing: m.space.md) {
            ForEach(WallpaperKind.allCases, id: \.self) { kindCard($0) }
        }

        switch WallpaperKind(form.wallpaper) {
        case .photo:
            subheading("Photo")
            photoOptions
        case .gradient:
            subheading("Gradient")
            pictureGrid { ForEach(WallpaperGradient.all) { gradientCell($0) } }
        case .image:
            subheading("Image")
            imageOptions
        case .networkMapLarge, .networkMapCompact:
            EmptyView()
        }

        credit
            .font(.dm(11))
            .foregroundStyle(Color.dmInk.opacity(0.5))
    }

    /// Wide enough that a 150-point picture keeps a landscape shape, never
    /// a strip: at most twice as wide as it is tall.
    static func cardColumns(_ m: DMMetrics) -> [GridItem] {
        [GridItem(.adaptive(minimum: m.pt(200), maximum: m.pt(300)), spacing: m.space.md, alignment: .top)]
    }

    /// The kinds fit one row in a normal Settings width.
    static func kindColumns(_ m: DMMetrics) -> [GridItem] {
        [GridItem(.adaptive(minimum: m.pt(170), maximum: m.pt(300)), spacing: m.space.md, alignment: .top)]
    }

    private func subheading(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(11, weight: .semibold))
            .foregroundStyle(Color.dmInk.opacity(0.7))
            .padding(.top, m.space.sm)
    }

    static func title(of kind: WallpaperKind) -> String {
        switch kind {
        case .photo: return "Photo"
        case .gradient: return "Gradient"
        case .image: return "Your image"
        case .networkMapLarge: return "Network map — large"
        case .networkMapCompact: return "Network map — compact"
        }
    }

    static func detail(of kind: WallpaperKind) -> String {
        switch kind {
        case .photo: return "A photo from Unsplash, by theme."
        case .gradient: return "A built-in colour wash."
        case .image: return "An image file from this Mac."
        case .networkMapLarge: return "Your machines, big, behind everything on Home."
        case .networkMapCompact: return "Your machines in the free space beside the cards."
        }
    }

    private func kindCard(_ kind: WallpaperKind) -> some View {
        DMPictureChoice(
            title: Self.title(of: kind), detail: Self.detail(of: kind), selected: WallpaperKind(form.wallpaper) == kind,
            pictureHeight: 120,
            action: { pick(kind) }
        ) {
            kindPicture(kind)
        }
    }

    @ViewBuilder
    private func kindPicture(_ kind: WallpaperKind) -> some View {
        switch kind {
        case .photo, .gradient:
            WallpaperBackground(choice: choice(of: kind))
        case .image:
            if WallpaperKind(choice(of: kind)) == .image {
                WallpaperBackground(choice: choice(of: kind))
            } else {
                // No file picked yet: the card asks for one.
                Image(systemName: "photo.badge.plus")
                    .font(.dm(28, weight: .light))
                    .foregroundStyle(Color.dmMuted)
            }
        case .networkMapLarge:
            HomeSketch(map: .large)
        case .networkMapCompact:
            HomeSketch(map: .compact)
        }
    }

    private func choice(of kind: WallpaperKind) -> WallpaperChoice {
        kind.choice(
            current: form.wallpaper, lastPhoto: form.lastPhoto, lastGradient: form.lastGradient,
            lastImage: form.lastImage)
    }

    private func pick(_ kind: WallpaperKind) {
        let choice = choice(of: kind)
        if kind == .image, WallpaperKind(choice) != .image {
            chooseImage()
            return
        }
        setWallpaper(choice)
        if kind == .photo { form.themeID = Self.openThemeID(for: choice, in: wallpapers.library) }
    }

    private func setWallpaper(_ choice: WallpaperChoice) {
        form.wallpaper = choice
        switch WallpaperKind(choice) {
        case .photo: form.lastPhoto = choice
        case .gradient: form.lastGradient = choice
        case .image: form.lastImage = choice
        case .networkMapLarge, .networkMapCompact: break
        }
    }

    private func chooseImage() {
        guard let path = WallpaperImageFile.choose(startingAt: Self.imagePath(of: form.wallpaper)) else { return }
        setWallpaper(.image(path: path))
    }

    static func imagePath(of choice: WallpaperChoice) -> String? {
        if case .image(let path) = choice { return path }
        return nil
    }

    /// The picked file by name, a way to pick another, and a word when the
    /// file is gone: Home then shows the bundled photo.
    @ViewBuilder
    private var imageOptions: some View {
        let path = Self.imagePath(of: form.wallpaper) ?? ""
        HStack(spacing: m.space.md) {
            Image(systemName: "photo")
                .font(.dm(13))
                .foregroundStyle(Color.dmMuted)
            VStack(alignment: .leading, spacing: m.space.xxs) {
                Text(verbatim: (path as NSString).lastPathComponent)
                    .font(.dm(13, weight: .medium))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: (path as NSString).abbreviatingWithTildeInPath)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: m.space.md)
            DMButton("Choose…", systemImage: "folder", variant: .outline, size: .small) { chooseImage() }
        }
        .padding(m.space.lg)
        .dmSurface(Color.dmBand, radius: DMRadius.tile)
        if !WallpaperImageFile.isReadable(path: path) {
            Label {
                Text(verbatim: "This file can't be read. Home shows the default photo until you choose another image.")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.dm(11))
            .foregroundStyle(Color.dmWarning)
        }
    }

    private var photoOptions: some View {
        VStack(alignment: .leading, spacing: m.pt(14)) {
            FlowLayout(spacing: 6, rowSpacing: 6) {
                ForEach(wallpapers.themes) { theme in
                    DMChip(title: theme.title, selected: form.themeID == theme.id) { form.themeID = theme.id }
                }
            }
            if let themeID = form.themeID, let theme = wallpapers.library.theme(id: themeID) {
                pictureGrid { ForEach(theme.photos) { photoCell($0) } }
            }
        }
    }

    private func pictureGrid(@ViewBuilder _ cells: () -> some View) -> some View {
        LazyVGrid(columns: Self.cardColumns(m), alignment: .leading, spacing: m.space.md, content: cells)
    }

    private func photoCell(_ photo: WallpaperPhoto) -> some View {
        DMPictureChoice(selected: form.wallpaper == Self.choice(for: photo), action: { select(photo) }) {
            ZStack {
                Color.dmInk.opacity(0.06)
                if let image = wallpapers.thumbnails[photo.id] {
                    Image(nsImage: image).resizable().scaledToFill()
                }
            }
        }
        .onAppear { wallpapers.ensureThumbnail(photo) }
    }

    @ViewBuilder
    private func gradientSwatch(_ gradient: WallpaperGradient) -> some View {
        if gradient.isLandscape, let image = gradient.bitmap(width: 480, height: 300) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            gradient.swatch
        }
    }

    private func gradientCell(_ gradient: WallpaperGradient) -> some View {
        DMPictureChoice(
            title: gradient.title, selected: form.wallpaper == .gradient(name: gradient.name),
            action: { setWallpaper(.gradient(name: gradient.name)) }
        ) {
            gradientSwatch(gradient)
        }
    }

    @ViewBuilder
    private var credit: some View {
        if let photo = creditPhoto {
            if let page = wallpapers.library.pageURL(photo) {
                Link(destination: page) { Text(photo.credit) }
            } else {
                Text(photo.credit)
            }
        } else if case .networkMap = form.wallpaper {
            Text(verbatim: "Drawn from your machines and their sites; it changes when they do.")
        } else if case .image = form.wallpaper {
            Text(verbatim: "Read from this Mac each time; the app never changes or copies the file.")
        } else {
            Text(verbatim: "Built-in gradient")
        }
    }

    private var creditPhoto: WallpaperPhoto? {
        switch form.wallpaper {
        case .gradient, .networkMap, .image:
            return nil
        case .bundled:
            return wallpapers.library.bundledPhoto
        case .unsplash(let id):
            return wallpapers.library.photo(id: id)
        }
    }

    /// The photo the app already ships needs no download, so its cell keeps the
    /// `.bundled` choice instead of a second, identical-looking Unsplash one.
    static func choice(for photo: WallpaperPhoto) -> WallpaperChoice {
        photo.bundled ? .bundled : .unsplash(id: photo.id)
    }

    /// The photo theme that opens with a choice already made: its own, or the first one.
    static func openThemeID(for choice: WallpaperChoice, in library: WallpaperLibrary) -> String? {
        let photoID: String?
        switch choice {
        case .bundled: photoID = library.bundledPhoto?.id
        case .unsplash(let id): photoID = id
        case .gradient, .networkMap, .image: photoID = nil
        }

        let theme = photoID.flatMap { library.theme(ofPhoto: $0) } ?? library.themes.first
        return theme?.id
    }

    private func select(_ photo: WallpaperPhoto) {
        setWallpaper(Self.choice(for: photo))
        if !photo.bundled {
            wallpapers.ensure(photo, force: true)
        }
    }

    private func load() {
        setWallpaper(settingsStore.settings?.wallpaper ?? .bundled)
        form.themeID = Self.openThemeID(for: form.wallpaper, in: wallpapers.library)

        if let current = settingsStore.settings {
            form.opsRepoPath = current.opsRepoPath
            form.hostAlias = current.hostAlias
            form.publicIP = current.publicIP
            form.baseDomain = current.baseDomain
            form.sshAgentSocket = current.sshAgentSocket
            form.terminalOpacity = current.terminalOpacity
            form.terminalFontSize = current.terminalFontSize
            form.uiFontScale = current.uiFontScale
            form.appTheme = current.theme
            form.keptTerminals = current.keptTerminals
            form.debugLogging = current.debugLogging
            form.remoteTerminalMode = current.remoteTerminalMode
            form.copyOnSelect = current.copyOnSelect
            form.showsHarnessIcons = current.showsHarnessIcons
            form.showsBusySpinner = current.showsBusySpinner
            form.showsBranch = current.showsBranch
            form.showsSessionAge = current.showsSessionAge
            form.showsAttention = current.showsAttention
            form.harnessIconStyle = current.harnessIconStyle
            form.showsSessionTabs = current.showsSessionTabs
            form.floatingPanels = current.floatingPanels
            form.sidebarGrouping = current.sidebarGrouping
            form.linkOpening = current.linkOpening
            form.hiddenWorkspaces = current.hiddenWorkspaces
            form.operatorProgram = current.operatorProgram
            form.operatorSessionEnabled = current.operatorSessionEnabled
            form.pullRequestsEnabled = current.pullRequestsEnabled
            form.chats = current.chats
            form.chatConfig = ChatStore.shared.config
            applyHarnessSettings(current)
        } else {
            let configPath = NSHomeDirectory() + "/.ssh/config"
            let config = (try? String(contentsOfFile: configPath, encoding: .utf8)) ?? ""
            let proposed = AppSettings.prefill(sshConfig: config, sshResolve: Self.resolveHostname)
            form.opsRepoPath = proposed.opsRepoPath
            form.hostAlias = proposed.hostAlias
            form.publicIP = proposed.publicIP
            form.baseDomain = proposed.baseDomain
            applyHarnessSettings(proposed)
        }

        fillFromDetected()
    }

    /// Whatever the CLI already told the app (`AppModel.detected`, read at
    /// launch) fills in for what would otherwise be a blank, required field —
    /// Setup should have little or nothing left to type. A field that already
    /// carries a value, typed or previously saved, is left alone.
    private func fillFromDetected() {
        let detected = model.detected
        if form.opsRepoPath.isEmpty, let path = detected.opsRepoPath { form.opsRepoPath = path }
        if form.publicIP.isEmpty, let ip = detected.publicIP { form.publicIP = ip }
        if form.baseDomain.isEmpty, let domain = detected.baseDomain { form.baseDomain = domain }
    }

    /// Whether a Connection field's current value is exactly what the CLI
    /// detected — Setup shows that as a hint instead of asking the person to
    /// re-type it, with an option to type something else instead.
    private func isDetected(_ field: SettingsIssue.Field) -> Bool {
        switch field {
        case .opsRepoPath: return !form.opsRepoPath.isEmpty && form.opsRepoPath == model.detected.opsRepoPath
        case .publicIP: return !form.publicIP.isEmpty && form.publicIP == model.detected.publicIP
        case .baseDomain: return !form.baseDomain.isEmpty && form.baseDomain == model.detected.baseDomain
        case .hostAlias: return false
        }
    }

    private static func resolveHostname(_ alias: String) -> String? {
        guard let dump = try? ProcessRunner().run(
            executable: "/usr/bin/ssh", args: ["-G", alias], environment: nil
        ) else { return nil }
        return SSHConfigParser.hostname(inSSHDump: dump)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        // The CLI's folder is hidden (`~/.config/…`): never make the person
        // find a dot-folder in a panel that hides them.
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: form.opsRepoPath.isEmpty ? NSHomeDirectory() : form.opsRepoPath)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        form.opsRepoPath = url.path
    }

    private func save() {
        let settingsDraft = SettingsDraft(value: draft)
        let value = settingsDraft.committedValue
        if value.debugLogging { PaneLog.prepare() }
        settingsStore.commit(settingsDraft)
        rememberCustomDefaults(value)
        model.settings = value
        let chatConfig = form.chatConfig
        if chatConfig != ChatStore.shared.config {
            Task { [model] in
                if let refusal = await ChatStore.shared.saveConfig(chatConfig) { model.flashToast(refusal) }
            }
        }
        model.activePage = nil
        // Before reloading: the panes of a workspace you just hid have to go
        // now, and the reload must not bring their poll back.
        model.applyHiddenWorkspaces()
        model.applyOperatorVisibility()
        model.loadWorkspaces()
    }
}

/// Home in miniature with the network map of one size: drawn at a Home's
/// own size and scaled down, so the map lands where Home would put it and
/// is not dropped as too small to read. The cards and the clock are blocks.
private struct HomeSketch: View {
    let map: NetworkMapSize

    /// A laptop Home's height; the width follows the card's shape.
    private static let height = 760.0
    private static let padding = 24.0
    private static let gap = 24.0
    private static let cardsWidth = 300.0
    private static let pillMinY = height - 60
    private static let clockSize = CGSize(width: 290, height: 110)

    /// The "12:00" drawn at 100 points, centred across the sketch, a little above the middle.
    private static func clock(width: Double) -> CGRect {
        CGRect(
            x: width / 2 - clockSize.width / 2, y: height / 2 - clockSize.height, width: clockSize.width,
            height: clockSize.height)
    }

    private func placement(width: Double) -> NetworkMapPlacement {
        let home = CGSize(width: width, height: Self.height)
        let clock = Self.clock(width: width)
        switch map {
        case .large:
            return .filling(HomeMapArea.large(
                size: home, padding: Self.padding, gap: Self.gap, pillMinY: Self.pillMinY), keepClear: clock)
        case .compact:
            let area = HomeMapArea.rect(
                size: home, padding: Self.padding, gap: Self.gap, pillMinY: Self.pillMinY,
                layout: .sideBySide(cardsMaxX: Self.padding + Self.cardsWidth, clockMaxY: clock.maxY))
            return area.map { .area($0, centreX: clock.midX) } ?? .none
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.height / Self.height
            let width = proxy.size.width / max(scale, 0.01)
            ZStack(alignment: .topLeading) {
                NetworkMapWallpaper(
                    placement: placement(width: width), minimumMargin: WallpaperBackground.mapMinimumMargin)
                blocks(width: width)
            }
            .frame(width: width, height: Self.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .allowsHitTesting(false)
    }

    private func blocks(width: Double) -> some View {
        let card = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let clock = Self.clock(width: width)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 16) {
                card.fill(Color.dmInk.opacity(0.13)).frame(width: Self.cardsWidth, height: 150)
                card.fill(Color.dmInk.opacity(0.13)).frame(width: Self.cardsWidth, height: 300)
            }
            .offset(x: Self.padding, y: Self.padding + 20)
            Text(verbatim: "12:00")
                .font(.system(size: 100, weight: .thin, design: .rounded))
                .foregroundStyle(Color.dmInk.opacity(0.85))
                .fixedSize()
                .position(x: clock.midX, y: clock.midY)
        }
        .frame(width: width, height: Self.height, alignment: .topLeading)
    }
}
