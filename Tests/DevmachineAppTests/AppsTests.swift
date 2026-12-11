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
        XCTAssertEqual(commands.map(\.id), ["go.app.chat", "go.app.docs", "action.add-app"])
        XCTAssertEqual(commands.map(\.action), [.openApp("chat"), .openApp("docs"), .addApp])
        XCTAssertNotNil(CommandRegistry.commands(in: context).first { $0.id == "go.app.docs" })
    }

    func testTheWalkOpensTheRailAWebAppABoardAndTheSidebarsList() {
        XCTAssertEqual(
            DemoSnapshots.walk(environment: ["DEVMACHINE_DEMO_WALK": "apps"]).map(\.id),
            ["apps-rail", "apps-web", "apps-board", "apps-back-to-web", "apps-sidebar-nav", "apps-add-hover",
             "apps-overflow", "apps-add", "apps-add-symbol", "apps-add-custom", "apps-add-operator-off",
             "apps-edit", "apps-remove"])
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

private final class FakeSite: @unchecked Sendable {
    private let lock = NSLock()
    private var pages: [String: Data] = [:]
    private var asked: [String] = []

    func serve(_ address: String, _ data: Data) { lock.withLock { pages[address] = data } }
    func clear() { lock.withLock { pages = [:] } }
    var requests: [String] { lock.withLock { asked } }

    var fetcher: AppFaviconStore.Fetcher {
        AppFaviconStore.Fetcher { [self] url in
            lock.withLock {
                asked.append(url.absoluteString)
                return pages[url.absoluteString]
            }
        }
    }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

@MainActor
final class AppFaviconStoreTests: XCTestCase {
    private let site = FakeSite()
    private let clock = Clock()
    private var folder: URL!
    private let page = URL(string: "https://chat.example.com/")!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("favicons-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func store() -> AppFaviconStore {
        let clock = self.clock
        return AppFaviconStore(folder: folder, fetcher: site.fetcher, now: { clock.now })
    }

    private func picture(_ side: Int = 16) -> Data {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.systemOrange.setFill()
            rect.fill()
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    }

    private func key() -> String { AppFavicon.key(for: page) }

    func testAskingNeverWaitsAndTheIconArrivesLater() async {
        site.serve("https://chat.example.com/", Data("<link rel=\"icon\" href=\"/i.png\">".utf8))
        site.serve("https://chat.example.com/i.png", picture())
        let store = store()
        XCTAssertNil(store.image(for: page))
        XCTAssertNil(store.image(for: page))
        let deadline = Date().addingTimeInterval(5)
        while store.images[key()] == nil, Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertNotNil(store.image(for: page))
        XCTAssertEqual(site.requests, ["https://chat.example.com/", "https://chat.example.com/i.png"])
    }

    func testTheIconIsKeptOnDiskAndTheSiteIsNotAskedAgainForAWeek() async {
        site.serve("https://chat.example.com/favicon.ico", picture())
        await store().refresh(key: key(), page: page)
        let asked = site.requests.count

        let next = store()
        await next.refresh(key: key(), page: page)
        XCTAssertNotNil(next.images[key()])
        XCTAssertEqual(site.requests.count, asked)

        clock.advance(AppFavicon.freshFor + 1)
        await next.refresh(key: key(), page: page)
        XCTAssertGreaterThan(site.requests.count, asked)
    }

    func testASiteWithNoIconIsLeftAloneForADayAndAnOldIconSurvivesAFailedRefresh() async {
        let store = store()
        await store.refresh(key: key(), page: page)
        XCTAssertNil(store.images[key()])
        let asked = site.requests.count
        await store.refresh(key: key(), page: page)
        XCTAssertEqual(site.requests.count, asked)

        clock.advance(AppFavicon.retryAfter + 1)
        site.serve("https://chat.example.com/favicon.ico", picture())
        await store.refresh(key: key(), page: page)
        XCTAssertNotNil(store.images[key()])

        clock.advance(AppFavicon.freshFor + 1)
        site.clear()
        await store.refresh(key: key(), page: page)
        XCTAssertNotNil(store.images[key()])
    }

    func testTwoSitesAskedAtLaunchBothFindTheIndex() async {
        let other = URL(string: "https://docs.example.com/")!
        site.serve("https://chat.example.com/favicon.ico", picture())
        site.serve("https://docs.example.com/favicon.ico", picture())
        let first = store()
        await first.refresh(key: key(), page: page)
        await first.refresh(key: AppFavicon.key(for: other), page: other)
        let asked = site.requests.count

        let next = store()
        let chatKey = key(), chatPage = page
        let one = Task { await next.refresh(key: chatKey, page: chatPage) }
        let two = Task { await next.refresh(key: AppFavicon.key(for: other), page: other) }
        await one.value
        await two.value
        XCTAssertEqual(site.requests.count, asked)
    }

    func testBytesThatAreNotAPictureAreNotAnIcon() async {
        site.serve("https://chat.example.com/favicon.ico", Data("<html>not found</html>".utf8))
        let store = store()
        await store.refresh(key: key(), page: page)
        XCTAssertNil(store.images[key()])
        XCTAssertNil(AppFaviconStore.png(from: Data("nope".utf8)))
        XCTAssertNotNil(AppFaviconStore.png(from: picture(48)))
    }

    func testThePickedSymbolWinsThenTheSiteIconThenTheInitials() async {
        site.serve("https://chat.example.com/favicon.ico", picture())
        let store = store()
        let auto = AppEntry(id: "chat", title: "Team Chat", icon: "", screen: .web(url: page, profile: UUID()))
        XCTAssertEqual(AppPlaces.icon(for: auto, favicons: store), .initials("TC"))
        await store.refresh(key: key(), page: page)
        guard case .image = AppPlaces.icon(for: auto, favicons: store) else { return XCTFail("no site icon") }

        let picked = AppEntry(id: "chat", title: "Team Chat", icon: "globe", screen: .web(url: page, profile: UUID()))
        XCTAssertEqual(AppPlaces.icon(for: picked, favicons: store), .symbol("globe"))
        let odd = AppEntry(id: "chat", title: "Team Chat", icon: "no.such.symbol.anywhere", screen: .web(url: page, profile: UUID()))
        XCTAssertEqual(AppPlaces.icon(for: odd, favicons: store), .initials("TC"))
        let board = AppEntry(
            id: "notes", title: "Notes", icon: "",
            screen: .board(page: "notes", board: "/config/boards/home/notes.yml", defaultBoard: nil))
        XCTAssertEqual(AppPlaces.icon(for: board, favicons: store), .initials("No"))
    }
}

private final class Runs: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[String]] = []
    var refusal: String?
    var all: [[String]] { lock.withLock { values } }
    func run(_ arguments: [String]) throws {
        lock.withLock { values.append(arguments) }
        if let refusal { throw DevmachineCLIError.commandFailed(refusal) }
    }
}

@MainActor
final class AppEditingTests: XCTestCase {
    private func model() -> AppModel { AppModel(store: SessionStore(runner: BlockingRunner(output: ""))) }

    func testAWriteGoesThroughTheCLIAndSaysWhatItRefused() async {
        let model = model()
        let runs = Runs()
        model.appCommand = { try runs.run($0) }
        let refusal = await model.runAppCommand(["apps", "add", "chat", "--url", "https://chat.example.com"])
        XCTAssertNil(refusal)
        XCTAssertEqual(runs.all, [["apps", "add", "chat", "--url", "https://chat.example.com"]])

        runs.refusal = "there is already an app named chat"
        let second = await model.runAppCommand(["apps", "add", "chat", "--url", "https://chat.example.com"])
        XCTAssertEqual(second, "there is already an app named chat")
    }

    func testWithTheOperatorTurnedOffNothingIsHandedOver() {
        let model = model()
        model.settings = AppSettings(
            opsRepoPath: "/Users/alice/.config/devmachine", hostAlias: "devmachine", publicIP: "203.0.113.10",
            baseDomain: "example.com", operatorSessionEnabled: false)
        var copied: [String] = []
        XCTAssertFalse(model.askOperator("make me an app", copy: { copied.append($0) }))
        XCTAssertNil(model.selection)
        XCTAssertTrue(copied.isEmpty)
    }

    func testThePaletteAndTheRailOpenTheAddDialog() {
        var context = PaletteContext()
        context.apps = []
        let add = CommandRegistry.appCommands(context).first { $0.id == "action.add-app" }
        XCTAssertEqual(add?.action, .addApp)
        XCTAssertEqual(AppSheet.add.id, "add")
        XCTAssertNotEqual(AppSheet.edit(webApp("chat")).id, AppSheet.remove(webApp("chat")).id)
    }

    func testRemovingSaysWhatGoesWithIt() {
        XCTAssertTrue(AppRemoveSheet.message(for: webApp("chat")).contains("cookies and storage are deleted"))
        XCTAssertTrue(AppRemoveSheet.message(for: boardApp("status", page: "status")).contains("page of Home stays"))
    }
}
