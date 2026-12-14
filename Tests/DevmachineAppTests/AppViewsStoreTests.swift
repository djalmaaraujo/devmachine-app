import XCTest
import DevmachineCore
@testable import DevmachineApp

private final class Hub: @unchecked Sendable {
    private let lock = NSLock()
    private var data: [String: String] = [
        "connectors": #"[{"id": "mail", "name": "Mail", "installed": false, "status": "none", "category": "Work", "origin": "catalog", "auth": "oauth", "needs_setup": false}, {"id": "wiki", "name": "Wiki", "installed": false, "status": "none", "category": "Data", "origin": "custom", "auth": "token", "needs_setup": true}]"#,
        "keys": #"[{"id": "k1", "label": "laptop", "scope": "read"}]"#,
        "setup": #"[{"id": "dns", "done": true}, {"id": "tls", "done": false}]"#,
        "connector-fields": #"{"fields": [{"id": "endpoint", "title": "Endpoint", "type": "url", "required": true}, {"id": "token", "title": "API token", "type": "secret", "required": true}]}"#,
    ]
    private var answers: [String: String] = [:]
    private var looks: [String] = []
    private(set) var reads: [String] = []
    private(set) var runs: [(action: String, waits: Bool, context: AppViewContext)] = []
    var fails = false
    /// With a number, the connectors source answers that many rows, paged
    /// and searched the way a real one would.
    var feeds: Int?
    var delays: [String: Double] = [:]
    private(set) var asked: [AppViewContext] = []
    var questions: [AppViewContext] { lock.withLock { asked } }

    func answer(_ action: String, _ json: String) { lock.withLock { answers[action] = json } }
    func look(_ json: String...) { lock.withLock { looks = json } }
    var readCount: [String: Int] { lock.withLock { Dictionary(grouping: reads, by: { $0 }).mapValues(\.count) } }
    var ran: [(action: String, waits: Bool, context: AppViewContext)] { lock.withLock { runs } }

    var runner: AppViewsRunner {
        AppViewsRunner(
            data: { [self] _, source, context in
                let text: String = lock.withLock {
                    reads.append(source)
                    asked.append(context)
                    return fails ? #"{"ok": false, "message": "no route to host"}"# : #"{"ok": true, "data": "# + (data[source] ?? "[]") + "}"
                }
                let answer = try JSONDecoder().decode(AppViewData.self, from: Data(text.utf8))
                guard let many = lock.withLock({ feeds }), source == "connectors", answer.ok else { return answer }
                if let delay = lock.withLock({ delays[context.lookup("list.search")] }) { try? await Task.sleep(for: .seconds(delay)) }
                let words = context.lookup("list.search").lowercased()
                let rows = (0..<many).map { AppJSON.object(["id": .string("feed-\($0)"), "name": .string("Feed \($0)"), "installed": .bool(false), "status": .string("none"), "category": .string("Feeds"), "origin": .string("catalog")]) }
                    .filter { words.isEmpty || ($0.value(at: "name")?.text.lowercased().contains(words) ?? false) }
                let limit = Int(context.lookup("list.limit")) ?? rows.count
                let start = ((Int(context.lookup("list.page")) ?? 1) - 1) * limit
                return AppViewData(ok: true, data: .list(Array(rows.dropFirst(start).prefix(limit))), total: rows.count, more: start + limit < rows.count)
            },
            run: { [self] _, action, waits, context in
                lock.withLock {
                    runs.append((action, waits, context))
                    if waits { return Data((looks.count > 1 ? looks.removeFirst() : looks.first ?? #"{"ok": true, "done": true}"#).utf8) }
                    return Data((answers[action] ?? #"{"ok": true, "message": "Done."}"#).utf8)
                }
            })
    }
}

@MainActor
final class AppViewsStoreTests: XCTestCase {
    private let hub = Hub()
    private var opened: [URL] = []
    private var copied: [String] = []

    private func app(package: String = "acme-hub", trust: String = "official") throws -> (AppEntry, AppViews) {
        let listed = try XCTUnwrap(DemoHub.app)
        guard case let .views(views) = listed.screen else { throw XCTSkip("no views screen") }
        let entry = AppEntry(
            id: package.isEmpty ? "my-hub" : listed.id, package: package, title: "Hub", icon: "", trust: trust,
            screen: listed.screen, machine: package.isEmpty ? "" : "main")
        return (entry, views)
    }

    private func store(package: String = "acme-hub", trust: String = "official", approvals: WidgetApprovalsFile? = nil) throws -> AppViewsStore {
        let (entry, views) = try app(package: package, trust: trust)
        return AppViewsStore(
            app: entry, views: views, runner: hub.runner, approvals: approvals,
            open: { [weak self] in self?.opened.append($0) }, copy: { [weak self] in self?.copied.append($0) },
            sleep: { [fast = fastTimers] seconds in
                if fast { await Task.yield() } else { try? await Task.sleep(for: .seconds(seconds >= 30 ? 3600 : 0.03)) }
            })
    }

    /// On, a source's `every` comes round at once, to count its reads.
    private var fastTimers = false

    /// A store whose `every` never comes round, for the tests of a list
    /// that pages: a refresh in the middle would be one more read to count.
    private func pagedStore() throws -> AppViewsStore {
        hub.feeds = 95
        let (entry, views) = try app()
        return AppViewsStore(
            app: entry, views: views, runner: hub.runner, approvals: nil, open: { _ in }, copy: { _ in },
            sleep: { seconds in try? await Task.sleep(for: .seconds(seconds >= 30 ? 3600 : 0.03)) })
    }

    private func until(_ what: String = "", _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(condition(), "never happened: \(what)")
    }

    private func item(_ store: AppViewsStore, _ id: String) -> AppJSON {
        store.state(of: "connectors").items.first { $0.value(at: "id")?.text == id } ?? .object([:])
    }

    private func rowAction(_ store: AppViewsStore, _ index: Int, on id: String) {
        let action = store.views.tabs[0].actions!.row![index]
        store.perform(action, path: AppActionPath.row(tab: "connectors", index: index), item: item(store, id))
    }

    func testOpeningReadsTheTabAndEveryCountAndNothingElse() async throws {
        let store = try store()
        store.appeared()
        await until("the first read") { store.state(of: "connectors").loaded && store.state(of: "setup").loaded }
        XCTAssertEqual(store.rows(of: store.views.tabs[0]).map(\.title), ["Mail", "Wiki"])
        XCTAssertEqual(store.count(for: store.views.tabs[2]), 1)
        XCTAssertNil(hub.readCount["keys"])
        store.select("keys")
        await until("the keys") { store.state(of: "keys").loaded }
        XCTAssertEqual(store.rows(of: store.views.tabs[1]).map(\.title), ["laptop"])
    }

    func testASourceThatFailsSaysWhyAndReadsAgainWhenAsked() async throws {
        hub.fails = true
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        XCTAssertEqual(store.state(of: "connectors").failure, "no route to host")
        hub.fails = false
        store.refresh(["connectors"])
        await until { store.state(of: "connectors").failure == nil }
        XCTAssertEqual(store.state(of: "connectors").items.count, 2)
    }

    func testASourceWithAnIntervalIsReadAgainWhileItIsOnScreenAndNotAfter() async throws {
        fastTimers = true
        let store = try store()
        store.appeared()
        await until("a second read") { (self.hub.readCount["connectors"] ?? 0) >= 3 }
        store.disappeared()
        try await Task.sleep(nanoseconds: 50_000_000)
        let after = hub.readCount["connectors"] ?? 0
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(hub.readCount["connectors"], after)
    }

    func testOneOfYourOwnAppsRunsNothingUntilItIsAllowed() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("approvals-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = WidgetApprovalsFile(fileURL: folder.appendingPathComponent("approvals.json"))
        let store = try store(package: "", approvals: file)
        XCTAssertFalse(store.approval.canRun)
        store.appeared()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(hub.readCount.isEmpty)

        store.decide(.allowed)
        await until { store.state(of: "connectors").loaded }
        XCTAssertTrue(try self.store(package: "", approvals: file).approval.canRun)

        var (entry, views) = try app(package: "")
        views.sources["connectors"]?.run = "connectors --all"
        XCTAssertFalse(AppViewsStore(app: entry, views: views, runner: hub.runner, approvals: file).approval.canRun)
        entry = try app().0
        XCTAssertTrue(try self.store().approval.canRun)
        XCTAssertFalse(try self.store(trust: "third-party", approvals: file).approval.canRun)
        _ = entry
    }

    func testAnActionCopiesOpensRefreshesOrAsksFirst() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        var installed = item(store, "mail").object ?? [:]
        installed["url"] = .string("https://hub.example.com/c/mail")
        installed["docs"] = .string("https://example.com/docs/mail")
        let row = store.views.tabs[0].actions!.row!
        store.perform(row[3], path: "tabs.connectors.row.3", item: .object(installed))
        XCTAssertEqual(copied, ["https://hub.example.com/c/mail"])
        store.perform(row[4], path: "tabs.connectors.row.4", item: .object(installed))
        XCTAssertEqual(opened.map(\.absoluteString), ["https://example.com/docs/mail"])

        store.perform(row[5], path: "tabs.connectors.row.5", item: .object(installed))
        XCTAssertEqual(store.pending?.title, "Disconnect Mail?")
        XCTAssertEqual(store.pending?.destructive, true)
        XCTAssertTrue(hub.ran.isEmpty)
        hub.answer("tabs.connectors.row.5", #"{"ok": true, "message": "Disconnected.", "refresh": ["connectors"]}"#)
        let before = hub.readCount["connectors"] ?? 0
        store.confirmPending()
        await until("the answer") { store.notice == "Disconnected." }
        await until("the refresh") { (self.hub.readCount["connectors"] ?? 0) > before }
        XCTAssertEqual(hub.ran.first?.action, "tabs.connectors.row.5")
        XCTAssertEqual(hub.ran.first?.context.lookup("id"), "mail")
    }

    func testAFormSendsItsValuesShowsTheErrorsAndForgetsTheSecret() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        rowAction(store, 2, on: "mail")
        XCTAssertEqual(store.form?.form.title, "Configure Mail")
        XCTAssertEqual(store.form?.state.values["label"], .string("Mail"))

        store.form?.state.values["label"] = .string("")
        store.advance()
        XCTAssertEqual(store.form?.state.errors, ["label": "Label is needed."])
        XCTAssertTrue(hub.ran.isEmpty)

        store.form?.state.values["label"] = .string("Team mail")
        store.form?.state.values["token"] = .string("s3cret")
        hub.answer("forms.configure.submit", #"{"ok": false, "message": "Not saved.", "errors": {"endpoint": "The address starts with https://."}}"#)
        store.advance()
        await until("the refusal") { store.form?.state.errors["endpoint"] != nil }
        XCTAssertEqual(store.form?.failure, "Not saved.")
        XCTAssertEqual(store.form?.phase, .editing)
        XCTAssertEqual(hub.ran.last?.context.lookup("form.token"), "s3cret")
        XCTAssertEqual(store.form?.state.values["token"], .string(""))
        XCTAssertEqual(store.form?.state.values["label"], .string("Team mail"))

        hub.answer("forms.configure.submit", #"{"ok": true, "message": "Saved."}"#)
        store.advance()
        await until("the save") { store.form == nil }
        XCTAssertEqual(store.notice, "Saved.")
    }

    func testAFlowSkipsTheStepsThatDoNotApplyAndReadsItsFieldsFromACommand() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        rowAction(store, 0, on: "mail")
        XCTAssertEqual(store.form?.steps.count, 1)
        XCTAssertNotNil(store.form?.step?.note)
        store.closeForm()

        rowAction(store, 0, on: "wiki")
        XCTAssertEqual(store.form?.steps.count, 1)
        await until("the fields") { store.form?.visibleInputs.count == 2 }
        XCTAssertEqual(store.form?.visibleInputs.map(\.id), ["endpoint", "token"])
        store.advance()
        XCTAssertEqual(store.form?.state.errors.keys.sorted(), ["endpoint", "token"])
    }

    func testAnActionThatWaitsOpensThePageAndLooksAgainUntilItIsDone() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        hub.answer("forms.connect.submit", #"{"ok": true, "message": "Finish signing in.", "url": "https://example.com/signin/mail"}"#)
        hub.look(#"{"ok": true, "done": false}"#, #"{"ok": true, "done": false}"#, #"{"ok": true, "done": true}"#)
        rowAction(store, 0, on: "mail")
        store.advance()
        await until("the browser") { self.opened.count == 1 }
        XCTAssertEqual(opened.first?.absoluteString, "https://example.com/signin/mail")
        await until("the end of the wait") { store.form == nil }
        XCTAssertEqual(hub.ran.filter(\.waits).count, 3)
        XCTAssertEqual(store.notice, "Done.")
    }

    func testCancelStopsTheWait() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        hub.look(#"{"ok": true, "done": false}"#)
        rowAction(store, 0, on: "mail")
        store.advance()
        await until("the wait") { if case .waiting = store.form?.phase { return true } else { return false } }
        store.closeForm()
        try await Task.sleep(nanoseconds: 50_000_000)
        let looked = hub.ran.filter(\.waits).count
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(hub.ran.filter(\.waits).count, looked)
        XCTAssertNil(store.form)
    }

    func testOutputShownOnceIsAPanelAndThePickDecidesTheItem() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        hub.answer("forms.new-key.submit", #"{"ok": true, "refresh": ["keys"], "result": {"title": "Your new key", "fields": [{"title": "Key", "value": "hub_live", "copy": true, "secret": true}]}}"#)
        store.perform(store.views.tabs[1].actions!.primary!, path: "tabs.keys.primary", item: .object([:]))
        store.form?.state.values["label"] = .string("phone")
        store.advance()
        await until("the key") { store.shown != nil }
        XCTAssertEqual(store.shown?.fields?.first?.value, "hub_live")
        XCTAssertNil(store.notice)

        store.perform(store.views.tabs[0].actions!.primary!, path: "tabs.connectors.primary", item: .object([:]))
        XCTAssertNotNil(store.form?.step?.pick)
        await until("the choices") { store.state(of: AppViewsStore.pickKey("connectors")).loaded }
        XCTAssertEqual(store.state(of: "connectors").items.count, 2)
        store.pick(item(store, "wiki"))
        XCTAssertEqual(store.form?.index, 1)
        XCTAssertEqual(store.form?.context.lookup("id"), "wiki")
        XCTAssertEqual(store.form?.context.lookup("pick.id"), "wiki")
    }

    func testAPanelsListsAndANotesSourceAreReadForTheirItem() async throws {
        var (entry, views) = try app()
        views.details?["connector"]?.lists = [try JSONDecoder().decode(AppViews.Sublist.self, from: Data(
            #"{"title": "Keys", "source": "keys", "row": {"title": "{label}", "badges": [{"text": "{scope}"}]}}"#.utf8))]
        views.forms?["connect"]?.steps = [try JSONDecoder().decode(AppViews.Step.self, from: Data(
            #"{"note": "Paste {step.label} for {name}.", "source": "keys"}"#.utf8))]
        entry = AppEntry(id: entry.id, package: "acme-hub", title: "Hub", icon: "", trust: "official", screen: .views(views), machine: "main")
        let store = AppViewsStore(
            app: entry, views: views, runner: hub.runner, approvals: nil, open: { _ in }, copy: { _ in },
            sleep: { _ in await Task.yield() })
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        let tab = store.views.tabs[0]
        store.openRow(store.rows(of: tab)[0], in: tab)
        await until("the panel's list") { store.detail?.lists[0] != nil }
        XCTAssertEqual(store.detail?.lists[0]?.first?.value(at: "label")?.text, "laptop")

        rowAction(store, 0, on: "mail")
        await until("the note") { store.form?.loadingStep == false && store.form?.noted[0] != nil }
        XCTAssertEqual(store.form.map { $0.context.fill($0.step?.note ?? "") }, "Paste laptop for Mail.")
    }

    func testAPanelOpenedOnAnotherRowDropsTheFirstRowsAnswer() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        let tab = store.views.tabs[0]
        let rows = store.rows(of: tab)
        store.openRow(rows[0], in: tab)
        store.openRow(rows[1], in: tab)
        await until("the panel") { store.detail?.loading == false }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(store.detail?.item.value(at: "id")?.text, rows[1].id)
    }

    func testASecondTryAsksAgainForTheSecretThatWasForgotten() async throws {
        let store = try store()
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        rowAction(store, 0, on: "wiki")
        await until("the fields") { store.form?.visibleInputs.count == 2 }
        store.form?.state.values["endpoint"] = .string("wiki.example.com")
        store.form?.state.values["token"] = .string("s3cret")
        hub.answer("forms.connect.submit", #"{"ok": false, "errors": {"endpoint": "The address starts with https://."}}"#)
        store.advance()
        await until("the refusal") { store.form?.state.errors["endpoint"] != nil }
        let sent = hub.ran.filter { !$0.waits }.count
        store.form?.state.values["endpoint"] = .string("https://wiki.example.com")
        store.advance()
        XCTAssertEqual(store.form?.state.errors, ["token": "API token is needed."])
        XCTAssertEqual(hub.ran.filter { !$0.waits }.count, sent)
    }

    func testAnswersWithOnlyATitleToShowAndTheWholeFormAsTextAreHandled() throws {
        let shown = try JSONDecoder().decode(AppViewResult.self, from: Data(#"{"ok": true, "result": {"title": "Done", "fields": null}}"#.utf8))
        XCTAssertEqual(shown.result?.title, "Done")
        let context = AppViewContext(values: ["token": .string("s3cret")])
        XCTAssertEqual(context.fill("{form}{item}{pick}"), "")
    }

    func testALongListIsReadAPageAtATimeAndTheNextWhenItsEndShows() async throws {
        let store = try pagedStore()
        let tab = store.views.tabs[0]
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        XCTAssertEqual(store.state(of: "connectors").items.count, 20)
        XCTAssertEqual(store.total(of: tab), 95)
        XCTAssertTrue(store.state(of: "connectors").more)
        XCTAssertEqual(hub.questions.last { $0.list != nil }?.lookup("list.limit"), "20")

        store.loadMore(tab)
        store.loadMore(tab)
        await until("the second page") { store.state(of: "connectors").items.count == 40 }
        XCTAssertEqual(hub.questions.filter { $0.lookup("list.page") == "2" }.count, 1)
        XCTAssertEqual(store.rows(of: tab).count, 40)
        for _ in 0..<5 where store.state(of: "connectors").more {
            let held = store.state(of: "connectors").items.count
            store.loadMore(tab)
            await until("another page") { store.state(of: "connectors").items.count > held }
        }
        XCTAssertEqual(store.state(of: "connectors").items.count, 95)
        XCTAssertFalse(store.state(of: "connectors").more)
    }

    func testASearchWaitsForTheLastKeyAndDropsTheAnswerNobodyWants() async throws {
        let store = try pagedStore()
        let tab = store.views.tabs[0]
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        let before = hub.questions.count
        for text in ["f", "fe", "fee", "feed 1"] { store.setSearch(text, in: tab) }
        await until("the search") { store.total(of: tab) == 11 }
        let searches = hub.questions.dropFirst(before).map { $0.lookup("list.search") }
        XCTAssertEqual(searches, ["feed 1"])
        XCTAssertEqual(store.rows(of: tab).count, 11)

        hub.delays = ["feed 2": 0.4]
        store.setSearch("feed 2", in: tab)
        try await Task.sleep(nanoseconds: 150_000_000)
        store.setSearch("feed 9", in: tab)
        await until("the last search") { store.total(of: tab) == 6 }
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.total(of: tab), 6)
        XCTAssertEqual(store.rows(of: tab).first?.title, "Feed 9")
    }

    func testAnActionThatAnswersWithItsRowChangesThatRowAndReadsNothing() async throws {
        let store = try pagedStore()
        let tab = store.views.tabs[0]
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        store.loadMore(tab)
        await until { store.state(of: "connectors").items.count == 40 }
        let row = store.rows(of: tab)[25]
        store.openRow(row, in: tab)
        let reads = hub.readCount["connectors"] ?? 0
        hub.answer("tabs.connectors.row.5", #"{"ok": true, "message": "Done.", "item": {"id": "feed-25", "name": "Feed 25", "installed": true, "status": "connected", "category": "Feeds", "origin": "catalog"}}"#)
        store.perform(tab.actions!.row![5], path: "tabs.connectors.row.5", item: row.item, confirmed: true)
        await until("the answer") { store.notice == "Done." }
        let rows = store.rows(of: tab)
        XCTAssertEqual(rows.count, 40)
        XCTAssertEqual(rows[25].badges.first?.text, "connected")
        XCTAssertEqual(rows[25].badges.first?.tone, "ok")
        XCTAssertEqual(rows[24].badges.first?.text, "catalog")
        XCTAssertEqual(hub.readCount["connectors"], reads)
        XCTAssertEqual(store.total(of: tab), 95)

        hub.answer("tabs.connectors.row.5", #"{"ok": true, "removed": "feed-3"}"#)
        store.perform(tab.actions!.row![5], path: "tabs.connectors.row.5", item: rows[3].item, confirmed: true)
        await until("the removal") { store.rows(of: tab).count == 39 }
        XCTAssertEqual(store.total(of: tab), 94)
        XCTAssertEqual(hub.readCount["connectors"], reads)
    }

    func testARefreshKeepsTheRowsOnScreenAndTheOpenPanel() async throws {
        let store = try pagedStore()
        let tab = store.views.tabs[0]
        store.appeared()
        await until { store.state(of: "connectors").loaded }
        store.loadMore(tab)
        await until { store.state(of: "connectors").items.count == 40 }
        store.openRow(store.rows(of: tab)[30], in: tab)
        store.refresh(["connectors"])
        await until("the refresh") { self.hub.questions.last?.lookup("list.limit") == "40" && store.state(of: "connectors").loading == false }
        XCTAssertEqual(store.state(of: "connectors").items.count, 40)
        XCTAssertEqual(store.detail?.item.value(at: "id")?.text, "feed-30")
        XCTAssertEqual(AppViewCopy.total(3486, of: "Connectors").hasSuffix(" connectors"), true)
        XCTAssertEqual(AppViewEntry.entries(AppViewList.sections(store.rows(of: tab), grouped: true)).count, 41)
    }

    func testAPackagesPageIsDrawnAloneAndYourOwnUnderABar() throws {
        let listing = #"{"format": 1, "apps": [{"id": "a/b", "package": "a", "title": "B", "screen": {"kind": "web", "url": "https://b.example.com", "profile": "0b9d6a1e-6f0c-4c58-9d5e-2f1a7c3b4d5e", "chrome": false}}, {"id": "c", "title": "C", "screen": {"kind": "web", "url": "https://c.example.com", "profile": "5e4d3c2b-1a0f-4e9d-8c7b-6a5f4e3d2c1b"}}], "problems": []}"#
        let apps = try AppCatalog.decode(Data(listing.utf8)).apps
        XCTAssertEqual(apps.map(\.webChrome), [false, true])
    }

    func testTheWalkDrawsEveryPartOnce() {
        XCTAssertEqual(DemoSnapshots.walk(environment: ["DEVMACHINE_DEMO_WALK": "views"]).count, 18)
        XCTAssertEqual(Set(DemoViews.screens.map(\.fileName)).count, 18)
    }

    func testAnOptionMayBeItsBareValue() throws {
        let text = #"{"id": "on", "title": "Tools", "type": "multi-select", "options": ["a", {"value": "b", "title": "Bee"}, {"value": "c"}], "default": ["a"]}"#
        let input = try JSONDecoder().decode(AppViews.Input.self, from: Data(text.utf8))
        XCTAssertEqual(input.options, [
            AppViews.Option(value: "a", title: "a"),
            AppViews.Option(value: "b", title: "Bee"),
            AppViews.Option(value: "c", title: "c"),
        ])
    }
}
