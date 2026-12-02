import XCTest
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class HomePagesControllerTests: XCTestCase {
    private var root: URL!
    private var config: URL { root.appendingPathComponent("config") }
    private var pagesFile: HomePagesFile { HomePagesFile(fileURL: root.appendingPathComponent("home-pages.json")) }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("HomePagesControllerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeController() -> HomeBoardController {
        let catalog = WidgetCatalogStore(read: { DemoData.widgetCatalog })
        catalog.seed(DemoData.widgetCatalog)
        let controller = HomeBoardController(
            placementsFile: WidgetPlacementsFile(fileURL: root.appendingPathComponent("widget-placements.json")),
            catalog: catalog, configPath: { nil }, pagesFile: pagesFile)
        controller.defaultBoard = { DefaultBoard.make(harnesses: ["claude"], canvasWidth: $0) }
        controller.open(configDirectory: config.path)
        return controller
    }

    private func file(_ page: String) -> URL { config.appendingPathComponent("boards/home/\(page).yml") }
    private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func testANewPageIsAnEmptyBoardInTheHomeFolderAndBecomesCurrent() throws {
        let controller = makeController()
        XCTAssertEqual(controller.pages, [.first])
        XCTAssertTrue(controller.addPage(named: "Control Panel"))
        let panel = HomePage(name: "control-panel")
        XCTAssertEqual(controller.pages, [.first, panel])
        XCTAssertEqual(controller.current, panel)
        XCTAssertEqual(controller.store?.board?.widgets, [])
        XCTAssertEqual(try BoardCodec.decode(text(file("control-panel"))), Board(surface: "home", widgets: []))
        XCTAssertEqual(controller.editFileName, "home/control-panel.yml")
    }

    func testANewPageGetsNoWidgetPlacedByItself() throws {
        let controller = makeController()
        controller.addPage(named: "panel")
        controller.applyPlaces(canvasWidth: 1280, enabledHarnesses: ["claude", "codex"])
        controller.store?.flush()
        XCTAssertEqual(controller.store?.board?.widgets, [])
    }

    func testANameThatIsTakenOrReservedIsRefusedWithAReason() {
        let controller = makeController()
        controller.addPage(named: "panel")
        XCTAssertFalse(controller.addPage(named: "Panel"))
        XCTAssertEqual(controller.pagesError, "There is already a Home named panel.")
        XCTAssertFalse(controller.addPage(named: "home"))
        XCTAssertEqual(controller.pages.count, 2)
    }

    func testChangingPageSwapsTheBoardAndWritesAPendingChangeToThePageItBelongsTo() throws {
        let controller = makeController()
        let firstBoard = try XCTUnwrap(controller.store?.board)
        XCTAssertFalse(firstBoard.widgets.isEmpty)
        controller.addPage(named: "panel")
        controller.show(.first)
        XCTAssertEqual(controller.store?.board, firstBoard)
        let removed = try XCTUnwrap(firstBoard.widgets.first?.id)
        controller.remove(removed)
        controller.show(HomePage(name: "panel"))
        XCTAssertEqual(controller.store?.board?.widgets, [])
        let onDisk = try BoardCodec.decode(text(config.appendingPathComponent("boards/home.yml")))
        XCTAssertFalse(onDisk.widgets.contains { $0.id == removed })
        XCTAssertEqual(try BoardCodec.decode(text(file("panel"))).widgets, [])
    }

    func testTheCurrentPageAndTheOrderComeBackAfterARestart() {
        let controller = makeController()
        controller.addPage(named: "a")
        controller.addPage(named: "b")
        controller.movePage(HomePage(name: "b"), by: -1)
        XCTAssertEqual(controller.pages.map(\.title), ["Home", "b", "a"])
        controller.show(HomePage(name: "a"))
        let again = makeController()
        XCTAssertEqual(again.pages.map(\.title), ["Home", "b", "a"])
        XCTAssertEqual(again.current, HomePage(name: "a"))
    }

    func testTheFirstPageMovesButIsNeverRenamedOrDeleted() {
        let controller = makeController()
        controller.addPage(named: "a")
        XCTAssertTrue(controller.canMovePage(.first, by: 1))
        XCTAssertFalse(controller.canMovePage(.first, by: -1))
        XCTAssertTrue(controller.canMovePage(HomePage(name: "a"), by: -1))
        XCTAssertFalse(controller.renamePage(.first, to: "x"))
        XCTAssertFalse(controller.deletePage(.first, trash: { _ in XCTFail("the first page was trashed") }))
        XCTAssertTrue(FileManager.default.fileExists(atPath: config.appendingPathComponent("boards/home.yml").path))
    }

    func testRenamingThePageOnScreenRenamesItsFileAndKeepsItCurrent() throws {
        let controller = makeController()
        controller.addPage(named: "a")
        XCTAssertTrue(controller.renamePage(HomePage(name: "a"), to: "Work"))
        XCTAssertEqual(controller.current, HomePage(name: "work"))
        XCTAssertEqual(controller.pages, [.first, HomePage(name: "work")])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("a").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file("work").path))
        XCTAssertEqual(controller.store?.fileURL.lastPathComponent, "work.yml")
    }

    func testDeletingThePageOnScreenTrashesItsFileAndGoesToThePageBefore() {
        let controller = makeController()
        controller.addPage(named: "a")
        controller.addPage(named: "b")
        var trashed: [String] = []
        XCTAssertTrue(controller.deletePage(HomePage(name: "b"), trash: {
            trashed.append($0.lastPathComponent)
            try FileManager.default.removeItem(at: $0)
        }))
        XCTAssertEqual(trashed, ["b.yml"])
        XCTAssertEqual(controller.current, HomePage(name: "a"))
        XCTAssertEqual(controller.pages, [.first, HomePage(name: "a")])
    }

    func testAPageFileMadeByHandShowsUpAndOneRemovedByHandSendsHomeToTheFirst() throws {
        let controller = makeController()
        controller.addPage(named: "a")
        try Data("format: 1\nsurface: home\nwidgets: []\n".utf8).write(to: file("By Hand"))
        controller.refreshPages()
        XCTAssertEqual(controller.pages.map(\.title), ["Home", "a", "By Hand"])
        try FileManager.default.removeItem(at: file("a"))
        controller.reload()
        controller.start()
        controller.reload()
        XCTAssertEqual(controller.current, .first)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("a").path))
    }

    func testADraggedDotMovesItsPageSeveralPlacesAndStopsAtTheEnds() {
        let controller = makeController()
        for name in ["a", "b", "c"] { controller.addPage(named: name) }
        controller.movePage(HomePage(name: "a"), places: 2)
        XCTAssertEqual(controller.pages.map(\.title), ["Home", "b", "c", "a"])
        controller.movePage(HomePage(name: "a"), places: -9)
        XCTAssertEqual(controller.pages.map(\.title), ["Home", "a", "b", "c"])
        controller.movePage(.first, places: 2)
        XCTAssertEqual(controller.pages.map(\.title), ["a", "b", "Home", "c"])
        XCTAssertEqual(makeController().pages.map(\.title), ["a", "b", "Home", "c"])
        controller.addPage(named: "d")
        XCTAssertEqual(controller.pages.map(\.title), ["a", "b", "Home", "c", "d"])
        XCTAssertTrue(controller.deletePage(HomePage(name: "a"), trash: { try FileManager.default.removeItem(at: $0) }))
        XCTAssertEqual(controller.pages.map(\.title), ["b", "Home", "c", "d"])
        XCTAssertEqual(HomePageDots.places(dragged: 95, slot: 44), 2)
        XCTAssertEqual(HomePageDots.places(dragged: -20, slot: 44), 0)
        XCTAssertEqual(HomePageDots.places(dragged: -30, slot: 44), -1)
    }

    func testAStepStopsAtTheEnds() {
        let controller = makeController()
        controller.addPage(named: "a")
        controller.show(.first)
        XCTAssertFalse(controller.canStep(-1))
        controller.step(-1)
        XCTAssertEqual(controller.current, .first)
        controller.step(1)
        XCTAssertEqual(controller.current, HomePage(name: "a"))
        XCTAssertEqual(controller.pageDirection, 1)
        XCTAssertFalse(controller.canStep(1))
    }
}
