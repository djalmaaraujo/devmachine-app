import XCTest
@testable import DevmachineCore

final class HomePagesTests: XCTestCase {
    func testTheFirstPageIsHomeYmlAndAnotherLivesInTheHomeFolder() {
        XCTAssertEqual(HomePages.url(configDirectory: "/tmp/acme", page: .first).path, "/tmp/acme/boards/home.yml")
        XCTAssertEqual(
            HomePages.url(configDirectory: "/tmp/acme", page: HomePage(name: "panel")).path,
            "/tmp/acme/boards/home/panel.yml")
        XCTAssertEqual(HomePage.first.title, "Home")
        XCTAssertEqual(HomePage.first.id, "home")
        XCTAssertEqual(HomePage(name: "panel").id, "home.panel")
        XCTAssertEqual(HomePage(name: "panel").fileName, "home/panel.yml")
    }

    func testATypedNameBecomesLowerCaseLettersDigitsAndDashes() {
        XCTAssertEqual(HomePages.slug("Control Panel"), "control-panel")
        XCTAssertEqual(HomePages.slug("  Música / ação!! "), "musica-acao")
        XCTAssertEqual(HomePages.slug("a--b__c"), "a-b-c")
        XCTAssertEqual(HomePages.slug(String(repeating: "a", count: 40)).count, 32)
        XCTAssertEqual(HomePages.slug("!!!"), "")
    }

    func testANameIsRefusedWhenEmptyReservedOrTaken() {
        XCTAssertEqual(HomePages.name(from: "Panel", taken: []), .success("panel"))
        XCTAssertEqual(HomePages.name(from: "?", taken: []), .failure(.empty))
        XCTAssertEqual(HomePages.name(from: "Home", taken: []), .failure(.reserved))
        XCTAssertEqual(HomePages.name(from: "panel", taken: ["panel"]), .failure(.taken("panel")))
    }

    func testTheStoredOrderHoldsAndUnknownPagesGoLast() {
        XCTAssertEqual(HomePages.ordered(disk: ["a", "b", "c"], stored: ["c", "gone", "a", "c"]), ["c", "a", "b"])
        XCTAssertEqual(HomePages.pages(disk: ["b", "a"], stored: []).map(\.title), ["Home", "a", "b"])
        XCTAssertEqual(HomePages.pages(disk: ["b", "a"], stored: ["b", "a"]).map(\.title), ["Home", "b", "a"])
        XCTAssertEqual(HomePages.pages(disk: ["a", "b", "c"], stored: ["b", "", "a"]).map(\.title), ["b", "Home", "a", "c"])
        XCTAssertEqual(HomePages.pages(disk: ["a"], stored: ["gone", "", "a"]).map(\.title), ["Home", "a"])
        XCTAssertEqual(HomePages.pages(disk: [], stored: ["a", ""]).map(\.title), ["Home"])
    }

    func testEveryYmlInTheFolderIsAPage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        for file in ["panel.yml", "Work Stuff.yml", "notes.txt", ".hidden.yml", "panel.yml.bak"] {
            try Data().write(to: folder.appendingPathComponent(file))
        }
        XCTAssertEqual(HomePages.names(inFolder: folder), ["Work Stuff", "panel"])
        XCTAssertEqual(HomePages.names(inFolder: folder.appendingPathComponent("missing")), [])
    }

    func testAStepStopsAtBothEnds() {
        let pages = HomePages.pages(disk: ["a", "b"], stored: [])
        XCTAssertEqual(HomePages.step(1, from: .first, in: pages), HomePage(name: "a"))
        XCTAssertNil(HomePages.step(-1, from: .first, in: pages))
        XCTAssertNil(HomePages.step(1, from: HomePage(name: "b"), in: pages))
        XCTAssertNil(HomePages.step(1, from: HomePage(name: "gone"), in: pages))
    }

    func testTheStateSurvivesASaveAndABrokenFileIsTheDefault() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("home-pages.json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = HomePagesFile(fileURL: url)
        XCTAssertEqual(file.load(), HomePagesState())
        try file.save(HomePagesState(order: ["b", "a"], current: "a"))
        XCTAssertEqual(file.load(), HomePagesState(order: ["b", "a"], current: "a"))
        try Data("{".utf8).write(to: url)
        XCTAssertEqual(file.load(), HomePagesState())
        XCTAssertEqual(HomePagesFile(fileURL: nil).load(), HomePagesState())
    }
}
