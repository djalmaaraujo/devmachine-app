#if DEBUG
import AppKit
import DevmachineCore

/// The website's "Ask for a dashboard" loop: the request typed to the
/// Operator, the commands it runs, the new page under Home's dots, and a
/// press on two of its tiles. Same rules as the other scenes: every frame
/// is a real view in a state the app reaches, from invented data.
extension DemoSiteWalk {
    static let dashboardRequest = "Generate a dashboard for the globex workspace so I can manage the whole system"

    static let dashboardTurnFrames = 8
    static let dashboardDot = "home:page:\(DemoDashboard.pageName)"
    static let restartButton = "button:\(DemoDashboard.restartLabel)"
    static let maintenanceTile = "widget:\(DemoDashboard.maintenance)"

    private static let writesLabel = "The Operator builds the page"
    /// Under the agent's lines, which reach the right edge.
    private static let writesLabelPoint = CGPoint(x: 1010, y: 330)
    private static let pageLabel = "Home has a new page: globex"
    /// Over the dots, clear of both.
    private static let pageLabelPoint = CGPoint(x: 815, y: 922)

    /// The commands are the CLI's own, with what it prints: `widgets add
    /// --page` makes the page, the agent writes the rest of the board, and
    /// `widgets validate` checks every board.
    private static let dashboardWork: [String] = {
        var lines: [String] = [""]
        lines.append(ran("devmachine widgets add devmachine-app/agent-sessions --page globex"))
        lines += output(["added agent-sessions (devmachine-app/agent-sessions) to the home/globex board at 24,24"])
        lines.append(ran("devmachine widgets add devmachine-app/pull-request-checks --page globex --at 344,24"))
        lines += output([
            "added pull-request-checks (devmachine-app/pull-request-checks) to the home/globex board at 344,24",
        ])
        lines.append(wrote("boards/home/globex.yml"))
        lines += output(["Wrote \(DemoDashboard.boardText().split(separator: "\n").count) lines to boards/home/globex.yml"])
        lines.append(ran("devmachine widgets validate"))
        lines += output(["2 checked, all fine"])
        return lines
    }()

    private static let dashboardAnswer: [String] = [""] + said([
        "Home has a new page, globex: 14 widgets for the whole workspace.",
        "Its commands run on globex once you allow them.",
    ])

    static let dashboardBeats: [Beat] = [
        .type(prompt: you, text: dashboardRequest, label: askLabel),
        .print(dashboardWork, label: writesLabel),
        .print(dashboardAnswer, label: writesLabel),
    ]

    /// The empty prompt first, so the loop opens before a letter is typed.
    static let dashboardPlayed: [Played] = {
        var played = play(dashboardBeats, start: operatorStart)
        if let last = played.popLast() {
            played.append(Played(transcript: last.transcript, hold: 1.4, label: last.label))
        }
        return [Played(transcript: (operatorStart + [you]).joined(separator: "\n"), hold: 0.8, label: askLabel)] + played
    }()

    static let dashboardScene: Scene = {
        let chat = dashboardPlayed.indices.map { index in
            Frame(
                step: .dashboardChat(index), hold: dashboardPlayed[index].hold,
                label: dashboardPlayed[index].label.map {
                    Label(text: $0, at: $0 == writesLabel ? writesLabelPoint : operatorLabelPoint)
                })
        }
        let dot = Spot(target: dashboardDot)
        let turn = (0..<dashboardTurnFrames).map { index in
            Frame(
                step: .dashboardTurn(index), hold: index == dashboardTurnFrames - 1 ? 2.6 : 0.04,
                pointer: index == 0 ? .click(dot) : nil)
        }
        return Scene(id: "dashboard", frames: chat + [
            Frame(step: .dashboardHome, hold: 2.0, label: Label(text: pageLabel, at: pageLabelPoint)),
        ] + turn + [
            Frame(
                step: .dashboard(.restarting), hold: 1.1,
                pointer: .click(Spot(target: restartButton, place: .offset(x: 46, y: -8)))),
            Frame(step: .dashboard(.restarted), hold: 1.6),
            Frame(
                step: .dashboard(.switching), hold: 0.5,
                pointer: .click(Spot(target: maintenanceTile, place: .offset(x: 30, y: 50)))),
            Frame(step: .dashboard(.maintenance), hold: 2.2),
        ], captureScale: 2)
    }()

    private static weak var dashboardPullRequests: PRStore?

    static func prepareDashboardChat(_ index: Int, environment: DemoSnapshots.Environment) async {
        let model = environment.model
        if index == 0 {
            reset(model)
            model.sessionsByAlias = sessions(busy: true, attention: true)
            model.contextCollapsed = true
            model.goHome()
            var settings = SettingsStore.shared.settings ?? .empty
            settings.operatorProgram = .harness(.claude)
            SettingsStore.shared.settings = settings
            model.settings = settings
            DemoData.transcriptOverride = [operatorKind: dashboardPlayed[index].transcript]
            model.selection = DemoSnapshots.operatorSelection
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        DemoData.transcriptOverride = [operatorKind: dashboardPlayed[index].transcript]
    }

    /// Home again, with the page the agent made under its dots.
    static func prepareDashboardHome(environment: DemoSnapshots.Environment) async {
        let controller = HomeBoardController.shared
        dashboardPullRequests = environment.prStore
        environment.prStore.seedDemo(DemoDashboard.pullRequests)
        FocusStore.shared.seedDemo(DemoDashboard.agentSessions)
        environment.model.goHome()
        try? await Task.sleep(nanoseconds: 300_000_000)
        DemoDashboard.install(in: controller)
    }

    /// The page slides in from the right, a step a frame.
    static func prepareDashboardTurn(_ index: Int) {
        let controller = HomeBoardController.shared
        if index == 0 {
            controller.pageSlide = 1
            controller.show(DemoDashboard.page)
            seedDashboard(.steady)
        }
        controller.pageSlide = 1 - DemoPointer.easeInOut(Double(index + 1) / Double(dashboardTurnFrames))
    }

    static func seedDashboard(_ moment: DemoDashboard.Moment) {
        let controller = HomeBoardController.shared
        guard controller.current == DemoDashboard.page else { return }
        controller.sources(for: DemoDashboard.page).seedDemo(
            DemoDashboard.seeds(moment, restartKey: dashboardRestartKey(controller) ?? ""))
    }

    /// The key the board's reader gave the "Restart web" button.
    private static func dashboardRestartKey(_ controller: HomeBoardController) -> String? {
        guard let widget = controller.store(for: DemoDashboard.page)?.board?.widgets
            .first(where: { $0.id == DemoDashboard.actions }),
            case let .ready(resolved)? = controller.resolution(of: widget)
        else { return nil }
        return resolved.source?.view.buttons.first { $0.label == DemoDashboard.restartLabel }?.key
    }

    /// One Home again, with demo mode's own pull requests and no agent session read.
    static func resetDashboard() {
        DemoDashboard.remove(from: HomeBoardController.shared)
        dashboardPullRequests?.seedDemo()
        dashboardPullRequests = nil
        FocusStore.shared.seedDemo([])
    }
}
#endif
