import XCTest
import WebKit
import DevmachineCore
@testable import DevmachineApp

private func webApp(_ id: String, url: String = "https://chat.example.com", profile: UUID = UUID(), rail: Bool = true) -> AppEntry {
    AppEntry(id: id, title: id.capitalized, icon: "globe", rail: rail, screen: .web(url: URL(string: url)!, profile: profile))
}

private func boardApp(_ id: String, page: String, board: String = "/config/boards/home/x.yml") -> AppEntry {
    AppEntry(id: id, title: id.capitalized, icon: "chart.bar", screen: .board(page: page, board: board, defaultBoard: nil))
}

private func listing(_ apps: [[String: Any]], problems: [[String: Any]] = []) -> Data {
    try! JSONSerialization.data(withJSONObject: ["format": 1, "apps": apps, "problems": problems])
}

private func webJSON(_ id: String, profile: UUID, available: Bool = true) -> [String: Any] {
    ["id": id, "title": id, "available": available,
     "screen": ["kind": "web", "url": "https://chat.example.com", "profile": profile.uuidString.lowercased()]]
}

private final class Readings: @unchecked Sendable {
    private let lock = NSLock()
    private var next: Result<AppCatalogStore.Reading, Error> = .success(.init())

    func set(_ data: Data?) { lock.withLock { next = .success(.init(data: data)) } }
    func fail() { lock.withLock { next = .failure(CocoaError(.fileNoSuchFile)) } }
    func read() throws -> AppCatalogStore.Reading { try lock.withLock { try next.get() } }
}

@MainActor
final class AppPlacesTests: XCTestCase {
    func testAnAppsPageIsNoBuiltInPlace() {
        XCTAssertNil(AppRail.Place.current(mode: .code, page: .app("chat"), hasSelection: true))
    }

    func testAWebAppIsLitOnItsOwnPage() {
        let apps = [webApp("chat"), boardApp("status", page: "status")]
        XCTAssertEqual(AppPlaces.selection(place: nil, page: .app("chat"), homePage: nil, apps: apps), .app("chat"))
        XCTAssertEqual(AppPlaces.selection(place: nil, page: .app("gone"), homePage: nil, apps: apps), AppPlaces.Selection.none)
    }

    func testABoardAppIsLitWhileHomeShowsItsPageAndHomeIsNot() {
        let apps = [webApp("chat"), boardApp("status", page: "status")]
        XCTAssertEqual(AppPlaces.selection(place: .home, page: nil, homePage: "status", apps: apps), .app("status"))
        XCTAssertEqual(AppPlaces.selection(place: .home, page: nil, homePage: "other", apps: apps), .place(.home))
        XCTAssertEqual(AppPlaces.selection(place: .home, page: nil, homePage: nil, apps: apps), .place(.home))
        XCTAssertEqual(AppPlaces.selection(place: .sessions, page: nil, homePage: "status", apps: apps), .place(.sessions))
    }

    func testASymbolMacOSDoesNotHaveFallsBackToTheScreenKinds() {
        XCTAssertEqual(AppPlaces.symbol(for: webApp("chat")), "globe")
        let odd = AppEntry(
            id: "odd", title: "Odd", icon: "no.such.symbol.anywhere",
            screen: .board(page: "odd", board: "/config/boards/home/odd.yml", defaultBoard: nil))
        XCTAssertEqual(AppPlaces.symbol(for: odd), "square.grid.2x2")
    }

    func testThePaletteOffersEveryAppOnTheRailOrNot() {
        var context = PaletteContext()
        context.apps = [webApp("chat"), webApp("docs", rail: false)]
        let commands = CommandRegistry.appCommands(context)
        XCTAssertEqual(commands.map(\.id), ["go.app.chat", "go.app.docs"])
        XCTAssertEqual(commands.map(\.action), [.openApp("chat"), .openApp("docs")])
        XCTAssertNotNil(CommandRegistry.commands(in: context).first { $0.id == "go.app.docs" })
    }

    func testTheWalkOpensTheRailAWebAppABoardAndTheSidebarsList() {
        XCTAssertEqual(
            DemoSnapshots.walk(environment: ["DEVMACHINE_DEMO_WALK": "apps"]).map(\.id),
            ["apps-rail", "apps-web", "apps-board", "apps-back-to-web", "apps-sidebar-nav"])
    }
}

@MainActor
final class AppModelAppsTests: XCTestCase {
    private func model() -> AppModel { AppModel(store: SessionStore(runner: BlockingRunner(output: ""))) }

    func testAWebAppOpensAsAPage() {
        let model = model()
        model.openApp(webApp("chat"))
        XCTAssertEqual(model.activePage, .app("chat"))
        XCTAssertEqual(model.appMode, .code)
    }

    func testAnAppThatLeftTheListLeavesItsPage() {
        let model = model()
        model.openApp(webApp("chat"))
        model.leaveMissingApp(listed: [webApp("docs")])
        XCTAssertNil(model.activePage)
    }

    func testAnAppStillListedKeepsItsPage() {
        let model = model()
        model.openApp(webApp("chat"))
        model.leaveMissingApp(listed: [webApp("chat")])
        XCTAssertEqual(model.activePage, .app("chat"))
    }

    func testABoardAppWithNoConfigurationFolderSaysSoAndOpensNothing() {
        let model = model()
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString)")
        model.showPage(.stats)
        model.openApp(boardApp("status", page: "status", board: missing.appendingPathComponent("boards/home/status.yml").path))
        XCTAssertEqual(model.activePage, .stats)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }
}

@MainActor
final class AppCatalogStoreTests: XCTestCase {
    private let readings = Readings()
    private var forgotten: [UUID] = []
    private var removalWorks = true
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "app.devmachine.mac.tests.\(UUID().uuidString)")
    }

    private func store() -> AppCatalogStore {
        let readings = self.readings
        return AppCatalogStore(
            read: { try readings.read() }, defaults: defaults,
            forget: { [weak self] profile, done in
                self?.forgotten.append(profile)
                done(self?.removalWorks ?? true)
            })
    }

    func testTheListComesFromTheCLI() async {
        let store = store()
        readings.set(listing([webJSON("chat", profile: UUID())]))
        await store.reload()
        XCTAssertEqual(store.rail.map(\.id), ["chat"])
        XCTAssertNotNil(store.app("chat"))
    }

    func testTheLastListIsThereOnTheNextLaunchBeforeTheCLIAnswers() async {
        readings.set(listing([webJSON("chat", profile: UUID())]))
        await store().reload()
        readings.fail()
        XCTAssertEqual(store().rail.map(\.id), ["chat"])
    }

    func testAFailedReadKeepsTheList() async {
        let store = store()
        readings.set(listing([webJSON("chat", profile: UUID())]))
        await store.reload()
        readings.fail()
        await store.reload()
        XCTAssertEqual(store.rail.map(\.id), ["chat"])
        XCTAssertTrue(forgotten.isEmpty)
    }

    func testACLIFromBeforeAppsIsNoListNotAnEmptyOne() async {
        let store = store()
        let profile = UUID()
        readings.set(listing([webJSON("chat", profile: profile)]))
        await store.reload()
        readings.set(nil)
        await store.reload()
        XCTAssertEqual(store.rail.map(\.id), ["chat"])
        XCTAssertTrue(forgotten.isEmpty)
    }

    func testRemovingAnAppForgetsItsCookiesAndStorage() async {
        let store = store()
        let chat = UUID(), docs = UUID()
        readings.set(listing([webJSON("chat", profile: chat), webJSON("docs", profile: docs)]))
        await store.reload()
        XCTAssertTrue(forgotten.isEmpty)

        readings.set(listing([webJSON("docs", profile: docs)]))
        await store.reload()
        XCTAssertEqual(forgotten, [chat])

        await store.reload()
        XCTAssertEqual(forgotten, [chat])
    }

    func testARemovalWebKitRefusedIsAskedForAgain() async {
        let store = store()
        let chat = UUID()
        readings.set(listing([webJSON("chat", profile: chat)]))
        await store.reload()
        removalWorks = false
        readings.set(listing([]))
        await store.reload()
        removalWorks = true
        await store.reload()
        XCTAssertEqual(forgotten, [chat, chat])
        await store.reload()
        XCTAssertEqual(forgotten, [chat, chat])
    }

    func testAnAppWhoseFileDoesNotReadKeepsItsCookies() async {
        let store = store()
        let chat = UUID()
        readings.set(listing([webJSON("chat", profile: chat)]))
        await store.reload()
        readings.set(listing([], problems: [["path": "/config/apps/chat.yml", "message": "title is missing"]]))
        await store.reload()
        XCTAssertTrue(forgotten.isEmpty)
        XCTAssertTrue(store.rail.isEmpty)
    }

    func testAnAppWhosePackageLeftTheMachineKeepsItsCookies() async {
        let store = store()
        let console = UUID()
        readings.set(listing([webJSON("acme-desk/console", profile: console)]))
        await store.reload()
        readings.set(listing([webJSON("acme-desk/console", profile: console, available: false)]))
        await store.reload()
        XCTAssertTrue(forgotten.isEmpty)
        XCTAssertTrue(store.rail.isEmpty)
    }

    func testAListInAFormatThisBuildDoesNotReadChangesNothing() async {
        let store = store()
        readings.set(listing([webJSON("chat", profile: UUID())]))
        await store.reload()
        readings.set(try! JSONSerialization.data(withJSONObject: ["format": 2, "apps": [], "problems": []]))
        await store.reload()
        XCTAssertEqual(store.rail.map(\.id), ["chat"])
        XCTAssertTrue(forgotten.isEmpty)
    }
}

@MainActor
final class AppWebViewsTests: XCTestCase {
    private var removed: [UUID] = []
    private var stores: [UUID] = []

    private func views() -> AppWebViews {
        let previews = PreviewWebViews()
        return AppWebViews(
            views: { previews },
            dataStore: { [weak self] profile in
                self?.stores.append(profile)
                return .nonPersistent()
            },
            remove: { [weak self] profile, done in
                self?.removed.append(profile)
                done(true)
            })
    }

    func testAnAppKeepsOneBrowserOnItsOwnProfile() throws {
        let views = views()
        let chat = webApp("chat"), docs = webApp("docs")
        let first = try XCTUnwrap(views.session(for: chat))
        XCTAssertTrue(views.session(for: chat) === first)
        XCTAssertFalse(views.session(for: docs) === first)
        XCTAssertEqual(stores, [chat.webProfile, docs.webProfile])
        XCTAssertFalse(first.page.webView.configuration.websiteDataStore === views.session(for: docs)?.page.webView.configuration.websiteDataStore)
    }

    func testABoardAppHasNoBrowser() {
        XCTAssertNil(views().session(for: boardApp("status", page: "status")))
    }

    func testANewAddressKeepsTheBrowserAndANewProfileReplacesIt() throws {
        let views = views()
        let profile = UUID()
        let first = try XCTUnwrap(views.session(for: webApp("chat", profile: profile)))
        let moved = try XCTUnwrap(views.session(for: webApp("chat", url: "https://talk.example.com", profile: profile)))
        XCTAssertTrue(moved === first)
        XCTAssertEqual(moved.home.absoluteString, "https://talk.example.com")
        let other = try XCTUnwrap(views.session(for: webApp("chat", profile: UUID())))
        XCTAssertFalse(other === first)
    }

    func testAnAppThatLeftTheListLosesItsBrowserAndKeepsItsData() throws {
        let views = views()
        let chat = webApp("chat")
        _ = views.session(for: chat)
        views.keep(only: [])
        XCTAssertNil(views.existingSession(for: "chat"))
        XCTAssertTrue(removed.isEmpty)
    }

    func testForgettingAProfileClosesItsBrowserThenRemovesItsData() throws {
        let views = views()
        let chat = webApp("chat"), docs = webApp("docs")
        _ = views.session(for: chat)
        _ = views.session(for: docs)
        views.forget(profile: try XCTUnwrap(chat.webProfile))
        XCTAssertNil(views.existingSession(for: "chat"))
        XCTAssertNotNil(views.existingSession(for: "docs"))
        XCTAssertEqual(removed, [chat.webProfile])
    }

    func testAWindowThePageOpensSitsOverItUntilItCloses() throws {
        let views = views()
        let session = try XCTUnwrap(views.session(for: webApp("chat")))
        let opened = session.page.openWindow(
            to: URL(string: "https://login.example.com"), configuration: session.page.webView.configuration)
        XCTAssertNotNil(opened)
        XCTAssertEqual(session.popups.count, 1)
        XCTAssertTrue(session.front.isPopup)
        XCTAssertTrue(session.front.webView === opened)

        session.front.onClose?()
        XCTAssertTrue(session.popups.isEmpty)
        XCTAssertTrue(session.front === session.page)
    }

    func testThePageKnowsItsAddressSoReloadWorksAfterAFailedFirstLoad() throws {
        let session = try XCTUnwrap(views().session(for: webApp("chat", url: "http://127.0.0.1:9/")))
        session.loadIfNeeded()
        session.page.webView.stopLoading()
        session.page.reload()
        XCTAssertTrue(session.page.webView.isLoading)
    }
}
