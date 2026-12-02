import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

private final class ThemesRunner: CommandRunner, @unchecked Sendable {
    let result: (stdout: String, stderr: String, exitCode: Int32)
    private let lock = NSLock()
    private var stored: [[String]] = []

    init(_ result: (String, String, Int32)) { self.result = result }

    var calls: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func run(executable: String, args: [String], environment: [String: String]?) throws -> String {
        try runCapturing(executable: executable, args: args, environment: environment).stdout
    }

    func runCapturing(executable: String, args: [String], environment: [String: String]?) throws
        -> (stdout: String, stderr: String, exitCode: Int32) {
        lock.lock()
        stored.append(args)
        lock.unlock()
        return result
    }

    func runCapturing(
        executable: String, args: [String], environment: [String: String]?, input: Data?,
        onBytesWritten: (@Sendable (Int) -> Void)?
    ) throws -> (stdout: String, stderr: String, exitCode: Int32) {
        try runCapturing(executable: executable, args: args, environment: environment)
    }
}

/// Holds what the next read of the catalog answers.
private final class CatalogBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ThemeCatalog?

    init(_ catalog: ThemeCatalog?) { stored = catalog }

    var catalog: ThemeCatalog? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

@MainActor
final class ThemeStoreTests: XCTestCase {
    private func harbor() throws -> DMTheme {
        var entry = BuiltInThemes.all[2].catalogEntry
        entry["package"] = "acme-look"
        entry["theme"] = "harbor"
        entry["title"] = "Harbor"
        entry["origin"] = "local"
        return try ThemeReader.read(catalogEntry: entry)
    }

    private func defaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "app.devmachine.mac.tests.themes.\(UUID().uuidString)"))
    }

    // MARK: - Failing open

    func testWithACLIThatHasNoThemesCommandOnlyTheBuiltInsShowAndNothingFails() async {
        let runner = ThemesRunner(("", "Error: unknown command \"themes\" for \"devmachine\"", 1))
        let store = ThemeStore(read: {
            ThemeStore.read { DevmachineCLI(executable: "/opt/homebrew/bin/devmachine", runner: runner) }
        })
        await store.reload()
        XCTAssertEqual(runner.calls, [["themes", "list", "--format", "json"], ["--format", "json", "config", "path"]])
        XCTAssertEqual(store.themes.map(\.id), ["app/obsidian", "app/daylight", "app/campfire"])
        XCTAssertEqual(store.problems, [])
        XCTAssertNil(store.catalog)
        XCTAssertFalse(store.selectionIsMissing)
        XCTAssertEqual(store.active.id, "app/obsidian")
    }

    func testAnOlderCLIAnswersNilNotAnError() throws {
        let runner = ThemesRunner(("", "Error: unknown command \"themes\" for \"devmachine\"", 1))
        let cli = DevmachineCLI(executable: "/opt/homebrew/bin/devmachine", runner: runner)
        XCTAssertNil(try cli.themesList())
    }

    func testNoCLIAtAllAFailedRunAndUnreadableOutputAllFailOpen() {
        XCTAssertNil(ThemeStore.read { throw DevmachineCLIError.executableNotFound([]) })
        for result in [("", "boom", Int32(1)), ("not json", "", 0), (#"{"format": 9, "themes": []}"#, "", 0)] {
            let runner = ThemesRunner(result)
            XCTAssertNil(ThemeStore.read { DevmachineCLI(executable: "/opt/homebrew/bin/devmachine", runner: runner) })
        }
    }

    func testACLIThatListsThemesAddsThemAfterTheBuiltIns() async throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "format": 1, "packages_release": "v40", "themes": [try harbor().catalogEntry], "problems": []
        ])
        let runner = ThemesRunner((String(decoding: data, as: UTF8.self), "", 0))
        let store = ThemeStore(read: {
            ThemeStore.read { DevmachineCLI(executable: "/opt/homebrew/bin/devmachine", runner: runner) }
        })
        await store.reload()
        XCTAssertEqual(store.themes.map(\.id), ["app/obsidian", "app/daylight", "app/campfire", "acme-look/harbor"])
    }

    // MARK: - Picking

    func testPickingAThemeDrawsItAtOnce() {
        let runtime = ThemeRuntime()
        let store = ThemeStore(runtime: runtime)
        XCTAssertEqual(runtime.current.id, "app/obsidian")
        store.select("app/daylight")
        XCTAssertEqual(store.active.id, "app/daylight")
        XCTAssertEqual(runtime.current.id, "app/daylight")
        XCTAssertEqual(runtime.colorScheme, .light)
    }

    func testAPreviewIsDrawnAndDroppedWithoutChangingTheSavedTheme() {
        let runtime = ThemeRuntime()
        let store = ThemeStore(runtime: runtime, selected: "app/campfire")
        store.preview("app/daylight")
        XCTAssertEqual(runtime.current.id, "app/daylight")
        XCTAssertEqual(store.selectedID, "app/campfire")
        XCTAssertEqual(store.shownID, "app/daylight")
        store.preview(nil)
        XCTAssertEqual(runtime.current.id, "app/campfire")
        store.preview("app/daylight")
        store.select("app/daylight")
        XCTAssertNil(store.previewID)
        XCTAssertEqual(runtime.current.id, "app/daylight")
    }

    func testAnEmptyChoiceIsTheDefault() {
        let store = ThemeStore(selected: "app/campfire")
        store.select("")
        XCTAssertEqual(store.active.id, ThemeFormat.defaultThemeID)
    }

    // MARK: - A theme that disappears

    func testWhenThePickedThemeDisappearsTheDefaultIsDrawnAndTheChoiceIsKept() async throws {
        let harbor = try harbor()
        let box = CatalogBox(ThemeCatalog(themes: [harbor]))
        let runtime = ThemeRuntime()
        let store = ThemeStore(runtime: runtime, selected: harbor.id, read: { box.catalog })
        XCTAssertEqual(runtime.current.id, "app/obsidian", "nothing is known of the package theme yet")
        await store.reload()
        XCTAssertEqual(runtime.current.id, harbor.id)
        XCTAssertFalse(store.selectionIsMissing)

        box.catalog = ThemeCatalog()
        await store.reload()
        XCTAssertEqual(runtime.current.id, "app/obsidian")
        XCTAssertTrue(store.selectionIsMissing)
        XCTAssertEqual(store.selectedID, harbor.id, "the choice stays, so the theme returns with its package")

        box.catalog = ThemeCatalog(themes: [harbor])
        await store.reload()
        XCTAssertEqual(runtime.current.id, harbor.id)
    }

    func testAFailedReadKeepsTheThemesThereWere() async throws {
        let harbor = try harbor()
        let box = CatalogBox(ThemeCatalog(themes: [harbor]))
        let store = ThemeStore(selected: harbor.id, read: { box.catalog })
        await store.reload()
        box.catalog = nil
        await store.reload()
        XCTAssertEqual(store.active.id, harbor.id)
        XCTAssertEqual(store.themes.count, 4)
    }

    func testThePackageThemeIsRememberedForTheNextLaunch() async throws {
        let harbor = try harbor()
        let defaults = try defaults()
        let first = ThemeStore(selected: harbor.id, defaults: defaults, read: { ThemeCatalog(themes: [harbor]) })
        await first.reload()
        XCTAssertNotNil(defaults.data(forKey: ThemeStore.rememberedKey))

        // Next launch, before the catalog is read, and with a CLI that cannot say.
        let second = ThemeStore(selected: harbor.id, defaults: defaults, read: { nil })
        XCTAssertEqual(second.active.id, harbor.id)
        await second.reload()
        XCTAssertEqual(second.active.id, harbor.id)

        // The catalog was read and the theme is gone: forgotten.
        let third = ThemeStore(selected: harbor.id, defaults: defaults, read: { ThemeCatalog() })
        await third.reload()
        XCTAssertEqual(third.active.id, "app/obsidian")
        XCTAssertNil(defaults.data(forKey: ThemeStore.rememberedKey))
    }

    func testProblemsOfTheCatalogAreKeptForSettings() async {
        let problem = ThemeCatalogProblem(path: "/Users/alice/.config/devmachine/packages/acme-look/themes/dusk.yml", line: 4, message: "colors lacks ink")
        let store = ThemeStore(read: { ThemeCatalog(problems: [problem]) })
        await store.reload()
        XCTAssertEqual(store.problems, [problem])
        XCTAssertEqual(ThemeSettingsView.problemsTitle(1), "1 theme could not be read")
        XCTAssertEqual(ThemeSettingsView.problemsTitle(2), "2 themes could not be read")
    }

    // MARK: - Settings

    func testTheSettingsNoteNamesAMissingTheme() async throws {
        let store = ThemeStore(selected: "acme-look/harbor", read: { ThemeCatalog() })
        XCTAssertNil(ThemeSettingsView.missingNote(selected: "acme-look/harbor", store: store))
        await store.reload()
        let note = try XCTUnwrap(ThemeSettingsView.missingNote(selected: "acme-look/harbor", store: store))
        XCTAssertTrue(note.contains("acme-look/harbor"))
        XCTAssertNil(ThemeSettingsView.missingNote(selected: "app/daylight", store: store))
    }

    func testACardSaysWhereAThemeComesFrom() throws {
        XCTAssertTrue(ThemeSettingsView.detail(of: BuiltInThemes.fallback).hasPrefix("Built in. "))
        XCTAssertTrue(ThemeSettingsView.detail(of: try harbor()).hasPrefix("From acme-look. "))
    }

    func testUsageColoursFollowTheTheme() {
        let daylight = BuiltInThemes.all[1]
        XCTAssertEqual(ThemeStore.usageColors(for: daylight).background, Color(daylight.color(.content)))
        XCTAssertNotEqual(
            ThemeStore.usageColors(for: daylight), ThemeStore.usageColors(for: BuiltInThemes.fallback))
    }
}

@MainActor
final class ThemeRuntimeTests: XCTestCase {
    func testTokensAndRadiiComeFromTheThemeBeingDrawn() {
        let runtime = ThemeRuntime()
        let campfire = BuiltInThemes.all[2]
        XCTAssertEqual(runtime.color(.content), Color(BuiltInThemes.fallback.color(.content)))
        let before = runtime.revision
        runtime.apply(campfire)
        XCTAssertEqual(runtime.color(.content), Color(campfire.color(.content)))
        XCTAssertEqual(runtime.radius(.card), 18)
        XCTAssertEqual(runtime.revision, before + 1)
        runtime.apply(campfire)
        XCTAssertEqual(runtime.revision, before + 1, "the same theme again changes nothing")
    }

    func testTheSharedTokensReadTheDefaultTheme() {
        let theme = ThemeRuntime.shared.current
        XCTAssertEqual(Color.dmMuted, Color(theme.color(.muted)))
        XCTAssertEqual(Color.dmContentBgHex, theme.color(.content).rgbHex)
        XCTAssertEqual(DMRadius.card, CGFloat(theme.radius(.card)))
    }

    func testAReadInsideObservationTrackingIsToldOfAChange() {
        let runtime = ThemeRuntime()
        let changed = expectation(description: "the read is invalidated")
        withObservationTracking {
            _ = runtime.color(.muted)
        } onChange: {
            changed.fulfill()
        }
        runtime.apply(BuiltInThemes.all[1])
        wait(for: [changed], timeout: 1)
    }

    func testAChangeIsAnnouncedForAppKitCode() {
        let runtime = ThemeRuntime()
        let posted = expectation(forNotification: ThemeRuntime.didChange, object: runtime)
        runtime.apply(BuiltInThemes.all[1])
        wait(for: [posted], timeout: 1)
    }

    func testTextOnAFillIsWhicheverOfInkAndContentReadsBest() {
        for theme in BuiltInThemes.all {
            for fill in [ThemeColorToken.warning, .shade, .success, .danger] {
                let over = theme.color(fill).composited(over: theme.color(.content))
                let best = max(theme.color(.ink).contrast(on: over), theme.color(.content).contrast(on: over))
                XCTAssertGreaterThanOrEqual(best, 4.5, "\(theme.id) on \(fill.rawValue)")
            }
        }
    }

    func testATerminalTakesTheThemesColoursOrTheAppsOwn() throws {
        let obsidian = TerminalColors(theme: BuiltInThemes.fallback)
        XCTAssertEqual(obsidian.ansi?.count, 16)
        XCTAssertEqual(obsidian.background, BuiltInThemes.fallback.color(.content).nsColor)
        let source = try XCTUnwrap(BuiltInThemes.source(named: "obsidian"))
        let cut = try XCTUnwrap(source.range(of: "\nterminal:")).lowerBound
        let bare = try ThemeReader.read(yaml: String(source[..<cut]) + "\n", package: "acme-look", fileName: "obsidian")
        let plain = TerminalColors(theme: bare)
        XCTAssertNil(plain.ansi)
        XCTAssertEqual(plain.foreground, bare.color(.text).nsColor)
    }

    func testCodeTakesTheThemesSyntaxColoursOrAtomOne() throws {
        let css = SyntaxColors.highlight(for: BuiltInThemes.fallback).css
        XCTAssertTrue(css.contains(".hljs{color:#d0d3d8}"))
        XCTAssertTrue(css.contains(".hljs-comment,.hljs-quote{color:#6f747d}"))
        let source = try XCTUnwrap(BuiltInThemes.source(named: "daylight"))
        let cut = try XCTUnwrap(source.range(of: "\nsyntax:")).lowerBound
        let bare = try ThemeReader.read(yaml: String(source[..<cut]) + "\n", package: "acme-look", fileName: "daylight")
        XCTAssertEqual(SyntaxColors.highlight(for: bare), .light(.atomOne))
    }
}
