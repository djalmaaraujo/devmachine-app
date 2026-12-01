import XCTest
@testable import DevmachineCore

final class ThemeReaderTests: XCTestCase {
    func testTheAppShipsThreeThemesAndTheFirstIsTheDefault() {
        XCTAssertEqual(BuiltInThemes.all.map(\.id), ["app/obsidian", "app/daylight", "app/campfire"])
        XCTAssertEqual(BuiltInThemes.fallback.id, ThemeFormat.defaultThemeID)
        XCTAssertEqual(BuiltInThemes.all.map(\.appearance), [.dark, .light, .dark])
        XCTAssertTrue(BuiltInThemes.all.allSatisfy(\.isBuiltIn))
    }

    /// The packaged app keeps the bundle in Contents/Resources; the files are
    /// read from whichever folder holds it, and a missing one is nil, not a crash.
    func testTheThemeFilesAreFoundInAnyFolderThatHoldsTheBundle() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let themes = folder.appendingPathComponent("Resources/\(BuiltInThemes.bundleName)/BuiltIn")
        try FileManager.default.createDirectory(at: themes, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "format: 1\n".write(to: themes.appendingPathComponent("dusk.yml"), atomically: true, encoding: .utf8)
        let places = [folder, folder.appendingPathComponent("Resources")]
        XCTAssertEqual(BuiltInThemes.source(named: "dusk", in: places), "format: 1\n")
        XCTAssertNil(BuiltInThemes.source(named: "dawn", in: places))
        XCTAssertNil(BuiltInThemes.source(named: "dusk", in: [folder]))
    }

    func testEveryBuiltInNamesEveryColourATerminalAndSyntax() {
        for theme in BuiltInThemes.all {
            XCTAssertEqual(Set(theme.colors.keys), Set(ThemeColorToken.allCases), theme.id)
            XCTAssertEqual(Set(theme.radii.keys), Set(ThemeRadiusToken.allCases), theme.id)
            XCTAssertEqual(theme.terminal?.ansi.count, 16, theme.id)
            XCTAssertEqual(theme.syntax.map { Set($0.keys) }, Set(ThemeSyntaxToken.allCases), theme.id)
        }
    }

    func testTheThreeLooksAreClearlyDifferent() {
        let contents = BuiltInThemes.all.map { $0.color(.content).hex }
        let accents = BuiltInThemes.all.map { $0.color(.accent).hex }
        XCTAssertEqual(Set(contents).count, 3)
        XCTAssertEqual(Set(accents).count, 3)
    }

    func testBuiltInRadiiGrowFromTheTerminalToTheBubble() {
        for theme in BuiltInThemes.all {
            let radii = ThemeRadiusToken.allCases.map(theme.radius)
            XCTAssertEqual(radii, radii.sorted(), theme.id)
            XCTAssertEqual(Set(radii).count, radii.count, theme.id)
        }
    }

    func testARadiusLeftOutTakesTheDefault() throws {
        let campfire = try XCTUnwrap(BuiltInThemes.all.first { $0.name == "campfire" })
        XCTAssertEqual(campfire.radius(.card), 18)
        XCTAssertEqual(campfire.radius(.terminal), ThemeRadiusToken.terminal.defaultValue)
        XCTAssertEqual(campfire.radius(.keyCap), 5)
    }

    func testTerminalAndSyntaxAreOptional() throws {
        var yaml = try ThemeFixtures.obsidian()
        yaml = String(yaml[..<(try XCTUnwrap(yaml.range(of: "\nradii:")).lowerBound)]) + "\n"
        let theme = try ThemeReader.read(yaml: yaml, package: "acme-look", fileName: "obsidian")
        XCTAssertEqual(theme.id, "acme-look/obsidian")
        XCTAssertNil(theme.terminal)
        XCTAssertNil(theme.syntax)
        XCTAssertEqual(theme.radius(.panel), 14)
    }

    func testAnUnknownKeyIsRefused() throws {
        let yaml = try ThemeFixtures.obsidian() + "\nfont: Menlo\n"
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["unknown key font"])
    }

    func testAMissingColourIsRefused() throws {
        let yaml = try ThemeFixtures.obsidian().replacingOccurrences(of: "  muted: \"#8A8F98\"\n", with: "")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["colors is missing muted"])
    }

    func testAnUnknownColourIsRefused() throws {
        let yaml = try ThemeFixtures.obsidian()
            .replacingOccurrences(of: "  muted: \"#8A8F98\"\n", with: "  muted: \"#8A8F98\"\n  sparkle: \"#FFFFFF\"\n")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["colors has an unknown colour sparkle"])
    }

    func testABadColourSaysHowToWriteOne() throws {
        let yaml = try ThemeFixtures.obsidian().replacingOccurrences(of: "muted: \"#8A8F98\"", with: "muted: grey")
        XCTAssertEqual(
            ThemeFixtures.problems(yaml), ["colors.muted is \"grey\": write it as \"#RRGGBB\" or \"#RRGGBBAA\""])
    }

    func testASurfaceMustBeOpaque() throws {
        let yaml = try ThemeFixtures.obsidian()
            .replacingOccurrences(of: "content: \"#0E0F11\"", with: "content: \"#0E0F11CC\"")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["colors.content must be opaque: leave the alpha out"])
    }

    func testTheNameMustMatchTheFileAndThePattern() throws {
        let yaml = try ThemeFixtures.obsidian()
        XCTAssertEqual(
            ThemeFixtures.problems(yaml, fileName: "night"),
            ["name is obsidian, but the file is night.yml: they must match"])
        let shouting = yaml.replacingOccurrences(of: "name: obsidian", with: "name: Obsidian")
        XCTAssertEqual(ThemeFixtures.problems(shouting, fileName: nil).count, 1)
    }

    func testAnotherFormatIsRefused() throws {
        let yaml = try ThemeFixtures.obsidian().replacingOccurrences(of: "format: 1", with: "format: 2")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["format is 2: this app reads 1"])
        let none = try ThemeFixtures.obsidian().replacingOccurrences(of: "format: 1\n", with: "")
        XCTAssertEqual(ThemeFixtures.problems(none), ["format is missing: write format: 1"])
    }

    func testAppearanceAndTitleAreRequired() throws {
        let yaml = try ThemeFixtures.obsidian()
            .replacingOccurrences(of: "appearance: dark", with: "appearance: dim")
            .replacingOccurrences(of: "title: Obsidian\n", with: "")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["title is missing", "appearance must be dark or light"])
    }

    func testARadiusOutOfRangeOrUnknownIsRefused() throws {
        let yaml = try ThemeFixtures.obsidian()
            .replacingOccurrences(of: "  card: 16", with: "  card: 64\n  blob: 3")
        XCTAssertEqual(
            ThemeFixtures.problems(yaml),
            ["radii has an unknown radius blob", "radii.card is 64: write a number from 0 to 40"])
    }

    func testTheTerminalNeedsSixteenColours() throws {
        let yaml = try ThemeFixtures.obsidian().replacingOccurrences(of: "    - \"#F7F8F8\"\n", with: "")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["terminal.ansi must list 16 colours"])
    }

    func testSyntaxIsAllOrNothing() throws {
        let yaml = try ThemeFixtures.obsidian().replacingOccurrences(of: "  constant: \"#00BCFE\"\n", with: "")
        XCTAssertEqual(ThemeFixtures.problems(yaml), ["syntax is missing constant"])
    }

    func testUnreadableTextIsRefusedWithTheRatio() throws {
        let yaml = try ThemeFixtures.obsidian().replacingOccurrences(of: "muted: \"#8A8F98\"", with: "muted: \"#3A3D42\"")
        let problems = ThemeFixtures.problems(yaml)
        XCTAssertEqual(problems.count, 3)
        XCTAssertEqual(problems.first, "muted on content has a contrast of 1.7: it needs 4.5 or more")
    }

    func testEveryProblemIsReportedAtOnce() throws {
        let yaml = try ThemeFixtures.obsidian()
            .replacingOccurrences(of: "muted: \"#8A8F98\"", with: "muted: grey")
            .replacingOccurrences(of: "appearance: dark", with: "appearance: dim")
            + "\nfont: Menlo\n"
        XCTAssertEqual(ThemeFixtures.problems(yaml).count, 3)
    }

    func testNotYAMLAndNotAMappingAreRefused() {
        XCTAssertEqual(ThemeFixtures.problems("- one\n- two\n"), ["a theme is a mapping of keys"])
        XCTAssertEqual(ThemeFixtures.problems("colors: [").count, 1)
    }
}
