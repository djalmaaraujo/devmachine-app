import XCTest
@testable import DevmachineCore

/// `apps-list-format-1.json` is a copy of the CLI's
/// `internal/apps/testdata/apps-list.json`: what `devmachine apps list
/// --format json` prints. Change one, copy it to the other.
final class AppCatalogTests: XCTestCase {
    private func golden() throws -> AppCatalog {
        try AppCatalog.decode(ThemeFixtures.data("apps-list-format-1.json"))
    }

    func testTheCLIsListDecodesInRailOrder() throws {
        let catalog = try golden()
        XCTAssertEqual(catalog.format, AppCatalog.format)
        XCTAssertEqual(catalog.apps.map(\.id), ["acme-desk/status", "chat", "acme-desk/console", "notes"])
        XCTAssertEqual(catalog.onRail.map(\.title), ["Chat", "Console", "Team Notes"])
        XCTAssertEqual(catalog.apps.last?.icon, "")
        XCTAssertEqual(catalog.problems.map(\.message), [
            "screen is missing: write screen: {kind: web, url: https://example.com}",
        ])
        XCTAssertFalse(catalog.isComplete)
    }

    func testAWebAppCarriesItsAddressAndItsProfile() throws {
        let chat = try XCTUnwrap(golden().apps.first { $0.id == "chat" })
        XCTAssertEqual(chat.screen, .web(
            url: try XCTUnwrap(URL(string: "https://chat.example.com")),
            profile: try XCTUnwrap(UUID(uuidString: "0B9D6A1E-6F0C-4C58-9D5E-2F1A7C3B4D5E"))))
        XCTAssertEqual(chat.icon, "bubble.left.and.bubble.right")
        XCTAssertEqual(chat.sourceLabel, "The team chat, signed in once.")
    }

    func testABoardAppCarriesItsPageAndTheBoardItStartsAs() throws {
        let status = try XCTUnwrap(golden().apps.first { $0.id == "acme-desk/status" })
        XCTAssertEqual(status.screen, .board(
            page: "acme-desk-status", board: "/config/boards/home/acme-desk-status.yml",
            defaultBoard: "/config/cache/packages/v40/packages/acme-desk/apps/status/board.yml"))
        XCTAssertFalse(status.rail)
        XCTAssertEqual(status.boardPage, "acme-desk-status")
        XCTAssertEqual(status.sourceLabel, "from package acme-desk")
    }

    private func catalog(_ apps: String, problems: String = "[]") throws -> AppCatalog {
        try AppCatalog.decode(Data(#"{"format": 1, "apps": [\#(apps)], "problems": \#(problems)}"#.utf8))
    }

    private func app(_ id: String, screen: String, more: String = "") -> String {
        #"{"id": "\#(id)", "title": "\#(id)", "screen": \#(screen)\#(more)}"#
    }

    private let web = #"{"kind": "web", "url": "https://chat.example.com", "profile": "0b9d6a1e-6f0c-4c58-9d5e-2f1a7c3b4d5e"}"#

    func testAnAppThisBuildCannotOpenIsLeftOutNotAFailure() throws {
        let catalog = try catalog([
            app("chat", screen: web),
            app("native", screen: #"{"kind": "native"}"#),
            app("file", screen: #"{"kind": "web", "url": "file:///etc/passwd", "profile": "0b9d6a1e-6f0c-4c58-9d5e-2f1a7c3b4d5e"}"#),
            app("anonymous", screen: #"{"kind": "web", "url": "https://chat.example.com"}"#),
            app("first-home", screen: #"{"kind": "board", "page": "home", "board": "/config/boards/home.yml"}"#),
            app("escaping", screen: #"{"kind": "board", "page": "../x", "board": "/config/boards/x.yml"}"#),
        ].joined(separator: ","))
        XCTAssertEqual(catalog.apps.count, 6)
        XCTAssertEqual(catalog.shown.map(\.id), ["chat"])
    }

    func testSidebarIsReadAndItsOldNameRailStillIs() throws {
        let named = try catalog([
            app("new", screen: web, more: #", "sidebar": false, "rail": true"#),
            app("old", screen: web, more: #", "rail": false"#),
            app("neither", screen: web),
        ].joined(separator: ","))
        XCTAssertEqual(named.apps.map(\.rail), [false, false, true])
    }

    func testAPackagesAppShowsOnlyOnceThePackageIsInUse() throws {
        let catalog = try catalog(app(
            "acme-desk/console", screen: web,
            more: #", "package": "acme-desk", "trust": "third-party", "available": false, "unavailable_reason": "add the package""#))
        XCTAssertTrue(catalog.shown.isEmpty)
        XCTAssertEqual(catalog.apps.first?.sourceLabel, "from third-party package acme-desk")
    }

    func testAProfileIsForgottenOnlyWhenTheWholeListSaysItsAppIsGone() throws {
        let kept = try XCTUnwrap(UUID(uuidString: "0B9D6A1E-6F0C-4C58-9D5E-2F1A7C3B4D5E"))
        let gone = UUID()
        let whole = try catalog(app("chat", screen: web))
        XCTAssertEqual(AppProfiles.orphans(known: [kept, gone], catalog: whole), [gone])

        let partial = try catalog(
            app("chat", screen: web), problems: #"[{"path": "/config/apps/talk.yml", "message": "title is missing"}]"#)
        XCTAssertEqual(AppProfiles.orphans(known: [kept, gone], catalog: partial), [])
    }

    func testAnAppThatIsOnlyUnavailableKeepsItsProfile() throws {
        let profile = try XCTUnwrap(UUID(uuidString: "0B9D6A1E-6F0C-4C58-9D5E-2F1A7C3B4D5E"))
        let catalog = try catalog(app("acme-desk/console", screen: web, more: #", "available": false"#))
        XCTAssertEqual(AppProfiles.orphans(known: [profile], catalog: catalog), [])
    }

    func testAnAddressThisBuildRefusesStillKeepsItsProfile() throws {
        let profile = try XCTUnwrap(UUID(uuidString: "0B9D6A1E-6F0C-4C58-9D5E-2F1A7C3B4D5E"))
        let catalog = try catalog(app(
            "odd", screen: #"{"kind": "web", "url": "ftp://files.example.com", "profile": "0b9d6a1e-6f0c-4c58-9d5e-2f1a7c3b4d5e"}"#))
        XCTAssertTrue(catalog.shown.isEmpty)
        XCTAssertEqual(AppProfiles.orphans(known: [profile], catalog: catalog), [])
    }
}
