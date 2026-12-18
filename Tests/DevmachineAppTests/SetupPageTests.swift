import XCTest
import DevmachineCore
@testable import DevmachineApp

private let shipped = WallpaperPhoto(
    id: "aaa111", user: "alice", name: "Alice Stone", cdn: "photo-1", bundled: true
)
private let remote = WallpaperPhoto(id: "ccc333", user: "carol", name: "Carol Vine", cdn: "photo-3")

private let library = WallpaperLibrary(themes: [
    WallpaperTheme(id: "ocean", title: "Ocean", photos: [shipped]),
    WallpaperTheme(id: "space", title: "Space", photos: [remote])
])

private struct SetupPageLocator: ExecutableLocating {
    let available: Set<String>

    func executable(named name: String) -> URL? {
        available.contains(name) ? URL(fileURLWithPath: "/usr/local/bin/\(name)") : nil
    }
}

final class SetupPageTests: XCTestCase {
    func testDNSProvidersHasItsWords() {
        XCTAssertEqual(SettingsSection.dnsProviders.title, "DNS providers")
        XCTAssertEqual(SettingsSection.dnsProviders.systemImage, "globe")
        XCTAssertEqual(
            SettingsSection.dnsProviders.subtitle,
            "Which registrar answers for your domain names, per machine, and the tokens they use.")
    }

    func testThePackagesAndWorkspacesSectionsHaveNoSaveFooter() {
        XCTAssertFalse(SetupPage.showsFooter(for: .packages))
        XCTAssertFalse(SetupPage.showsFooter(for: .dnsProviders), "its forms confirm and save each change")
        XCTAssertFalse(SetupPage.showsFooter(for: .workspaces), "its switches save at once, its flows have buttons")
        XCTAssertTrue(SetupPage.showsFooter(for: .general))
        XCTAssertTrue(SetupPage.showsFooter(for: .healthCheck))
        XCTAssertFalse(SetupPage.showsFooter(for: .healthCheck, floating: true), "nothing on it waits for Save")
        XCTAssertFalse(SetupPage.showsFooter(for: .machines, floating: true))
        XCTAssertFalse(SetupPage.showsFooter(for: .shares, floating: true))
        XCTAssertTrue(SetupPage.showsFooter(for: .general, floating: true))
        XCTAssertTrue(SetupPage.showsFooter(for: .harnesses, floating: true), "its choices wait for Save")
        XCTAssertTrue(SetupPage.showsFooter(for: .appearance, floating: true), "the theme and sizes wait for Save")
    }

    func testOnFloatingPanelsThePagesWithButtonsDrawTheirOwnHeader() {
        for section in [SettingsSection.machines, .packages, .shares] {
            XCTAssertTrue(SetupPage.drawsOwnHeader(section, floating: true), section.rawValue)
            XCTAssertFalse(SetupPage.drawsOwnHeader(section, floating: false), section.rawValue)
        }
        XCTAssertFalse(SetupPage.drawsOwnHeader(.general, floating: true))
        XCTAssertFalse(SetupPage.drawsOwnHeader(.appearance, floating: true), "the page puts Reload in the shared header")
    }

    func testAFloatingAgentRowSaysWhatTheSwitchDoesAndWhereTheAgentRuns() {
        let claude = facade.harnesses.first { $0.id == .claude }!
        XCTAssertEqual(
            SetupPage.harnessHint(claude, canTurnOn: true, note: nil),
            "Make \(claude.shortTitle) available for session defaults and new workspaces.")
        XCTAssertEqual(
            SetupPage.harnessHint(claude, canTurnOn: true, note: "Not on this Mac"),
            "Make \(claude.shortTitle) available for session defaults and new workspaces. Not on this Mac.")
        XCTAssertTrue(SetupPage.harnessHint(claude, canTurnOn: false, note: nil).hasPrefix("Recognized in sessions."))
    }

    private let facade = HarnessSettingsFacade(
        registry: .builtIn,
        locator: SetupPageLocator(available: [])
    )

    func testLaunchOptionsContainTerminalAndEnabledHarnessesOnly() {
        let settings = AppSettings(
            opsRepoPath: "/Users/alice/dev/ops",
            hostAlias: "example-host",
            publicIP: "203.0.113.10",
            baseDomain: "example.com",
            enabledHarnesses: [.codex]
        )
        let draft = SettingsDraft(value: settings)

        let options = draft.launchOptions(using: facade, on: .remote)

        XCTAssertEqual(options.map(\.choice), [.terminal, .harness(.codex)])
        XCTAssertEqual(options.map(\.title), ["Terminal", "OpenAI Codex"])
    }

    @MainActor
    func testTheDemoShowsNoMachineYetOnlyForItsOwnShot() {
        var draft = AppSettings.empty
        draft.opsRepoPath = "/Users/alice/.config/devmachine"
        defer { DemoSnapshots.settingsNoMachine = false }
        DemoSnapshots.settingsNoMachine = false
        XCTAssertTrue(SetupPage.notices(for: draft, demo: true).isEmpty)
        DemoSnapshots.settingsNoMachine = true
        XCTAssertEqual(SetupPage.notices(for: draft, demo: true).map(\.kind), [.noMachineYet])
        XCTAssertTrue(SetupPage.issues(for: draft, demo: true).isEmpty)
    }

    func testTheThisMacPickerShowsAPlainShellForAHarnessItCannotStart() {
        let settings = AppSettings(
            opsRepoPath: "/Users/alice/dev/ops", hostAlias: "example-host",
            publicIP: "203.0.113.10", baseDomain: "example.com",
            enabledHarnesses: [.claude, .opencode], localSessionProgram: .harness(.opencode))
        let local = SettingsDraft(value: settings).launchOptions(using: facade, on: .thisMac)
        let remote = SettingsDraft(value: settings).launchOptions(using: facade, on: .remote)

        XCTAssertEqual(SetupPage.offered(settings.localSessionProgram, in: local), .terminal)
        XCTAssertEqual(SetupPage.offered(.harness(.opencode), in: remote), .harness(.opencode))
        XCTAssertEqual(SetupPage.offered(.custom("npm run dev"), in: local), .custom("npm run dev"))
        XCTAssertEqual(
            facade.remoteOnlyNote(for: .opencode, in: settings), HarnessSettingsFacade.remoteOnlyNote)
    }

    func testDisablingHarnessNormalizesEveryAffectedDraftChoice() {
        let settings = AppSettings(
            opsRepoPath: "/Users/alice/dev/ops",
            hostAlias: "example-host",
            publicIP: "203.0.113.10",
            baseDomain: "example.com",
            enabledHarnesses: [.claude, .codex],
            localSessionProgram: .harness(.codex),
            remoteSessionProgram: .harness(.codex),
            workspaceSessionPrograms: [
                "acme-devmachine": .harness(.codex),
                "beta-devmachine": .harness(.claude),
            ]
        )
        var draft = SettingsDraft(value: settings)

        let result = draft.setHarness(.codex, enabled: false, using: facade)

        XCTAssertEqual(result, .success)
        XCTAssertEqual(draft.value.enabledHarnesses, [.claude])
        XCTAssertEqual(draft.value.localSessionProgram, .terminal)
        XCTAssertEqual(draft.value.remoteSessionProgram, .terminal)
        XCTAssertEqual(draft.value.workspaceSessionPrograms, [
            "acme-devmachine": .terminal,
            "beta-devmachine": .harness(.claude),
        ])
    }

    func testHarnessOverridesUseOnlyVisibleWorkspaces() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let sourceURL = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/DevmachineApp/SetupPage.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let harnessBlock = try XCTUnwrap(
            source.range(of: "private var harnessesBlock"))
        let nextBlock = try XCTUnwrap(
            source.range(of: "private func settingsHeading", range: harnessBlock.upperBound..<source.endIndex))
        let body = source[harnessBlock.lowerBound..<nextBlock.lowerBound]

        XCTAssertTrue(body.contains("model.visibleWorkspaces"))
        XCTAssertFalse(body.contains("ForEach(model.workspaces)"))
    }

    func testAppearanceOffersTheHomeResetUnderTheWallpaper() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/DevmachineApp/SetupPage.swift"),
            encoding: .utf8)
        let wallpaper = try XCTUnwrap(source.range(of: "            wallpaperBlock\n"))
        let home = try XCTUnwrap(source.range(of: "subsection(\"Home\") { homeLayoutBlock }"))
        XCTAssertLessThan(wallpaper.lowerBound, home.lowerBound)
        XCTAssertTrue(source.contains("DMButton(\"Reset Home layout\""))
    }

    func testTheMenuBarResetsSitUnderTheirOwnHeading() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/DevmachineApp/SetupPage.swift"),
            encoding: .utf8)
        let sidebars = try XCTUnwrap(source.range(of: "subsection(\"Sidebar and Context tab\") {"))
        let menubar = try XCTUnwrap(source.range(of: "subsection(\"Menu bar\") {"))
        XCTAssertLessThan(sidebars.lowerBound, menubar.lowerBound)
        XCTAssertTrue(source.contains("stackResetBlock(DefaultStackBoard.surfaces, hint: StackBoardCopy.resetHint)"))
        XCTAssertTrue(source.contains("stackResetBlock(DefaultStackBoard.menubarSurfaces, hint: StackBoardCopy.menubarResetHint)"))
    }
}

final class SetupPageWallpaperTests: XCTestCase {
    func testTheShippedPhotoSelectsTheBundledChoice() {
        XCTAssertEqual(SetupPage.choice(for: shipped), .bundled)
    }

    func testAnyOtherPhotoSelectsItsUnsplashID() {
        XCTAssertEqual(SetupPage.choice(for: remote), .unsplash(id: "ccc333"))
    }

    func testAChoiceThatIsNoPhotoOpensTheFirstPhotoTheme() {
        for choice: WallpaperChoice in [
            .gradient(name: "ember"), .networkMap(.large), .networkMap(.compact), .image(path: "/Users/alice/dusk.jpg"),
        ] {
            XCTAssertEqual(SetupPage.openThemeID(for: choice, in: library), "ocean", "\(choice)")
        }
    }

    func testTheBundledChoiceOpensTheThemeOfTheShippedPhoto() {
        XCTAssertEqual(SetupPage.openThemeID(for: .bundled, in: library), "ocean")
    }

    func testAPhotoChoiceOpensItsOwnTheme() {
        XCTAssertEqual(SetupPage.openThemeID(for: .unsplash(id: "ccc333"), in: library), "space")
    }

    func testAnUnknownPhotoOpensTheFirstTheme() {
        XCTAssertEqual(SetupPage.openThemeID(for: .unsplash(id: "zzz999"), in: library), "ocean")
    }

    func testWithoutAnyThemeNoPhotoThemeOpens() {
        XCTAssertNil(SetupPage.openThemeID(for: .bundled, in: .empty))
    }

    func testEveryKindOfBackgroundHasACardWithATitleAndADetail() {
        for kind in WallpaperKind.allCases {
            XCTAssertFalse(SetupPage.title(of: kind).isEmpty)
            XCTAssertFalse(SetupPage.detail(of: kind).isEmpty)
        }
        XCTAssertEqual(SetupPage.title(of: .networkMapLarge), "Network map — large")
        XCTAssertEqual(SetupPage.title(of: .networkMapCompact), "Network map — compact")
        XCTAssertEqual(SetupPage.title(of: .image), "Your image")
    }

    func testTheDomainHintSaysItIsOptionalAndWhenNoMachineCanUseItYet() {
        XCTAssertTrue(SetupPage.domainHint(hasCaddyMachine: true).hasPrefix("Optional."))
        XCTAssertFalse(SetupPage.domainHint(hasCaddyMachine: true).contains("No machine has Caddy"))
        XCTAssertTrue(SetupPage.domainHint(hasCaddyMachine: false).contains("No machine has Caddy yet"))
    }

    func testSettingsHasGeneralAppearanceAndHealthCheckButNoTerminalPreviewsOrAdvanced() {
        XCTAssertEqual(
            SettingsSection.allCases.map(\.title),
            ["General", "Machines", "Workspaces", "Packages", "Hub", "DNS providers", "Coding agents", "Chats", "Shares", "Appearance", "Health check", "About"])
    }
}
