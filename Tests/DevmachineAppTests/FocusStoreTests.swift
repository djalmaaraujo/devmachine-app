import SwiftUI
import XCTest
import DevmachineCore
@testable import DevmachineApp

private final class RecordingInput: FocusInput, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var calls: [String] { lock.withLock { recorded } }

    func type(_ text: String, into target: CommandTarget) throws { lock.withLock { recorded.append("type \(text)") } }
    func submit(_ text: String, into target: CommandTarget) throws { lock.withLock { recorded.append("send \(text)") } }
    func pressEscape(in target: CommandTarget) throws { lock.withLock { recorded.append("escape") } }
}

private final class CountingSuggester: FocusSuggesting, @unchecked Sendable {
    private let lock = NSLock()
    private var asked = 0
    var count: Int { lock.withLock { asked } }

    func suggest(for message: String) throws -> [String] {
        lock.withLock { asked += 1 }
        return ["Ship it"]
    }
}

private struct NoScreens: FocusScreenSource {
    func localScreen(session: String) throws -> AgentCapture { AgentCapture(screen: "") }
    func remoteScreens(alias: String, sessions: [String]) throws -> [String: AgentCapture] { [:] }
}

private final class FakeHookFiles: FocusHookFiles, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: Data] = [:]
    var failing = false

    func settings(machine: String?) throws -> Data? {
        if failing { throw FocusReadFailure(exitCode: 255, stderr: "no route") }
        return lock.withLock { stored[machine ?? ""] }
    }

    func install(script: Data, settings: Data, machine: String?) throws {
        lock.withLock { stored[machine ?? ""] = settings }
    }
}

@MainActor
final class FocusStoreTests: XCTestCase {
    private static let rule = String(repeating: "─", count: 40)
    private static let finished = "⏺ Done with acme/dash. Commit it?\n\n\(rule)\n❯ \n\(rule)\n"
    private static let question = "Which one?\n\n❯ 1. Left\n  2. Right\n  3. Type something.\n"
    private static let working = "✻ Brewing… (3s · esc to interrupt)\n\(rule)\n❯ \n\(rule)\n"

    private let input = RecordingInput()

    private func session(_ name: String) -> FocusSession {
        FocusSession(
            item: .session(alias: "acme", name: name), target: .remote(alias: "acme", session: name),
            workspace: "acme", name: name, harnesses: [.claude], state: .idle)
    }

    private func store(_ screens: [String: String]) -> FocusStore {
        let store = FocusStore(source: NoScreens(), input: input, defaults: nil)
        var targets = FocusStore.Targets()
        targets.remote["acme"] = screens.keys.sorted().map(session)
        store.apply(targets: targets, screens: Dictionary(uniqueKeysWithValues: screens.map { ("acme/\($0.key)", $0.value) }))
        return store
    }

    private func waitForCalls(_ count: Int) async {
        for _ in 0..<200 where input.calls.count < count { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func testQuestionsComeBeforeFinishedAndWorkingHasNoCard() {
        let store = store(["a": Self.finished, "b": Self.question, "c": Self.working])
        XCTAssertEqual(store.cards.map(\.session.name), ["b", "a"])
        XCTAssertEqual(store.workingCount, 1)
        XCTAssertEqual(store.sessions.count, 3)
    }

    func testATurnThatOnlyReportsIsNoCardButCanStillBeOpened() {
        let store = store(["a": "⏺ Pushed to main.\n\n\(Self.rule)\n❯ \n\(Self.rule)\n"])
        XCTAssertTrue(store.cards.isEmpty)
        let card = store.card(forSession: "acme/a")
        XCTAssertEqual(card?.ask.kind, .finished)
        store.dismiss(card!)
        XCTAssertNil(store.card(forSession: "acme/a"))
    }

    func testSkippedCardStaysAwayUntilTheScreenChanges() {
        let store = store(["a": Self.finished])
        store.dismiss(store.cards[0])
        XCTAssertTrue(store.cards.isEmpty)
        var targets = FocusStore.Targets()
        targets.remote["acme"] = [session("a")]
        store.apply(targets: targets, screens: ["acme/a": Self.finished])
        XCTAssertTrue(store.cards.isEmpty)
        store.apply(targets: targets, screens: ["acme/a": Self.question])
        XCTAssertEqual(store.cards.count, 1)
    }

    func testAnUnreadSessionKeepsItsLastState() {
        let store = store(["a": Self.question])
        var targets = FocusStore.Targets()
        targets.remote["acme"] = [session("a")]
        store.apply(targets: targets, screens: [:])
        XCTAssertEqual(store.cards.count, 1)
        store.apply(targets: FocusStore.Targets(), screens: [:])
        XCTAssertTrue(store.sessions.isEmpty)
    }

    func testChoosingAnOptionTypesItsNumberAndHidesTheCard() async {
        let store = store(["b": Self.question])
        let card = store.cards[0]
        store.choose(card.ask.options[1], on: card)
        XCTAssertTrue(store.cards.isEmpty)
        await waitForCalls(1)
        XCTAssertEqual(input.calls, ["type 2"])
    }

    func testTypedAnswerToAQuestionOpensItsTextOptionFirst() async {
        let store = store(["b": Self.question])
        store.reply("  neither  ", to: store.cards[0])
        await waitForCalls(2)
        XCTAssertEqual(input.calls, ["type 3", "send neither"])
    }

    func testReplyToAFinishedSessionIsSentAsIs() async {
        let store = store(["a": Self.finished])
        store.reply("Continue", to: store.cards[0])
        await waitForCalls(1)
        XCTAssertEqual(input.calls, ["send Continue"])
    }

    func testSuggestionsAreAskedOncePerFinishedCard() async {
        let suggester = CountingSuggester()
        let store = FocusStore(source: NoScreens(), input: input, suggester: suggester, defaults: nil)
        var targets = FocusStore.Targets()
        targets.remote["acme"] = [session("a"), session("b")]
        store.apply(targets: targets, screens: ["acme/a": Self.finished, "acme/b": Self.question])
        let finished = store.cards[1]
        XCTAssertEqual(store.suggesting, [finished.id])
        store.suggest(for: store.cards[0])
        store.suggest(for: finished)
        store.apply(targets: targets, screens: [:])
        XCTAssertEqual(store.suggesting, [finished.id])
        for _ in 0..<200 where store.suggestions[finished.id] == nil { try? await Task.sleep(for: .milliseconds(10)) }
        store.suggest(for: finished)
        XCTAssertEqual(store.suggestions[finished.id], ["Ship it"])
        XCTAssertEqual(suggester.count, 1)
        XCTAssertTrue(store.suggesting.isEmpty)
    }

    func testAPastedImageIsUploadedAndItsPathGoesIntoTheAnswer() async {
        let store = store(["a": Self.finished])
        var inserted: String?
        store.attach(
            [.image(Data([1, 2, 3]))], to: store.cards[0], policy: .appManaged,
            uploader: { data, name, kind, _ in
                XCTAssertEqual(data.count, 3)
                XCTAssertEqual(kind, .remote(alias: "acme", session: "a"))
                return "/home/alice/uploads/" + name.numbered(1)
            },
            insert: { inserted = $0 })
        XCTAssertEqual(store.attaching, ["acme/a"])
        for _ in 0..<200 where inserted == nil { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(inserted?.hasPrefix("/home/alice/uploads/pasted-image-") == true)
        XCTAssertTrue(inserted?.hasSuffix(".png ") == true)
        XCTAssertTrue(store.attaching.isEmpty)
    }

    func testAFailedUploadSaysSoAndInsertsNothing() async {
        struct Refused: Error {}
        let store = store(["a": Self.finished])
        var inserted: String?
        store.attach(
            [.image(Data([1]))], to: store.cards[0], policy: .appManaged,
            uploader: { _, _, _, _ in throw Refused() }, insert: { inserted = $0 })
        for _ in 0..<200 where !store.attaching.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(inserted)
        XCTAssertNotNil(store.sendErrors["acme/a"])
    }

    func testTheGridFitsEverySessionOnThePageBeforeItScrolls() {
        func shape(_ count: Int, _ width: CGFloat, _ height: CGFloat) -> [CGFloat] {
            let shape = FocusPage.gridShape(count: count, width: width, height: height, gap: 10, minWidth: 340, minHeight: 210)
            return [CGFloat(shape.columns), shape.tileHeight]
        }
        XCTAssertEqual(shape(9, 1400, 900), [3, 293])
        XCTAssertEqual(shape(2, 1400, 900), [2, 900])
        XCTAssertEqual(shape(1, 1400, 900), [1, 900])
        XCTAssertEqual(shape(9, 700, 900), [2, 210])
        XCTAssertEqual(shape(4, 300, 900), [1, 217])
    }

    func testQuickRepliesStartWithTheDefaultsAndChange() {
        let store = store([:])
        XCTAssertEqual(store.quickReplies, FocusQuickReplies.defaults)
        store.addQuickReply("Ship it")
        store.addQuickReply("Ship it")
        store.removeQuickReply("Continue")
        XCTAssertEqual(store.quickReplies.last, "Ship it")
        XCTAssertFalse(store.quickReplies.contains("Continue"))
        XCTAssertEqual(store.quickReplies.count, FocusQuickReplies.defaults.count)
    }

    func testWithOnlyTheIslandWatchingItReadsEverySecondTick() {
        XCTAssertEqual((0..<4).map { FocusStore.reads(tick: $0, viewers: 0) }, [true, false, true, false])
        XCTAssertEqual((0..<4).map { FocusStore.reads(tick: $0, viewers: 1) }, [true, true, true, true])
    }

    func testTheIslandLineIsTheQuestionOrTheLastLineOfAFinishedTurn() {
        let store = store(["a": Self.question, "b": Self.finished])
        XCTAssertEqual(store.cards.map(FocusIslandView.line), ["Which one?", "Done with acme/dash. Commit it?"])
        XCTAssertEqual(FocusIslandView.line(nil), "")
    }

    func testTheIslandSwitchIsKeptAndStartsOn() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "focus-island-test"))
        defaults.removePersistentDomain(forName: "focus-island-test")
        let store = store([:])
        XCTAssertTrue(FocusIslandController(store: store, defaults: defaults).isEnabled)
        FocusIslandController(store: store, defaults: defaults).setEnabled(false)
        XCTAssertFalse(FocusIslandController(store: store, defaults: defaults).isEnabled)
        defaults.removePersistentDomain(forName: "focus-island-test")
    }

    /// A long card made the answer panel taller than the screen, and the
    /// dialog, centred in that window, left the screen.
    func testAPanelKeepsItsFrameWhateverItsContentAsksFor() {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.contentView = FocusIslandController.host(
            Text(verbatim: String(repeating: "word ", count: 400))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity))
        let frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        panel.setFrame(frame, display: true)
        panel.updateConstraintsIfNeeded()
        panel.layoutIfNeeded()
        panel.displayIfNeeded()
        XCTAssertEqual(panel.frame, frame)
    }

    func testTheSessionOpenInTheAppHasNoCardUntilItIsReadAgain() {
        let store = store(["a": Self.question, "b": Self.finished])
        store.setViewed("acme/a")
        XCTAssertEqual(store.cards.map(\.session.name), ["b"])
        store.setViewed(nil)
        XCTAssertEqual(store.cards.map(\.session.name), ["b"])
        var targets = FocusStore.Targets()
        targets.remote["acme"] = [session("a"), session("b")]
        store.apply(targets: targets, screens: ["acme/a": Self.question])
        XCTAssertEqual(store.cards.map(\.session.name), ["a", "b"])
    }

    func testAnAskNotReadForAWhileStopsBeingACard() {
        var date = Date(timeIntervalSince1970: 1000)
        let store = FocusStore(source: NoScreens(), input: input, defaults: nil, now: { date })
        var targets = FocusStore.Targets()
        targets.remote["acme"] = [session("a")]
        store.apply(targets: targets, screens: ["acme/a": Self.question])
        date += FocusStore.staleAfter - 1
        store.apply(targets: targets, screens: [:])
        XCTAssertEqual(store.cards.count, 1)
        date += 2
        store.apply(targets: targets, screens: [:])
        XCTAssertTrue(store.cards.isEmpty)
        XCTAssertEqual(store.sessions.map(\.state), [.idle])
    }

    func testOnlyTheSessionOnScreenInTheActiveAppCountsAsViewed() {
        let sessions = [session("a"), session("b")]
        let open = SidebarItem.session(alias: "acme", name: "b")
        func viewed(_ selection: SidebarItem?, page: Bool = false, active: Bool = true) -> String? {
            FocusIslandController.viewed(sessions: sessions, selection: selection, pageIsOpen: page, appIsActive: active)
        }
        XCTAssertEqual(viewed(open), "acme/b")
        XCTAssertNil(viewed(open, page: true))
        XCTAssertNil(viewed(open, active: false))
        XCTAssertNil(viewed(nil))
    }

    func testHooksAreOfferedOnlyWhereTheyAreMissingAndInstallOnAsk() async {
        let files = FakeHookFiles()
        let installer = FocusHooksInstaller(files: files)
        let local = FocusSession(
            item: .localSession(name: "dash", path: "/Users/alice/dash"),
            target: .local(session: "dash", path: "/Users/alice/dash"),
            workspace: "This Mac", name: "dash", harnesses: [.claude], state: .idle)
        let machines = FocusHooksInstaller.machines(of: [session("a"), session("b"), local])
        XCTAssertEqual(machines.map(\.alias), ["acme", nil])
        XCTAssertTrue(installer.lacking(machines).isEmpty)
        await installer.check(machines)
        XCTAssertEqual(installer.lacking(machines), machines)
        await installer.install(on: machines[0])
        XCTAssertEqual(installer.lacking(machines).map(\.alias), [nil])
        XCTAssertTrue(FocusHooks.isInstalled(settings: try? files.settings(machine: "acme")))
        files.failing = true
        await installer.install(on: machines[1])
        XCTAssertEqual(installer.status[""], .failed("no route"))
    }
}
