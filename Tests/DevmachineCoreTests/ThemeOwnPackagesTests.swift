import XCTest
@testable import DevmachineCore

final class ThemeOwnPackagesTests: XCTestCase {
    private var config: URL!

    override func setUpWithError() throws {
        config = FileManager.default.temporaryDirectory.appendingPathComponent("ThemeOwnPackages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: config)
    }

    private func daylight() throws -> String {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/DevmachineCore/Themes/BuiltIn/daylight.yml")
        return try String(contentsOf: file, encoding: .utf8)
    }

    private func write(_ text: String, package: String, file: String) throws {
        let folder = config.appendingPathComponent("packages/\(package)/themes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent(file))
    }

    func testAThemeInALocalPackageIsReadWithItsPackageName() throws {
        try write(daylight(), package: "acme-look", file: "daylight.yml")
        try write("not a theme", package: "acme-look", file: "notes.txt")
        let catalog = ThemeCatalog.ownPackages(configDirectory: config.path)
        XCTAssertEqual(catalog.themes.map(\.id), ["acme-look/daylight"])
        XCTAssertEqual(catalog.themes.first?.origin, "local")
        XCTAssertEqual(catalog.problems, [])
    }

    func testABrokenThemeIsAProblemAndNeverHidesAGoodOne() throws {
        try write(daylight(), package: "acme-look", file: "daylight.yml")
        try write("format: 1\nname: broken\n", package: "acme-look", file: "broken.yml")
        let catalog = ThemeCatalog.ownPackages(configDirectory: config.path)
        XCTAssertEqual(catalog.themes.map(\.id), ["acme-look/daylight"])
        XCTAssertFalse(catalog.problems.isEmpty)
        XCTAssertTrue(catalog.problems.allSatisfy { $0.path.hasSuffix("broken.yml") })
    }

    func testAPackageNamedLikeTheAppsOwnIsNotRead() throws {
        try write(daylight(), package: "app", file: "daylight.yml")
        XCTAssertEqual(ThemeCatalog.ownPackages(configDirectory: config.path).themes, [])
    }

    func testWithNoPackagesFolderThereIsNothingAndNoProblem() {
        XCTAssertEqual(ThemeCatalog.ownPackages(configDirectory: config.path), ThemeCatalog())
    }
}
