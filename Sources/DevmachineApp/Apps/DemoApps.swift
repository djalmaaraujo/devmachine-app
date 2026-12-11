import Foundation
import SwiftUI
import DevmachineCore

extension DemoData {
    static let chatAppProfile = UUID(uuidString: "0B9D6A1E-6F0C-4C58-9D5E-2F1A7C3B4D5E")!

    /// Two apps on the rail, a web page and a package's board, and one that
    /// opens only from the palette. `DEVMACHINE_DEMO_APP_URL` points the web
    /// app at a page that answers, to check a login outlives a launch.
    static var appCatalog: AppCatalog {
        let environment = ProcessInfo.processInfo.environment
        let chat = environment["DEVMACHINE_DEMO_APP_URL"].flatMap(URL.init(string:))
            ?? URL(string: "https://chat.example.com")!
        return AppCatalog(apps: [
            AppEntry(
                id: "chat", title: "Chat", summary: "The team chat, signed in once", icon: "", order: 10,
                screen: .web(url: chat, profile: chatAppProfile)),
            AppEntry(
                id: "acme-desk/status", package: "acme-desk", title: "Status", icon: "waveform.path.ecg", order: 20,
                origin: "release", trust: "official",
                screen: .board(
                    page: "acme-desk-status",
                    board: DemoMode.boardsFolder + "/boards/home/acme-desk-status.yml",
                    defaultBoard: DemoApps.shippedBoard)),
            AppEntry(
                id: "team-notes", title: "Team Notes", icon: "", order: 30,
                screen: .board(
                    page: "team-notes", board: DemoMode.boardsFolder + "/boards/home/team-notes.yml",
                    defaultBoard: nil)),
            AppEntry(
                id: "docs", title: "Docs", icon: "book", rail: false,
                screen: .web(
                    url: URL(string: "https://docs.example.com")!,
                    profile: UUID(uuidString: "5E4D3C2B-1A0F-4E9D-8C7B-6A5F4E3D2C1B")!)),
        ])
    }

    /// More apps than the rail has room for, to check that it scrolls.
    static var manyApps: AppCatalog {
        let names = ["Mail", "Calendar", "Tickets", "Wiki", "Builds", "Metrics", "Logs", "Billing", "Design",
                     "Support", "Roadmap", "Releases", "On Call", "Incidents"]
        return AppCatalog(apps: appCatalog.apps + names.enumerated().map { index, name in
            AppEntry(
                id: HomePages.slug(name), title: name, icon: "", order: 100 + index,
                screen: .board(
                    page: HomePages.slug(name), board: DemoMode.boardsFolder + "/boards/home/\(HomePages.slug(name)).yml",
                    defaultBoard: nil))
        })
    }
}

/// The apps walk (`DEVMACHINE_DEMO_WALK=apps`): Home with two apps on the
/// rail after the built-in places, the web app's page, the board a package
/// ships opened as a page of Home, and the same places with floating panels
/// off. `DEVMACHINE_DEMO_APP_FORGET=1` deletes the web app's cookies and
/// storage before its page opens, the way removing the app does.
@MainActor
enum DemoApps {
    static let screens: [DemoSnapshots.Screen] = [
        DemoSnapshots.Screen(id: "apps-rail", fileName: "220-apps-rail.png", settleNanoseconds: 700_000_000),
        DemoSnapshots.Screen(id: "apps-web", fileName: "221-apps-web.png", settleNanoseconds: 2_500_000_000),
        DemoSnapshots.Screen(id: "apps-board", fileName: "222-apps-board.png", settleNanoseconds: 1_200_000_000),
        DemoSnapshots.Screen(id: "apps-back-to-web", fileName: "223-apps-back-to-web.png", settleNanoseconds: 700_000_000),
        DemoSnapshots.Screen(id: "apps-sidebar-nav", fileName: "224-apps-sidebar-nav.png", settleNanoseconds: 700_000_000),
        DemoSnapshots.Screen(id: "apps-add-hover", fileName: "225-apps-add-hover.png", settleNanoseconds: 700_000_000),
        DemoSnapshots.Screen(id: "apps-overflow", fileName: "226-apps-overflow.png", settleNanoseconds: 900_000_000),
        DemoSnapshots.Screen(id: "apps-add", fileName: "227-apps-add.png", settleNanoseconds: 300_000_000),
        DemoSnapshots.Screen(id: "apps-add-symbol", fileName: "228-apps-add-symbol.png", settleNanoseconds: 300_000_000),
        DemoSnapshots.Screen(id: "apps-add-custom", fileName: "229-apps-add-custom.png", settleNanoseconds: 300_000_000),
        DemoSnapshots.Screen(
            id: "apps-add-operator-off", fileName: "230-apps-add-operator-off.png", settleNanoseconds: 300_000_000),
        DemoSnapshots.Screen(id: "apps-edit", fileName: "231-apps-edit.png", settleNanoseconds: 300_000_000),
        DemoSnapshots.Screen(id: "apps-remove", fileName: "232-apps-remove.png", settleNanoseconds: 300_000_000),
    ]

    /// The dialogs, each drawn alone: a sheet is a window of its own, which
    /// a capture of the main window never sees.
    static let sheets: Set<String> = [
        "apps-add", "apps-add-symbol", "apps-add-custom", "apps-add-operator-off", "apps-edit", "apps-remove",
    ]

    @ViewBuilder
    static func sheet(_ id: String, model: AppModel) -> some View {
        let chat = AppCatalogStore.shared.app("chat") ?? DemoData.appCatalog.apps[0]
        Group {
            switch id {
            case "apps-add-symbol":
                AppFormSheet(
                    editing: nil, onClose: {},
                    draft: AppDraft(title: "Tickets", address: "tickets.example.com", icon: "calendar"))
            case "apps-add-custom", "apps-add-operator-off":
                AppFormSheet(editing: nil, onClose: {}, kind: .custom)
            case "apps-edit":
                AppFormSheet(editing: chat, onClose: {})
            case "apps-remove":
                AppRemoveSheet(app: chat, onClose: {})
            default:
                AppFormSheet(
                    editing: nil, onClose: {}, draft: AppDraft(title: "Team Notes", address: "notes.example.com"))
            }
        }
        .environmentObject(model)
    }

    /// A capture has no pointer, so the walk shows the rail's plus itself.
    static var showsAddButton = false

    static func handles(_ id: String) -> Bool { screens.contains { $0.id == id } }

    /// The board the demo package ships beside its app, written once into
    /// the demo's own folder.
    nonisolated static let shippedBoard: String = {
        let folder = DemoMode.boardsFolder + "/packages/acme-desk/apps/status"
        let path = folder + "/board.yml"
        let board = Board(surface: DefaultBoard.surface, widgets: [
            BoardWidget(
                id: "clock", type: "devmachine-app/clock", frame: BoardFrame(x: 24, y: 24, w: 336, h: 168),
                size: "medium", z: 0),
            BoardWidget(
                id: "summary", type: "devmachine-app/summary", frame: BoardFrame(x: 384, y: 24, w: 480, h: 168),
                size: "wide", z: 1),
        ])
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? board.encodeFile().write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }()

    static func prepare(_ id: String, model: AppModel, settingsStore: SettingsStore) async {
        let apps = AppCatalogStore.shared
        func open(_ id: String) {
            if let app = apps.app(id) { model.openApp(app) }
        }
        switch id {
        case "apps-rail":
            model.goHome()
        case "apps-web":
            if ProcessInfo.processInfo.environment["DEVMACHINE_DEMO_APP_FORGET"] == "1" {
                AppWebViews.shared.forget(profile: DemoData.chatAppProfile)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            open("chat")
        case "apps-board":
            open("acme-desk/status")
        case "apps-back-to-web":
            open("chat")
        case "apps-sidebar-nav":
            guard var settings = settingsStore.settings else { return }
            settings.floatingPanels = false
            settingsStore.settings = settings
            model.settings = settings
            open("acme-desk/status")
        case "apps-add-hover", "apps-overflow":
            guard var settings = settingsStore.settings else { return }
            settings.floatingPanels = true
            settingsStore.settings = settings
            model.settings = settings
            showsAddButton = true
            if id == "apps-overflow" { apps.pin(DemoData.manyApps) }
            model.goHome()
            HomeBoardController.shared.show(.first)
        case "apps-add-operator-off":
            guard var settings = settingsStore.settings else { return }
            settings.operatorSessionEnabled = false
            settingsStore.settings = settings
            model.settings = settings
        default:
            break
        }
    }
}
