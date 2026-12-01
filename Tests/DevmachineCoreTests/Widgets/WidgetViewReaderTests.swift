import XCTest
@testable import DevmachineCore

final class WidgetViewReaderTests: XCTestCase {
    private func command(_ parse: ParseMode) -> WidgetSource {
        .command(CommandSource(run: "x", script: nil, args: [], shell: false, target: .local, every: .interval(60),
                               timeout: 30, mode: .poll, keep: 200, parse: parse))
    }

    private let url = WidgetSource.url(URLSource(url: "https://example.com", every: .interval(30), timeout: 30, parse: .status))
    private let session = WidgetSource.session(SessionSource(target: .local, session: "main", every: .interval(2)))

    private func read(
        _ fields: [String: WidgetValue], _ source: WidgetSource, writesParse: Bool = true,
        scope: WidgetScope = .inline(contextKeys: [])
    ) throws -> WidgetView {
        try WidgetViewReader.read(.object(fields), source: source, sourceWritesParse: writesParse, scope: scope)
    }

    private func problem(
        _ fields: [String: WidgetValue], _ source: WidgetSource, writesParse: Bool = true,
        scope: WidgetScope = .inline(contextKeys: [])
    ) -> WidgetSpecProblem? {
        do {
            _ = try read(fields, source, writesParse: writesParse, scope: scope)
            return nil
        } catch let problem as WidgetSpecProblem {
            return problem
        } catch {
            XCTFail("unexpected \(error)")
            return nil
        }
    }

    func testDefaults() throws {
        let view = try read(["kind": .string("text")], command(.text))
        XCTAssertEqual(view, WidgetView(kind: "text"))
        XCTAssertTrue(view.wrap)
        XCTAssertEqual(try read(["kind": .string("gauge")], command(.number)).max, 100)
        XCTAssertEqual(try read(["kind": .string("web")], url, writesParse: false).zoom, 1)
    }

    func testFieldsAreRead() throws {
        let gauge = try read(["kind": .string("gauge"), "value": .string("{{json.used}}"), "unit": .string("%"),
                              "warn": .int(80), "crit": .int(95)], command(.json))
        XCTAssertEqual(gauge.value, "{{json.used}}")
        XCTAssertEqual(gauge.warn, 80)
        XCTAssertEqual(gauge.crit, 95)
        let status = try read(["kind": .string("status"), "ok": .string("< 300"), "warn": .string("< 500")], url, writesParse: false)
        XCTAssertEqual(status.okRule, StatusRule(op: .lt, operand: .number(300)))
        XCTAssertEqual(status.warnRule, StatusRule(op: .lt, operand: .number(500)))
        let list = try read(["kind": .string("list"), "item": .object(["title": .string("{{item.name}}"),
                                                                       "link": .string("{{item.url}}")])], command(.json))
        XCTAssertEqual(list.item, ListItemTemplate(title: "{{item.name}}", subtitle: nil, status: nil, link: "{{item.url}}"))
    }

    func testANumberViewReadsHideZero() throws {
        let source = WidgetSource.provider(ProviderSource(name: "app/open-pull-requests", with: [:], every: "60s"))
        let scope = WidgetScope.package(inputs: [], contextKeys: [])
        XCTAssertTrue(try read(["kind": .string("number"), "hide_zero": .bool(true)], source, writesParse: false, scope: scope).hideZero)
        XCTAssertFalse(try read(["kind": .string("number")], source, writesParse: false, scope: scope).hideZero)
        XCTAssertEqual(
            problem(["kind": .string("number"), "hide_zero": .string("yes")], source, writesParse: false, scope: scope),
            WidgetSpecProblem(["hide_zero"], "view.hide_zero must be true or false"))
    }

    func testTerminalTakesASessionByKind() throws {
        XCTAssertEqual(try read(["kind": .string("terminal"), "tail": .int(40)], session).tail, 40)
        XCTAssertNotNil(problem(["kind": .string("text")], session))
    }

    func testEachRuleNamesItsField() {
        let cases: [(String, [String: WidgetValue], WidgetSource, Bool, [String], String)] = [
            ("unknown kind", ["kind": .string("pie")], command(.text), true, ["kind"], "view.kind \"pie\" is not one of"),
            ("does not accept", ["kind": .string("gauge")], command(.text), true, ["kind"],
             "view.kind \"gauge\" takes number, json, and this command source gives text"),
            ("unknown field", ["kind": .string("text"), "color": .string("red")], command(.text), true, ["color"],
             "view.color is not a field of a text view"),
            ("web with parse", ["kind": .string("web")], url, true, ["kind"], "a web view loads the page itself: remove source.parse"),
            ("json needs value", ["kind": .string("number")], command(.json), true, ["value"],
             "view.value picks what to show out of the JSON"),
            ("value without json", ["kind": .string("number"), "value": .string("{{json.a}}")], command(.number), true,
             ["value"], "view.value only applies when source.parse is json"),
            ("value not a json template", ["kind": .string("number"), "value": .string("{{inputs.a}}")], command(.json),
             true, ["value"], "template {{inputs.a}} in view.value names json.<path>, like {{json.disk.used}}"),
            ("item in value", ["kind": .string("number"), "value": .string("{{item}}")], command(.json), true,
             ["value"], "template {{item}} in view.value names json.<path>, like {{json.disk.used}}"),
            ("item path needs json", ["kind": .string("list"), "item": .object(["title": .string("{{item.name}}")])],
             command(.lines), true, ["item", "title"], "template {{item.name}} in view.item.title reads a field, and only JSON items have fields: use {{item}}"),
            ("tail range", ["kind": .string("text"), "tail": .int(9000)], command(.text), true, ["tail"],
             "view.tail 9000 is outside 1 to 2000 lines"),
            ("gauge order", ["kind": .string("gauge"), "min": .int(10), "max": .int(5)], command(.number), true, ["min"],
             "view.min must be below view.max"),
            ("zoom range", ["kind": .string("web"), "zoom": .int(3)], url, false, ["zoom"], "view.zoom is between 0.5 and 2"),
            ("bad rule", ["kind": .string("status"), "ok": .string("about 300")], url, false, ["ok"],
             "view.ok \"about 300\" is not a rule"),
            ("bad format", ["kind": .string("number"), "format": .string("money")], command(.number), true, ["format"],
             "view.format \"money\" is one of plain, percent, bytes, duration"),
        ]
        for (name, fields, source, writesParse, path, message) in cases {
            let found = problem(fields, source, writesParse: writesParse)
            XCTAssertEqual(found?.path, path, name)
            XCTAssertTrue(found?.message.contains(message) ?? false, "\(name): \(String(describing: found))")
        }
    }

    func testValueMayHoldTextAroundJSONTemplatesLikeTheCLI() throws {
        for value in ["{{json.a}}%", "{{json.a}} of {{json.b}}", "{{ json.disk.used }}"] {
            XCTAssertEqual(try read(["kind": .string("number"), "value": .string(value)], command(.json)).value, value)
        }
        XCTAssertEqual(
            problem(["kind": .string("number"), "value": .string("used")], command(.json))?.message,
            "view.value \"used\" names no field: write it like \"{{json.used}}\"")
        XCTAssertEqual(problem(["kind": .string("number"), "value": .string("")], command(.json))?.path, ["value"])
        XCTAssertNil(problem(["kind": .string("number"), "value": .string("")], command(.number)))
    }

    func testItemTemplatesFollowTheCLIScopeRules() {
        func item(_ title: String, _ source: WidgetSource, scope: WidgetScope = .inline(contextKeys: ["repo"])) -> String? {
            problem(["kind": .string("list"), "item": .object(["title": .string(title)])], source, scope: scope)?.message
        }
        XCTAssertNil(item("{{item}}", command(.lines)))
        XCTAssertNil(item("{{ item }} in {{context.repo}}", command(.lines)))
        XCTAssertNil(item("{{item.name}}", command(.json)))
        XCTAssertEqual(
            item("{{item[0]}}", command(.json)),
            "template {{item[0]}} in view.item.title names neither inputs.<name> nor context.<name>")
        XCTAssertEqual(
            item("{{item.}}", command(.json)),
            "template {{item.}} in view.item.title names neither inputs.<name> nor context.<name>")
        XCTAssertEqual(
            item("{{foo}}", command(.lines)), "template {{foo}} in view.item.title names neither inputs.<name> nor context.<name>")
        XCTAssertEqual(
            item("{{inputs.label}}", command(.lines)),
            "template {{inputs.label}} in view.item.title: a widget written in a board has no inputs")
        XCTAssertNil(item("{{inputs.label}}", command(.lines), scope: .package(inputs: ["label"], contextKeys: [])))
        XCTAssertEqual(
            item("{{inputs.label}}", command(.lines), scope: .package(inputs: [], contextKeys: [])),
            "template {{inputs.label}} in view.item.title needs inputs.label")
        XCTAssertEqual(
            item("{{context.branch}}", command(.lines)),
            "template {{context.branch}} in view.item.title needs context.branch to be declared")
    }

    func testItemIsOnlyRefusedWhereTheCLIRefusesIt() {
        XCTAssertNil(problem(["kind": .string("number"), "unit": .string("{{item}}")], command(.number)))
        XCTAssertNil(problem(["kind": .string("gauge"), "unit": .string("{{item.x}}")], command(.number)))
    }

    func testTailZeroIsUnset() throws {
        XCTAssertNil(try read(["kind": .string("text"), "tail": .int(0)], command(.text)).tail)
        XCTAssertNil(try read(["kind": .string("terminal"), "tail": .int(0)], session).tail)
    }

    func testATextStatusSourceRefusesSizeRules() {
        let prompt = WidgetSource.prompt(PromptSource(harness: .claude, prompt: "x", target: .local, every: .manual, timeout: 300))
        for rule in ["< 300", "<= 300", "> 300", ">= 300"] {
            XCTAssertEqual(
                problem(["kind": .string("status"), "ok": .string(rule)], command(.text))?.message,
                "view.ok \"\(rule)\" compares by size, and this command source gives text: use == or !=")
            XCTAssertEqual(problem(["kind": .string("status"), "warn": .string(rule)], prompt)?.path, ["warn"])
            XCTAssertNil(problem(["kind": .string("status"), "ok": .string(rule)], command(.number)))
            XCTAssertNil(problem(["kind": .string("status"), "ok": .string(rule)], url, writesParse: false))
        }
        XCTAssertNil(problem(["kind": .string("status"), "ok": .string("== \"up\""), "warn": .string("!= 3")], command(.text)))
    }

    func testStatusRules() {
        XCTAssertEqual(StatusRule.parse("<= 2.5"), StatusRule(op: .le, operand: .number(2.5)))
        XCTAssertEqual(StatusRule.parse("== \"ok\""), StatusRule(op: .eq, operand: .text("ok")))
        XCTAssertEqual(StatusRule.parse("!= \"down\""), StatusRule(op: .ne, operand: .text("down")))
        XCTAssertNil(StatusRule.parse("< \"ok\""))
        XCTAssertNil(StatusRule.parse("300"))
        XCTAssertNil(StatusRule.parse("< 1e3"))
        XCTAssertNil(StatusRule.parse("> inf"))
        XCTAssertNil(StatusRule.parse("== \"a\"b\""))
        XCTAssertNil(StatusRule.parse("< ٣"))
        XCTAssertEqual(StatusRule.parse("\n< 300\n"), StatusRule(op: .lt, operand: .number(300)))
        XCTAssertEqual(StatusRule.parse("<\n300"), StatusRule(op: .lt, operand: .number(300)))
        XCTAssertEqual(StatusRule.parse("== \"\""), StatusRule(op: .eq, operand: .text("")))
        XCTAssertEqual(StatusRule.parse(">= -1"), StatusRule(op: .ge, operand: .number(-1)))
    }

    private func manual(mode: CommandMode = .poll, every: WidgetEvery = .manual) -> WidgetSource {
        .command(CommandSource(run: "say", script: nil, args: ["hello"], shell: false, target: .local, every: every,
                               timeout: 30, mode: mode, keep: 200, parse: .text))
    }

    func testAButtonReadsItsIconAndLabel() throws {
        let view = try read(["kind": .string("button"), "icon": .string(" bolt.fill "), "label": .string("Deploy")], manual())
        XCTAssertEqual(view.kind, "button")
        XCTAssertEqual(view.icon, "bolt.fill")
        XCTAssertEqual(view.label, "Deploy")
        let bare = try read(["kind": .string("button"), "label": .string("  ")], manual())
        XCTAssertNil(bare.icon)
        XCTAssertNil(bare.label)
    }

    func testAButtonSitsOnlyOnACommandThatRunsWhenPressed() {
        XCTAssertEqual(
            problem(["kind": .string("button")], manual(every: .interval(60)))?.message,
            "a button runs its command when it is pressed: write source.every: manual")
        XCTAssertEqual(
            problem(["kind": .string("button")], manual(mode: .stream, every: .continuous))?.message,
            "a button runs its command when it is pressed, and a stream runs all the time: remove source.mode")
        XCTAssertEqual(
            problem(["kind": .string("button")], url, writesParse: false)?.message,
            "view.kind \"button\" takes kind:command, and this url source gives status")
    }

    func testAButtonMayAskToBeHeld() throws {
        XCTAssertFalse(try read(["kind": .string("button")], manual()).hold)
        XCTAssertTrue(try read(["kind": .string("button"), "hold": .bool(true)], manual()).hold)
        XCTAssertEqual(
            problem(["kind": .string("button"), "hold": .string("yes")], manual())?.message, "view.hold must be true or false")
        XCTAssertEqual(
            problem(["kind": .string("text"), "hold": .bool(true)], command(.text))?.message,
            "view.hold is not a field of a text view")
    }

    func testAButtonsWordsAreText() throws {
        XCTAssertEqual(problem(["kind": .string("button"), "icon": .object([:])], manual())?.message, "view.icon must be text")
        XCTAssertEqual(try read(["kind": .string("button"), "label": .int(3)], manual()).label, "3")
        XCTAssertEqual(problem(["kind": .string("button"), "label": .list([])], manual())?.path, ["label"])
        XCTAssertEqual(
            problem(["kind": .string("text"), "icon": .string("bolt")], command(.text))?.message,
            "view.icon is not a field of a text view")
    }

    private func toggleFields(_ extra: [String: WidgetValue] = [:]) -> [String: WidgetValue] {
        var fields: [String: WidgetValue] = [
            "kind": .string("toggle"),
            "turn_on": .object(["run": .string("lamp"), "args": .list([.string("on")])]),
            "turn_off": .object(["run": .string("lamp off"), "shell": .bool(true)]),
        ]
        fields.merge(extra) { _, new in new }
        return fields
    }

    func testAToggleReadsItsRuleAndItsTwoCommands() throws {
        let view = try read(toggleFields(["is_on": .string("== \"lit\"")]), command(.text))
        XCTAssertEqual(view.isOnRule, StatusRule(op: .eq, operand: .text("lit")))
        XCTAssertEqual(view.turnOn?.run, "lamp")
        XCTAssertEqual(view.turnOn?.args, ["on"])
        XCTAssertEqual(view.turnOn?.every, .manual)
        XCTAssertEqual(view.turnOn?.target, .local)
        XCTAssertEqual(view.turnOff?.shell, true)
        XCTAssertEqual(view.actions.map(\.key), ["turn_on", "turn_off"])
        XCTAssertTrue(WidgetView(kind: "text").actions.isEmpty)
    }

    func testAToggleNeedsBothCommands() {
        var fields = toggleFields()
        fields["turn_off"] = nil
        XCTAssertEqual(
            problem(fields, command(.text))?.message,
            "a toggle view needs view.turn_off: the command a press runs, such as {run: say, args: [hello]}")
        XCTAssertEqual(
            problem(toggleFields(["turn_on": .object(["args": .list([])])]), command(.text))?.message,
            "view.turn_on needs run: the program or shell line it runs")
        XCTAssertEqual(
            problem(toggleFields(["turn_on": .string("lamp on")]), command(.text))?.message,
            "view.turn_on must be a mapping with run, the program or shell line it runs")
    }

    func testAPressFollowsTheRulesOfACommandSource() {
        let cases: [([String: WidgetValue], [String], String)] = [
            (["run": .string("lamp on")], ["turn_on", "run"],
             "view.turn_on.run \"lamp on\" has spaces: put each argument in view.turn_on.args, or set shell: true to run it as a shell line"),
            (["run": .string("lamp"), "script": .string("/bin/x")], ["turn_on", "script"],
             "view.turn_on.script is not a field of what a press runs: it takes args, run, shell, target, timeout"),
            (["run": .string("lamp"), "every": .string("5s")], ["turn_on", "every"],
             "view.turn_on.every is not a field of what a press runs: it takes args, run, shell, target, timeout"),
            (["run": .string("{{context.tool}}")], ["turn_on", "run"],
             "template {{context.tool}} in view.turn_on.run needs context.tool to be declared"),
            (["run": .string("lamp"), "args": .list([.string("{{inputs.x}}")])], ["turn_on", "args", "0"],
             "template {{inputs.x}} in view.turn_on.args[0]: a widget written in a board has no inputs"),
            (["run": .string("lamp"), "timeout": .string("1h")], ["turn_on", "timeout"],
             "view.turn_on.timeout 1h is above the 10m maximum"),
            (["run": .string("lamp"), "target": .string("moon")], ["turn_on", "target"],
             "view.turn_on.target \"moon\": write local, {machine: <name>} or {workspace: <name>}"),
        ]
        for (action, path, message) in cases {
            let found = problem(toggleFields(["turn_on": .object(action)]), command(.text))
            XCTAssertEqual(found?.message, message)
            XCTAssertEqual(found?.path, path, message)
        }
    }

    func testAToggleRuleFollowsTheStatusRules() {
        XCTAssertEqual(
            problem(toggleFields(["is_on": .string("lit")]), command(.text))?.message,
            "view.is_on \"lit\" is not a rule such as < 300 or == \"ok\"")
        XCTAssertEqual(
            problem(toggleFields(["is_on": .string("> 0")]), command(.text))?.message,
            "view.is_on \"> 0\" compares by size, and this command source gives text: use == or !=")
        XCTAssertNil(problem(toggleFields(["is_on": .string("> 0")]), command(.number)))
        XCTAssertEqual(
            problem(toggleFields(), command(.json))?.message,
            "view.value picks what to show out of the JSON: write it like \"{{json.used}}\"")
        XCTAssertEqual(
            problem(toggleFields(), command(.lines))?.message,
            "view.kind \"toggle\" takes text, number, json, and this command source gives lines")
    }

    private func button(_ fields: [String: WidgetValue]) -> WidgetValue { .object(fields) }

    func testAGridReadsItsButtonsInOrder() throws {
        let view = try read([
            "kind": .string("buttons"), "columns": .int(2),
            "buttons": .list([
                button(["label": .string("Hello"), "icon": .string("hand.wave"), "run": .string("say"), "args": .list([.string("hello")])]),
                button(["label": .string("Trash"), "run": .string("rm -rf x"), "shell": .bool(true), "hold": .bool(true)]),
            ]),
        ], .none)
        XCTAssertEqual(view.columns, 2)
        XCTAssertEqual(view.buttons.map(\.key), ["0", "1"])
        XCTAssertEqual(view.buttons.map(\.label), ["Hello", "Trash"])
        XCTAssertEqual(view.buttons[0].icon, "hand.wave")
        XCTAssertEqual(view.buttons[0].command.args, ["hello"])
        XCTAssertTrue(view.buttons[1].hold)
        XCTAssertTrue(view.buttons[1].command.shell)
        XCTAssertEqual(view.actions, view.buttons)
        XCTAssertEqual(view.action("1")?.label, "Trash")
    }

    func testAGridNeedsButtonsAndEachOneALabelAndACommand() {
        let one = button(["label": .string("Hello"), "run": .string("say")])
        let cases: [([String: WidgetValue], String)] = [
            (["kind": .string("buttons")], "a buttons view needs view.buttons: a list such as [{label: Hello, run: say, args: [hello]}]"),
            (["kind": .string("buttons"), "buttons": .list([])], "a buttons view needs view.buttons: a list such as [{label: Hello, run: say, args: [hello]}]"),
            (["kind": .string("buttons"), "buttons": .list(Array(repeating: one, count: 13))],
             "view.buttons has 13 buttons, and a grid holds at most 12"),
            (["kind": .string("buttons"), "buttons": .list([button(["run": .string("say")])])],
             "view.buttons[0] needs label: the words on the button"),
            (["kind": .string("buttons"), "buttons": .list([one, button(["label": .string("B")])])],
             "view.buttons[1] needs run: the program or shell line it runs"),
            (["kind": .string("buttons"), "buttons": .list([button(["label": .string("B"), "run": .string("say hi")])])],
             "view.buttons[0].run \"say hi\" has spaces: put each argument in view.buttons[0].args, or set shell: true to run it as a shell line"),
            (["kind": .string("buttons"), "buttons": .list([button(["label": .string("B"), "run": .string("say"), "every": .string("5s")])])],
             "view.buttons[0].every is not a field of a button: it takes args, hold, icon, label, run, shell, target, timeout"),
            (["kind": .string("buttons"), "buttons": .list([button(["label": .string("B"), "run": .string("say"), "hold": .int(1)])])],
             "view.buttons[0].hold must be true or false"),
            (["kind": .string("buttons"), "buttons": .list([one]), "columns": .int(9)], "view.columns 9 is outside 1 to 6"),
        ]
        for (fields, message) in cases {
            XCTAssertEqual(problem(fields, .none)?.message, message)
        }
        XCTAssertEqual(
            problem(["kind": .string("buttons"), "buttons": .list([one, button(["label": .string("B")])])], .none)?.path,
            ["buttons", "1", "run"])
    }

    func testAGridSitsOnlyOnASourceThatReadsNothing() {
        let one = button(["label": .string("Hello"), "run": .string("say")])
        XCTAssertEqual(
            problem(["kind": .string("buttons"), "buttons": .list([one])], command(.text))?.message,
            "view.kind \"buttons\" takes kind:none, and this command source gives text")
        XCTAssertEqual(
            problem(["kind": .string("text")], .none)?.message,
            "view.kind \"text\" takes text, lines, ansi, and this none source gives a session screen")
    }

    private func launcher(_ fields: [String: WidgetValue]) -> [String: WidgetValue] {
        fields.merging(["kind": .string("launcher")]) { first, _ in first }
    }

    func testALauncherOpensAPageASessionOrAWorkspace() throws {
        XCTAssertEqual(
            try read(launcher(["url": .string("https://example.com/status")]), .none).launch,
            .url(try XCTUnwrap(URL(string: "https://example.com/status"))))
        XCTAssertEqual(
            try read(launcher(["workspace": .string("acme"), "session": .string("main")]), .none).launch,
            .session(workspace: "acme", name: "main"))
        XCTAssertEqual(try read(launcher(["session": .string("notes")]), .none).launch, .session(workspace: nil, name: "notes"))
        XCTAssertEqual(try read(launcher(["workspace": .string("acme")]), .none).launch, .workspace("acme"))
        XCTAssertTrue(try read(launcher(["workspace": .string("acme")]), .none).actions.isEmpty, "a launcher runs nothing")
    }

    func testALauncherOpensOnlyAWebAddress() {
        for address in ["file:///etc/passwd", "ssh://example.com", "javascript:alert(1)", "example.com", "https://", "x-apple.systempreferences:"] {
            XCTAssertEqual(
                problem(launcher(["url": .string(address)]), .none)?.message,
                "view.url \"\(address)\" starts with http:// or https://", address)
        }
    }

    func testALauncherOpensOneThing() {
        XCTAssertEqual(
            problem(launcher([:]), .none)?.message,
            "a launcher view needs something to open: view.url, view.workspace, or view.session (with view.workspace, or alone for a session on this Mac)")
        XCTAssertEqual(
            problem(launcher(["url": .string("https://example.com"), "session": .string("main")]), .none)?.message,
            "view.url opens a web page, so the launcher takes no workspace or session beside it")
        XCTAssertEqual(
            problem(launcher(["workspace": .string("{{context.selected}}")]), .none)?.message,
            "view.workspace cannot hold a template: it names one thing to open")
        XCTAssertEqual(
            problem(launcher(["url": .string("https://example.com"), "run": .string("say")]), .none)?.message,
            "view.run is not a field of a launcher view")
    }

    func testAStatCardReadsItsWindowAndWhichWayIsGood() throws {
        let stat = try read([
            "kind": .string("stat"), "value": .string("{{json.used}}"), "format": .string("bytes"), "window": .string("6h"),
            "good": .string("down"), "warn": .int(80), "crit": .int(95),
        ], command(.json))
        XCTAssertEqual(stat.window, 6 * 3600)
        XCTAssertEqual(stat.good, .down)
        XCTAssertEqual(stat.format, .bytes)
        XCTAssertEqual(stat.warn, 80)
        let plain = try read(["kind": .string("stat")], command(.number))
        XCTAssertNil(plain.window)
        XCTAssertEqual(plain.windowSeconds, 3600)
        XCTAssertEqual(plain.good, .up)
    }

    func testAStatCardRefusesWhatItCannotDraw() {
        XCTAssertEqual(problem(["kind": .string("stat"), "window": .string("30s")], command(.number))?.message,
                       "view.window 30s is outside 1m to 24h")
        XCTAssertEqual(problem(["kind": .string("stat"), "window": .string("2d")], command(.number))?.message,
                       "view.window 2d is not a duration such as 1h")
        XCTAssertEqual(problem(["kind": .string("stat"), "window": .int(60)], command(.number))?.message,
                       "view.window 60 is not a duration such as 1h")
        XCTAssertEqual(problem(["kind": .string("stat"), "good": .string("sideways")], command(.number))?.message,
                       "view.good \"sideways\" is one of up, down, none")
        XCTAssertEqual(problem(["kind": .string("stat")], command(.json))?.path, ["value"])
        XCTAssertEqual(problem(["kind": .string("stat")], command(.text))?.path, ["kind"])
        XCTAssertEqual(problem(["kind": .string("stat"), "min": .int(1)], command(.number))?.message,
                       "view.min is not a field of a stat view")
    }

    func testAProgressRingReadsItsGoalAsANumberOrATemplate() throws {
        XCTAssertNil(try read(["kind": .string("progress")], command(.number)).goal)
        XCTAssertEqual(try read(["kind": .string("progress"), "goal": .int(8)], command(.number)).goal, 8)
        XCTAssertEqual(try read(["kind": .string("progress"), "goal": .double(2.5)], command(.number)).goal, 2.5)
        let fromJSON = try read(
            ["kind": .string("progress"), "value": .string("{{json.used}}"), "goal": .string("{{json.total}}")], command(.json))
        XCTAssertEqual(fromJSON.goalTemplate, "{{json.total}}")
        XCTAssertNil(fromJSON.goal)
    }

    func testAProgressRingRefusesAGoalItCannotMeasureAgainst() {
        XCTAssertEqual(problem(["kind": .string("progress"), "goal": .int(0)], command(.number))?.message,
                       "view.goal 0 must be above 0")
        XCTAssertEqual(problem(["kind": .string("progress"), "goal": .int(-4)], command(.number))?.message,
                       "view.goal -4 must be above 0")
        XCTAssertEqual(problem(["kind": .string("progress"), "goal": .string("{{json.total}}")], command(.number))?.message,
                       "view.goal reads a field only when source.parse is json: write a number")
        XCTAssertEqual(problem(["kind": .string("progress"), "goal": .string("plenty")], command(.number))?.message,
                       "view.goal plenty is a number, or a template such as \"{{json.total}}\"")
        XCTAssertEqual(
            problem(["kind": .string("progress"), "value": .string("{{json.used}}"), "goal": .string("{{inputs.total}}")],
                    command(.json))?.message,
            "template {{inputs.total}} in view.goal names json.<path>, like {{json.disk.used}}")
        XCTAssertEqual(problem(["kind": .string("progress"), "window": .string("1h")], command(.number))?.message,
                       "view.window is not a field of a progress view")
    }

    func testAnUptimeBarReadsItsRulesWindowAndSlices() throws {
        let bar = try read([
            "kind": .string("uptime"), "ok": .string("< 300"), "warn": .string("< 500"), "window": .string("6h"),
            "slices": .int(36),
        ], url, writesParse: false)
        XCTAssertEqual(bar.okRule, StatusRule(op: .lt, operand: .number(300)))
        XCTAssertEqual(bar.warnRule, StatusRule(op: .lt, operand: .number(500)))
        XCTAssertNil(bar.warn)
        XCTAssertEqual(bar.windowSeconds, 6 * 3600)
        XCTAssertEqual(bar.sliceCount, 36)
        let plain = try read(["kind": .string("uptime")], command(.text))
        XCTAssertEqual(plain.windowSeconds, 86_400)
        XCTAssertEqual(plain.sliceCount, 48)
        XCTAssertTrue(WidgetContract.current.viewGrows("uptime"))
    }

    func testAnUptimeBarRefusesWhatItsHistoryCannotHold() {
        XCTAssertEqual(problem(["kind": .string("uptime"), "slices": .int(3)], command(.text))?.message,
                       "view.slices 3 is outside 4 to 120")
        XCTAssertEqual(problem(["kind": .string("uptime"), "slices": .int(121)], command(.text))?.message,
                       "view.slices 121 is outside 4 to 120")
        XCTAssertEqual(problem(["kind": .string("uptime"), "slices": .double(4.5)], command(.text))?.message,
                       "view.slices 4.5 is outside 4 to 120")
        XCTAssertEqual(problem(["kind": .string("uptime"), "window": .string("5m")], command(.text))?.message,
                       "view.window 5m is outside 10m to 168h")
        XCTAssertEqual(problem(["kind": .string("uptime"), "window": .string("200h")], command(.text))?.message,
                       "view.window 200h is outside 10m to 168h")
        XCTAssertEqual(problem(["kind": .string("uptime"), "ok": .string("< 300")], command(.text))?.message,
                       "view.ok \"< 300\" compares by size, and this command source gives text: use == or !=")
        XCTAssertEqual(problem(["kind": .string("uptime")], command(.lines))?.path, ["kind"])
    }

    func testAGridReadsWhereItsItemsAreAndHowToReadOne() throws {
        let grid = try read([
            "kind": .string("grid"), "items": .string("{{json.services}}"), "name": .string("{{item.host}}"),
            "state": .string("{{item.ms}}"), "ok": .string("< 100"), "warn": .string("< 1000"),
        ], command(.json))
        XCTAssertEqual(grid.items, "{{json.services}}")
        XCTAssertEqual(grid.nameTemplate, "{{item.host}}")
        XCTAssertEqual(grid.stateTemplate, "{{item.ms}}")
        XCTAssertEqual(grid.okRule, StatusRule(op: .lt, operand: .number(100)))
        let plain = try read(["kind": .string("grid")], command(.json))
        XCTAssertNil(plain.items)
        XCTAssertNil(plain.nameTemplate)
        XCTAssertFalse(WidgetContract.current.viewGrows("grid"))
    }

    func testAGridRefusesTemplatesThatReadNoItem() {
        XCTAssertEqual(problem(["kind": .string("grid")], command(.lines))?.path, ["kind"])
        XCTAssertEqual(problem(["kind": .string("grid"), "items": .string("services")], command(.json))?.message,
                       "view.items \"services\" names the list as one template, like \"{{json.services}}\"")
        XCTAssertEqual(problem(["kind": .string("grid"), "name": .string("api")], command(.json))?.message,
                       "view.name \"api\" reads each item: write it like \"{{item.name}}\"")
        XCTAssertEqual(problem(["kind": .string("grid"), "state": .string("{{json.state}}")], command(.json))?.path, ["state"])
        XCTAssertEqual(problem(["kind": .string("grid"), "value": .string("{{json.a}}")], command(.json))?.message,
                       "view.value is not a field of a grid view")
    }

    func testATopListReadsItsValueLimitAndOrder() throws {
        let top = try read([
            "kind": .string("top"), "items": .string("{{json.processes}}"), "name": .string("{{item.command}}"),
            "value": .string("{{item.cpu}}"), "limit": .int(8), "sort": .string("asc"), "unit": .string("%"), "max": .int(100),
            "warn": .int(50), "crit": .int(90),
        ], command(.json))
        XCTAssertEqual(top.value, "{{item.cpu}}")
        XCTAssertEqual(top.nameTemplate, "{{item.command}}")
        XCTAssertEqual(top.limit, 8)
        XCTAssertEqual(top.sort, .asc)
        XCTAssertEqual(top.max, 100)
        XCTAssertEqual(top.crit, 90)
        let plain = try read(["kind": .string("top"), "value": .string("{{item}}")], command(.json))
        XCTAssertNil(plain.limit)
        XCTAssertEqual(plain.sort, .desc)
        XCTAssertTrue(WidgetContract.current.viewGrows("top"))
    }

    func testATopListRefusesWhatItCannotSort() {
        XCTAssertEqual(problem(["kind": .string("top")], command(.json))?.message,
                       "a top view needs view.value: the number of each item, such as \"{{item.cpu}}\"")
        XCTAssertEqual(problem(["kind": .string("top"), "value": .string("{{json.cpu}}")], command(.json))?.path, ["value"])
        XCTAssertEqual(problem(["kind": .string("top"), "value": .string("cpu")], command(.json))?.message,
                       "view.value \"cpu\" reads each item: write it like \"{{item.value}}\"")
        let value = WidgetValue.string("{{item.cpu}}")
        XCTAssertEqual(problem(["kind": .string("top"), "value": value, "limit": .int(0)], command(.json))?.message,
                       "view.limit 0 is outside 1 to 50")
        XCTAssertEqual(problem(["kind": .string("top"), "value": value, "limit": .int(51)], command(.json))?.message,
                       "view.limit 51 is outside 1 to 50")
        XCTAssertEqual(problem(["kind": .string("top"), "value": value, "sort": .string("random")], command(.json))?.message,
                       "view.sort \"random\" is one of desc, asc, none")
        XCTAssertEqual(problem(["kind": .string("top"), "value": value], command(.lines))?.path, ["kind"])
    }
}
