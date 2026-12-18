import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

private struct FixedHTTP: HTTPFetching {
    func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse {
        let tag = url == ReleaseFeed.cliReleases ? "v0.8.0" : "v0.1.3"
        let body = #"{"tag_name":"\#(tag)","body":"- Faster start\n- Updates from inside the app","html_url":"https://example.com"}"#
        return HTTPResponse(status: 200, headers: [:], body: Data(body.utf8))
    }
}

private struct SilentRunner: CommandRunner {
    func run(executable: String, args: [String], environment: [String: String]?) throws -> String { "" }
}

private struct NoInstall: AppUpdateInstalling, HomebrewUpgrading {
    func install(
        release: GitHubRelease, progress: @escaping @Sendable (UpdateProgress) -> Void
    ) async throws -> ManualInstallOutcome { throw CancellationError() }
    func upgrade(brew: String, output: @escaping @Sendable (String) -> Void) async throws {}
}

@MainActor
final class UpdateViewsRenderTests: XCTestCase {
    private var suite: String?

    override func tearDown() async throws {
        guard let suite else { return }
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private struct HelperDidNotStart: Error {}

    private func controller(
        method: AppInstallMethod, relaunches: Bool = true, cli: String = "0.7.1", app: String = "0.1.2"
    ) async -> UpdateController {
        suite = TestDefaults.name()
        let updates = UpdateController(dependencies: UpdateDependencies(
            currentVersion: SemanticVersion(app),
            appFeed: ReleaseFeed(url: ReleaseFeed.appReleases, fetcher: FixedHTTP(), userAgent: "Devmachine"),
            cliFeed: ReleaseFeed(url: ReleaseFeed.cliReleases, fetcher: FixedHTTP(), userAgent: "Devmachine"),
            preferences: UpdatePreferences(defaults: UserDefaults(suiteName: suite)!),
            detectInstallMethod: { method },
            runningTeamID: "TEAM123456",
            cliVersion: { CLIVersionReading(output: cli, method: .homebrew) },
            installer: NoInstall(), homebrew: NoInstall(),
            packagesOutdated: {
                Data(#"{"pinned":"v32","latest":"v33","newer":true,"notes_url":"https://example.com/p/v33"}"#.utf8)
            },
            currentAppURL: URL(fileURLWithPath: "/Applications/Devmachine.app"),
            relaunch: { _ in if !relaunches { throw HelperDidNotStart() } }))
        await updates.check(userInitiated: true)
        return updates
    }

    private func render(_ view: some View, name: String) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.nsImage)
        XCTAssertGreaterThan(image.size.height, 0)
        if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil,
           let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-updates-\(name).png"))
        }
    }

    func testTheBannerTheDialogAndTheAboutPaneRender() async throws {
        let manual = await controller(method: .manual)
        let homebrew = await controller(method: .homebrew(brew: "/opt/homebrew/bin/brew"))
        let model = AppModel(store: SessionStore(runner: SilentRunner()))

        try render(
            UpdateBanner().environmentObject(manual).environmentObject(model)
                .padding(20).background(Color.dmContentBg),
            name: "banner")
        try render(UpdateDialog().environmentObject(manual).background(Color.dmContentBg), name: "dialog")
        try render(UpdateDialog().environmentObject(homebrew).background(Color.dmContentBg), name: "dialog-brew")
        try render(
            UpdatesSettingsView().environmentObject(homebrew)
                .frame(width: 640).padding(24).background(Color.black.opacity(0.8)),
            name: "about")
    }

    func testAnUpdateWaitingForARestartRendersEverywhere() async throws {
        let updates = await controller(method: .homebrew(brew: "/opt/homebrew/bin/brew"), relaunches: false)
        await updates.install()
        XCTAssertEqual(updates.phase, .restartNeeded("0.1.3"))
        let model = AppModel(store: SessionStore(runner: SilentRunner()))

        try render(
            UpdateBanner().environmentObject(updates).environmentObject(model)
                .padding(20).background(Color.dmContentBg),
            name: "banner-restart")
        try render(UpdateDialog().environmentObject(updates).background(Color.dmContentBg), name: "dialog-restart")
        try render(
            UpdatesSettingsView().environmentObject(updates)
                .frame(width: 640).padding(24).background(Color.black.opacity(0.8)),
            name: "about-restart")
    }

    func testTheDialogShowsTheStepsAndAFailedOrManualStepOne() async throws {
        let failed = await controller(method: .manual, cli: "0.7.31")
        await failed.updateAll()
        guard case .failed = failed.toolsStep else { return XCTFail("\(failed.toolsStep)") }
        try render(UpdateDialog().environmentObject(failed).background(Color.dmContentBg), name: "dialog-step-failed")

        let manual = await controller(method: .manual, cli: "0.7.22")
        await manual.updateAll()
        guard case .needsManualUpdate = manual.toolsStep else { return XCTFail("\(manual.toolsStep)") }
        try render(UpdateDialog().environmentObject(manual).background(Color.dmContentBg), name: "dialog-step-manual")

        let model = AppModel(store: SessionStore(runner: SilentRunner()))
        DMFitCheck.assertFits("update toast that also updates the CLI and packages") {
            UpdateBanner().environmentObject(failed).environmentObject(model)
        }
    }

    func testTheBannerActionsStayInsideTheCardAtEveryTextSize() {
        let saved = DMFont.scale
        defer { DMFont.scale = saved }

        for scale in DMFitCheck.scales {
            DMFont.scale = scale
            let width = DMMetrics(scale: scale).card.banner
            let frame = laidOutFrame(UpdateBannerActions(showNotes: {}, later: {}, update: {}), width: width)
            XCTAssertGreaterThan(frame.width, 0, "scale \(scale)")
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "scale \(scale)")
            XCTAssertLessThanOrEqual(frame.maxX, width, "scale \(scale)")
        }
    }

    func testTheCardGrowsWithTheTextSoTheActionsKeepOneRow() {
        let saved = DMFont.scale
        defer { DMFont.scale = saved }

        for scale in DMFitCheck.scales {
            DMFont.scale = scale
            let m = DMMetrics(scale: scale)
            let frame = laidOutFrame(
                UpdateBannerActions(showNotes: {}, later: {}, update: {}), width: m.card.banner)
            XCTAssertEqual(frame.height, m.control.small, "scale \(scale)")
        }
    }

    func testTheWholeToastFitsAtEveryTextSize() async {
        let updates = await controller(method: .homebrew(brew: "/opt/homebrew/bin/brew"))
        let model = AppModel(store: SessionStore(runner: SilentRunner()))
        DMFitCheck.assertFits("update toast") {
            UpdateBanner().environmentObject(updates).environmentObject(model)
        }
    }

    func testTheCLIToastFitsAtEveryTextSize() async {
        let updates = await controller(method: .homebrew(brew: "/opt/homebrew/bin/brew"), app: "0.1.3")
        XCTAssertTrue(updates.showsCLIBanner)
        let model = AppModel(store: SessionStore(runner: SilentRunner()))
        DMFitCheck.assertFits("CLI update toast") {
            CLIUpdateBanner().environmentObject(updates).environmentObject(model)
        }
        updates.showCLICommand()
        DMFitCheck.assertFits("CLI update toast with the command") {
            CLIUpdateBanner().environmentObject(updates).environmentObject(model)
        }
    }

    func testThePackagesCardFitsAtEveryTextSize() async {
        let updates = await controller(method: .homebrew(brew: "/opt/homebrew/bin/brew"), cli: "0.7.31", app: "0.1.3")
        XCTAssertTrue(updates.showsPackagesBanner)
        let model = AppModel(store: SessionStore(runner: SilentRunner()))
        DMFitCheck.assertFits("packages update card") {
            PackagesUpdateBanner().environmentObject(updates).environmentObject(model)
        }
    }

    func testTheCLIToastActionsWithoutAnUpdateButtonStayInOneRow() {
        let m = DMMetrics(scale: 1)
        let frame = laidOutFrame(
            UpdateBannerActions(notesTitle: "Details", showNotes: {}, later: {}, update: nil), width: m.card.banner)
        XCTAssertEqual(frame.height, m.control.small)
    }

    /// Where `content` lands inside a card `width` points wide, laid out by a
    /// real hosting view in a window that is never shown.
    private func laidOutFrame(_ content: some View, width: CGFloat) -> CGRect {
        let box = FrameBox()
        let card = content
            .environment(\.dmMetrics, .current)
            .background(GeometryReader { proxy in
                Color.clear.onAppear { box.frame = proxy.frame(in: .named("card")) }
            })
            .frame(width: width, alignment: .leading)
            .coordinateSpace(.named("card"))
        let hosting = NSHostingView(rootView: card)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: 200)
        let window = NSWindow(
            contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        window.contentView = nil
        return box.frame
    }
}

@MainActor
private final class FrameBox {
    var frame = CGRect.zero
}
