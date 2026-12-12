import XCTest
@testable import DevmachineCore

/// `apps-list-views-1.json` is what the CLI's `apps list --format json`
/// prints for its example package `acme-hub`, whose screen uses every part.
final class AppViewsTests: XCTestCase {
    private func hub() throws -> (AppEntry, AppViews) {
        let app = try XCTUnwrap(AppCatalog.decode(ThemeFixtures.data("apps-list-views-1.json")).apps.first)
        guard case let .views(views) = app.screen else { throw XCTSkip("the fixture holds no views screen") }
        return (app, views)
    }

    private func item(_ id: String, installed: Bool, status: String, category: String = "Work") -> AppJSON {
        .object([
            "id": .string(id), "name": .string(id.capitalized), "description": .string("About \(id)"),
            "category": .string(category), "origin": .string("catalog"), "icon": .string("envelope"),
            "installed": .bool(installed), "status": .string(status), "owner": .object(["name": .string("alice")]),
            "count": .number(3),
        ])
    }

    func testTheCLIsExampleScreenDecodesWhole() throws {
        let (app, views) = try hub()
        XCTAssertEqual(app.machine, "main")
        XCTAssertEqual(app.machines, ["main"])
        XCTAssertEqual(views.tabs.map(\.id), ["connectors", "keys", "setup"])
        XCTAssertEqual(views.sources["connectors"]?.interval, 60)
        XCTAssertEqual(views.tabs[0].pageSize, 20)
        let remote = AppViewRemote(tab: views.tabs[0], source: views.sources["connectors"])
        XCTAssertTrue(remote.searches)
        XCTAssertEqual(remote.filters, ["installed", "origin"])
        XCTAssertTrue(remote.isRemote)
        XCTAssertFalse(AppViewRemote(tab: views.tabs[1], source: views.sources["keys"]).isRemote)
        XCTAssertEqual(views.tabs[0].filters?.first?.options, [
            AppViews.Option(value: "true", title: "Installed"), AppViews.Option(value: "false", title: "Not installed"),
        ])
        XCTAssertEqual(views.forms?["connect"]?.submit.await?.until, "status == connected")
        XCTAssertEqual(views.forms?["connect"]?.submit.await?.interval, 3)
        XCTAssertEqual(views.forms?["connect"]?.submit.await?.limit, 300)
        XCTAssertEqual(views.forms?["connect"]?.steps?[1].fieldsFrom, "connector-fields")
        XCTAssertEqual(views.forms?["configure"]?.steps?[0].fields?.map(\.type),
                       ["text", "url", "secret", "select", "multi-select", "toggle", "textarea"])
        XCTAssertTrue(views.commands.contains("connect {id}"))
        XCTAssertTrue(views.commands.contains("status {id}"))
        XCTAssertEqual(views.commands, views.commands.sorted())
    }

    func testAScreenThisBuildCannotReadLeavesTheAppOutNotTheList() throws {
        let listing = #"{"format": 1, "apps": [{"id": "odd", "title": "Odd", "screen": {"kind": "views", "views": {"tabs": 3}}}], "problems": []}"#
        let catalog = try AppCatalog.decode(Data(listing.utf8))
        XCTAssertEqual(catalog.apps.count, 1)
        XCTAssertTrue(catalog.shown.isEmpty)
    }

    func testTextTakesFieldsOfTheItemAndOfTheForm() {
        let context = AppViewContext(
            item: item("mail", installed: true, status: "connected"), values: ["label": .string("My mail"), "on": .bool(false)])
        XCTAssertEqual(context.fill("{name} of {owner.name}: {installed}, {count}, {form.label}, {form.on}, [{nothing}]"),
                       "Mail of alice: true, 3, My mail, false, []")
        XCTAssertEqual(context.fill("no braces"), "no braces")
        XCTAssertEqual(context.fill("an open {brace"), "an open {brace")
    }

    func testAConditionIsOneOfThreeShapes() {
        let context = AppViewContext(item: item("mail", installed: true, status: "needs-auth"), values: ["scope": .string("write")])
        XCTAssertTrue(context.holds("installed == true"))
        XCTAssertTrue(context.holds("status != connected"))
        XCTAssertTrue(context.holds("status in [connected, needs-auth]"))
        XCTAssertFalse(context.holds("status in [connected, error]"))
        XCTAssertTrue(context.holds("form.scope == write"))
        XCTAssertTrue(context.holds(#"status == "needs-auth""#))
        XCTAssertTrue(context.holds(""))
        for unread in ["status", "status > 3", "status in connected", "status in []", "status = x"] {
            XCTAssertFalse(context.holds(unread), unread)
        }
    }

    func testARowsButtonIsTheFirstPrimaryActionThatApplies() throws {
        let (_, views) = try hub()
        let rows = AppViewList.rows(views.tabs[0], items: [
            item("tracker", installed: true, status: "connected"),
            item("mail", installed: false, status: "none"),
            item("warehouse", installed: true, status: "needs-auth", category: "Data"),
        ])
        XCTAssertEqual(rows.map(\.title), ["Tracker", "Mail", "Warehouse"])
        XCTAssertNil(rows[0].button)
        XCTAssertEqual(rows[1].button?.action.title, "Connect")
        XCTAssertEqual(rows[2].button?.action.title, "Sign in")
        XCTAssertEqual(rows[2].button?.index, 1)
        XCTAssertEqual(rows[0].menu.map(\.action.title), ["Configure", "Copy address", "Open docs", "Disconnect"])
        XCTAssertEqual(rows[1].menu.map(\.action.title), ["Open docs"])
        XCTAssertEqual(rows[0].badges, [AppViewBadge(text: "connected", tone: "ok"), AppViewBadge(text: "catalog", tone: "neutral")])
        XCTAssertEqual(rows[1].badges, [AppViewBadge(text: "catalog", tone: "neutral")])
        XCTAssertEqual(rows[2].badges.first, AppViewBadge(text: "needs-auth", tone: "warn"))
    }

    func testSearchFiltersAndGroupsNarrowAndOrderTheRows() throws {
        let (_, views) = try hub()
        let rows = AppViewList.rows(views.tabs[0], items: [
            item("tracker", installed: true, status: "connected"),
            item("warehouse", installed: true, status: "needs-auth", category: "Data"),
            item("mail", installed: false, status: "none"),
        ])
        XCTAssertEqual(AppViewList.narrowed(rows, search: "", filters: ["installed": "true"]).map(\.id), ["tracker", "warehouse"])
        XCTAssertEqual(AppViewList.narrowed(rows, search: "", filters: ["installed": ""]).count, 3)
        XCTAssertEqual(AppViewList.narrowed(rows, search: "about MAIL", filters: [:]).map(\.id), ["mail"])
        XCTAssertEqual(AppViewList.narrowed(rows, search: "needs-auth", filters: [:]).map(\.id), ["warehouse"])
        let sections = AppViewList.sections(rows, grouped: true)
        XCTAssertEqual(sections.map(\.title), ["Work", "Data"])
        XCTAssertEqual(sections[0].rows.map(\.id), ["tracker", "mail"])
        XCTAssertEqual(AppViewList.sections(rows, grouped: false).map(\.title), [""])
        XCTAssertTrue(AppViewList.sections([], grouped: false).isEmpty)
    }

    func testATabCountsTheItemsItsConditionHoldsFor() {
        let items: [AppJSON] = [.object(["done": .bool(true)]), .object(["done": .bool(false)]), .object(["done": .bool(false)])]
        XCTAssertEqual(AppViewList.count(AppViews.Count(source: "setup", when: "done == false"), items: items), 2)
        XCTAssertEqual(AppViewList.count(AppViews.Count(source: "setup", when: nil), items: items), 3)
    }

    func testAFormStartsFromItsDefaultsAndChecksOnlyWhatIsRequired() throws {
        let (_, views) = try hub()
        let inputs = try XCTUnwrap(views.forms?["configure"]?.steps?[0].fields)
        let context = AppViewContext(item: item("tracker", installed: true, status: "connected"))
        var state = AppViewFormState()
        for input in inputs { state.values[input.id] = AppViewFormState.initial(input, context: context) }
        XCTAssertEqual(state.values["label"], .string("Tracker"))
        XCTAssertEqual(state.values["scope"], .string("read"))
        XCTAssertEqual(state.values["enabled"], .bool(true))
        XCTAssertEqual(state.values["groups"], .list([]))
        XCTAssertEqual(state.values["token"], .string(""))
        XCTAssertTrue(state.missing(inputs, context: context).isEmpty)
        state.values["label"] = .string("  ")
        XCTAssertEqual(state.missing(inputs, context: context), ["label": "Label is needed."])
    }

    func testACommandsAnswerDecodes() throws {
        let made = try JSONDecoder().decode(AppViewResult.self, from: Data(
            #"{"ok": true, "refresh": ["keys"], "url": "https://example.com/signin", "result": {"title": "Your new key", "fields": [{"title": "Key", "value": "k", "copy": true, "secret": true}]}}"#.utf8))
        XCTAssertTrue(made.ok)
        XCTAssertEqual(made.result?.fields?.first?.secret, true)
        XCTAssertEqual(made.webURL?.host, "example.com")
        let refused = try JSONDecoder().decode(AppViewResult.self, from: Data(#"{"ok": false, "errors": {"label": "taken"}, "url": "file:///etc/passwd"}"#.utf8))
        XCTAssertEqual(refused.errors, ["label": "taken"])
        XCTAssertNil(refused.webURL)
        let data = try JSONDecoder().decode(AppViewData.self, from: Data(#"{"ok": true, "data": {"id": "one"}}"#.utf8))
        XCTAssertEqual(data.items.count, 1)
        XCTAssertEqual(AppActionPath.row(tab: "keys", index: 2), "tabs.keys.row.2")
        XCTAssertEqual(AppActionPath.submit(form: "connect"), "forms.connect.submit")
    }

    func testAFormOpenedOnARowKeepsTheRowBesideWhatWasPicked() throws {
        let context = AppViewContext(
            item: .object(["id": .string("g1"), "name": .string("Engineering")]), values: ["connection": .string("mail"), "token": .string("s3cret")],
            pick: .object(["id": .string("mail"), "name": .string("Mail")]), step: .object(["redirect": .string("https://hub.example.com/cb")]))
        XCTAssertEqual(context.fill("{name} {id} / {item.name} {item.id} / {pick.name} / {form.connection} / {step.redirect}"),
                       "Mail mail / Engineering g1 / Mail / mail / https://hub.example.com/cb")
        XCTAssertTrue(context.holds("item.id == g1"))
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(context.without(["token"]))) as? [String: Any]
        XCTAssertEqual(Set(sent?.keys.map { $0 } ?? []), ["item", "values", "pick"])
        XCTAssertEqual((sent?["values"] as? [String: String]), ["connection": "mail"])
        XCTAssertEqual(AppViewContext(item: .object(["id": .string("g1")])).lookup("pick.id"), "")
    }

    func testAFilterOptionCanCarryItsOwnCondition() throws {
        let filter = try JSONDecoder().decode(AppViews.Filter.self, from: Data(#"""
        {"title": "Show", "style": "segmented", "options": [
          {"value": "installed", "title": "Installed", "when": "installed == true"},
          {"value": "custom", "title": "Custom", "when": "origin == custom"}]}
        """#.utf8))
        XCTAssertTrue(filter.isSegmented)
        XCTAssertEqual(filter.key, "Show")
        let installed = AppViewContext(item: .object(["installed": .bool(true), "origin": .string("catalog")]))
        XCTAssertTrue(filter.passes("installed", item: installed))
        XCTAssertFalse(filter.passes("custom", item: installed))
        XCTAssertTrue(filter.passes("", item: installed))
        let (_, views) = try hub()
        let rows = AppViewList.rows(views.tabs[0], items: [
            item("tracker", installed: true, status: "connected"), item("mail", installed: false, status: "none"),
        ])
        XCTAssertEqual(AppViewList.narrowed(rows, search: "", filters: ["Show": "installed"], definitions: [filter]).map(\.id), ["tracker"])
    }

    func testAMultiSelectStartsWithTheListItsDefaultNames() throws {
        let fromYAML = try JSONDecoder().decode(AppViews.Input.self, from: Data(#"{"id": "tools", "title": "Tools", "type": "multi-select", "default": "read,write"}"#.utf8))
        let fromACommand = try JSONDecoder().decode(AppViews.Input.self, from: Data(#"{"id": "tools", "title": "Tools", "type": "multi-select", "default": ["read", "write"]}"#.utf8))
        for input in [fromYAML, fromACommand] {
            XCTAssertEqual(AppViewFormState.initial(input, context: AppViewContext()), .list([.string("read"), .string("write")]))
        }
    }

    func testAListSendsItsSourceWhatItShowsAndOnlyWhatTheSourceTakes() throws {
        let (_, views) = try hub()
        let remote = AppViewRemote(tab: views.tabs[0], source: views.sources["connectors"])
        let context = remote.context(search: " feed two ", chosen: ["installed": "true", "Show": "x"], page: 2, limit: 20, cursor: "c2")
        XCTAssertEqual(context.lookup("list.search"), "feed two")
        XCTAssertEqual(context.lookup("list.page"), "2")
        XCTAssertEqual(context.lookup("list.limit"), "20")
        XCTAssertEqual(context.lookup("list.cursor"), "c2")
        XCTAssertEqual(context.lookup("filter.installed"), "true")
        XCTAssertEqual(context.lookup("filter.origin"), "")
        XCTAssertEqual(context.filter, ["installed": "true"])
        XCTAssertEqual(context.fill("{list}{filter}"), "")
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(context)) as? [String: Any]
        XCTAssertEqual((sent?["list"] as? [String: Any])?["page"] as? Int, 2)
        XCTAssertEqual(sent?["filter"] as? [String: String], ["installed": "true"])
    }

    func testAPageSaysWhetherAnotherFollows() throws {
        func data(_ json: String) throws -> AppViewData { try JSONDecoder().decode(AppViewData.self, from: Data(json.utf8)) }
        let said = try data(#"{"ok": true, "data": [{"id": "a"}], "total": 3486, "more": true}"#)
        XCTAssertEqual(said.total, 3486)
        XCTAssertTrue(said.hasMore(limit: 50))
        XCTAssertFalse(try data(#"{"ok": true, "data": [{"id": "a"}], "more": false}"#).hasMore(limit: 1))
        XCTAssertTrue(try data(#"{"ok": true, "data": [{"id": "a"}], "next": "c2"}"#).hasMore(limit: 50))
        XCTAssertFalse(try data(#"{"ok": true, "data": [{"id": "a"}], "next": ""}"#).hasMore(limit: 1))
        XCTAssertTrue(try data(#"{"ok": true, "data": [{"id": "a"}, {"id": "b"}]}"#).hasMore(limit: 2))
        XCTAssertFalse(try data(#"{"ok": true, "data": [{"id": "a"}]}"#).hasMore(limit: 2))
    }

    func testOneRowIsReplacedOrDroppedWhereItIs() {
        let rows: [AppJSON] = ["a", "b", "c"].map { .object(["id": .string($0), "status": .string("none")]) }
        let changed = AppViewRemote.replacing(rows, with: .object(["id": .string("b"), "status": .string("connected")]), removing: nil)
        XCTAssertEqual(changed.map { $0.value(at: "status")?.text }, ["none", "connected", "none"])
        XCTAssertEqual(AppViewRemote.replacing(rows, with: nil, removing: "a").map { $0.value(at: "id")?.text }, ["b", "c"])
        XCTAssertEqual(AppViewRemote.replacing(rows, with: .object(["id": .string("zz")]), removing: nil), rows)
    }
}
