import Foundation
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
                id: "chat", title: "Chat", summary: "The team chat, signed in once",
                icon: "bubble.left.and.text.bubble.right", order: 10,
                screen: .web(url: chat, profile: chatAppProfile)),
            AppEntry(
                id: "acme-desk/status", package: "acme-desk", title: "Status", icon: "waveform.path.ecg", order: 20,
                origin: "release", trust: "official",
                screen: .board(
                    page: "acme-desk-status",
                    board: DemoMode.boardsFolder + "/boards/home/acme-desk-status.yml",
                    defaultBoard: DemoApps.shippedBoard)),
            AppEntry(
                id: "docs", title: "Docs", icon: "book", rail: false,
                screen: .web(
                    url: URL(string: "https://docs.example.com")!,
                    profile: UUID(uuidString: "5E4D3C2B-1A0F-4E9D-8C7B-6A5F4E3D2C1B")!)),
        ])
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
    ]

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
        default:
            break
        }
    }
}
