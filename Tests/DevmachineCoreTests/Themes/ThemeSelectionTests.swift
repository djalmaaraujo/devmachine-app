import XCTest
@testable import DevmachineCore

final class ThemeSelectionTests: XCTestCase {
    private func harbor() throws -> DMTheme {
        try XCTUnwrap(
            ThemeCatalog.decode(ThemeFixtures.data("themes-list-format-1.json")).themes.first { $0.name == "harbor" })
    }

    func testThePickedThemeIsDrawn() throws {
        let catalog = ThemeCatalog(themes: [try harbor()])
        let available = ThemeSelection.available(catalog: catalog)
        XCTAssertEqual(available.map(\.id), ["app/obsidian", "app/daylight", "app/campfire", "acme-look/harbor"])
        XCTAssertEqual(ThemeSelection.resolve(selected: "app/daylight", available: available).id, "app/daylight")
        XCTAssertEqual(ThemeSelection.resolve(selected: "acme-look/harbor", available: available).id, "acme-look/harbor")
    }

    func testAThemeThatDisappearedFallsBackToTheDefault() {
        let available = ThemeSelection.available(catalog: ThemeCatalog())
        XCTAssertEqual(ThemeSelection.resolve(selected: "acme-look/harbor", available: available).id, "app/obsidian")
        XCTAssertEqual(ThemeSelection.resolve(selected: "", available: available).id, "app/obsidian")
        XCTAssertEqual(ThemeSelection.resolve(selected: "app/gone", available: []).id, "app/obsidian")
    }

    func testWithNoCatalogOnlyTheAppsThemesAreThere() {
        XCTAssertEqual(ThemeSelection.available(catalog: nil).map(\.id), BuiltInThemes.all.map(\.id))
    }

    func testAtLaunchTheRememberedPackageThemeIsDrawnUntilTheCatalogSaysOtherwise() throws {
        let harbor = try harbor()
        XCTAssertEqual(ThemeSelection.atLaunch(selected: harbor.id, remembered: harbor), harbor)
        XCTAssertEqual(ThemeSelection.atLaunch(selected: harbor.id, remembered: nil).id, "app/obsidian")
        XCTAssertEqual(ThemeSelection.atLaunch(selected: "app/campfire", remembered: harbor).id, "app/campfire")
        // The CLI could not say: nothing shows the theme is gone.
        XCTAssertEqual(ThemeSelection.afterCatalog(selected: harbor.id, catalog: nil, remembered: harbor), harbor)
        // The CLI listed its themes and this one is not among them.
        XCTAssertEqual(
            ThemeSelection.afterCatalog(selected: harbor.id, catalog: ThemeCatalog(), remembered: harbor).id,
            "app/obsidian")
    }

    func testAThemeIsRememberedAndReadBackUnchanged() throws {
        for theme in BuiltInThemes.all + [try harbor()] {
            XCTAssertEqual(DMTheme.remembered(from: theme.remembered()), theme, theme.id)
        }
        XCTAssertNil(DMTheme.remembered(from: nil))
        XCTAssertNil(DMTheme.remembered(from: Data("not json".utf8)))
    }
}
