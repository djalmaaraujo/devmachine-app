import XCTest
@testable import DevmachineCore

/// `themes-list-format-1.json` is a copy of the CLI's
/// `internal/themes/testdata/themes-list.json`: what `devmachine themes list
/// --format json` prints for a package `acme-look` and a package holding
/// copies of the app's three theme files.
final class ThemeCatalogTests: XCTestCase {
    private func golden() throws -> ThemeCatalog {
        try ThemeCatalog.decode(ThemeFixtures.data("themes-list-format-1.json"))
    }

    func testReadsTheGoldenCatalog() throws {
        let catalog = try golden()
        XCTAssertEqual(catalog.format, 1)
        XCTAssertEqual(catalog.problems, [])
        XCTAssertEqual(
            catalog.themes.map(\.id),
            ["acme-look/harbor", "app-builtin/campfire", "app-builtin/daylight", "app-builtin/obsidian"])
        let harbor = try XCTUnwrap(catalog.themes.first)
        XCTAssertEqual(harbor.title, "Harbor")
        XCTAssertEqual(harbor.origin, "local")
        XCTAssertEqual(harbor.path, "/config/packages/acme-look/themes/harbor.yml")
        XCTAssertNil(harbor.syntax)
        XCTAssertNotNil(harbor.terminal)
        XCTAssertFalse(harbor.isBuiltIn)
    }

    /// The CLI read copies of the app's own files: what it printed must be
    /// exactly what the app reads from them, colour by colour.
    func testTheCLIReadsTheBuiltInFilesTheWayTheAppDoes() throws {
        let catalog = try golden()
        for builtIn in BuiltInThemes.all {
            let fromCLI = try XCTUnwrap(catalog.themes.first { $0.name == builtIn.name }, builtIn.name)
            XCTAssertEqual(fromCLI.look, builtIn.look, builtIn.name)
        }
    }

    func testAThemeTheAppCannotReadIsLeftOutAndListed() throws {
        var root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: ThemeFixtures.data("themes-list-format-1.json")) as? [String: Any])
        var themes = try XCTUnwrap(root["themes"] as? [[String: Any]])
        var colors = try XCTUnwrap(themes[0]["colors"] as? [String: Any])
        colors["muted"] = "grey"
        themes[0]["colors"] = colors
        root["themes"] = themes
        root["problems"] = [["path": "/config/packages/beta/themes/dusk.yml", "line": 7, "message": "colors lacks ink"],
                            ["path": "/config/packages/gamma/themes", "message": "the themes folder is not there"]]
        let catalog = try ThemeCatalog.decode(JSONSerialization.data(withJSONObject: root))
        XCTAssertEqual(catalog.themes.count, 3)
        XCTAssertEqual(catalog.problems.count, 3)
        XCTAssertEqual(catalog.problems[0].text, "/config/packages/beta/themes/dusk.yml:7: colors lacks ink")
        XCTAssertEqual(catalog.problems[1].text, "/config/packages/gamma/themes: the themes folder is not there")
        XCTAssertEqual(catalog.problems[2].path, "/config/packages/acme-look/themes/harbor.yml")
        XCTAssertTrue(catalog.problems[2].message.contains("colors.muted"))
    }

    func testAPackageCannotTakeTheAppsOwnName() throws {
        var entry = BuiltInThemes.fallback.catalogEntry
        entry["path"] = "/config/packages/app/themes/obsidian.yml"
        let data = try JSONSerialization.data(withJSONObject: ["format": 1, "themes": [entry], "problems": []])
        let catalog = try ThemeCatalog.decode(data)
        XCTAssertEqual(catalog.themes, [])
        XCTAssertEqual(catalog.problems.count, 1)
    }

    func testANewerFormatIsNotRead() {
        let data = Data(#"{"format": 2, "themes": [], "problems": []}"#.utf8)
        XCTAssertThrowsError(try ThemeCatalog.decode(data)) {
            XCTAssertEqual($0 as? ThemeCatalog.DecodeError, .newerFormat(2))
        }
    }

    func testWhatIsNotACatalogIsNotRead() {
        for text in ["", "[]", "{}", "Error: unknown command"] {
            XCTAssertThrowsError(try ThemeCatalog.decode(Data(text.utf8)), text) {
                XCTAssertEqual($0 as? ThemeCatalog.DecodeError, .notACatalog)
            }
        }
    }

    func testNullThemesAndProblemsReadAsNone() throws {
        let catalog = try ThemeCatalog.decode(Data(#"{"format": 1, "themes": null, "problems": null}"#.utf8))
        XCTAssertEqual(catalog, ThemeCatalog(format: 1))
    }
}
