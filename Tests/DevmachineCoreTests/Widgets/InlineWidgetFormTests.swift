import XCTest
@testable import DevmachineCore

final class InlineWidgetFormTests: XCTestCase {
    private func filled(_ template: InlineWidgetTemplate) -> InlineWidgetForm {
        var form = InlineWidgetForm(template: template)
        form.title = "Check"
        form.run = "df"
        form.url = "https://example.com"
        form.prompt = "Summarise the log"
        form.session = "main"
        form.shellLine = "cat /tmp/lamp"
        form.turnOnLine = "echo on > /tmp/lamp"
        form.turnOffLine = "echo off > /tmp/lamp"
        form.setLine = "echo \"$DM_INPUT_VALUE\" > /tmp/lamp"
        form.gridButtons = [GridButtonForm(label: "Hello", icon: "hand.wave", line: "say hello")]
        if template == .top { form.value = "{{item.cpu}}" }
        if template == .select {
            form.gridButtons = [
                GridButtonForm(label: "Low", line: "echo low > /tmp/lamp", value: "1"), GridButtonForm(label: "High", line: "echo high > /tmp/lamp"),
            ]
        }
        return form
    }

    private static let sourceKinds: [InlineWidgetTemplate: String] = [
        .command: "command", .urlStatus: "url", .webPage: "url", .prompt: "prompt", .session: "session",
        .button: "command", .toggle: "command", .buttons: "none", .launcher: "none", .slider: "command", .select: "command", .stat: "command", .progress: "command", .uptime: "command", .grid: "command", .top: "command", .timeseries: "command", .heatmap: "command",
    ]

    func testEveryTemplateBuildsAnEntryTheBoardReaderAccepts() throws {
        for surface in ["home", "sidebar", "menubar-panel"] {
            for template in InlineWidgetTemplate.allCases {
                switch filled(template).read(surface: surface, id: "check") {
                case let .success(inline):
                    XCTAssertEqual(inline.title, "Check")
                    XCTAssertEqual(inline.source.kind, Self.sourceKinds[template])
                case let .failure(problem):
                    XCTFail("\(surface) \(template): \(problem)")
                }
            }
        }
    }

    func testTheMenuBarOffersCommandAndURLStatusOnly() {
        XCTAssertEqual(InlineWidgetTemplate.offered(on: "slot"), [.command, .urlStatus])
        XCTAssertEqual(InlineWidgetTemplate.offered(on: "canvas"), InlineWidgetTemplate.allCases)
        XCTAssertEqual(InlineWidgetForm.views(for: "number", layout: "slot"), ["number", "status"])
        XCTAssertEqual(InlineWidgetForm.views(for: "number", layout: "canvas"), ["gauge", "number", "painel.arc-gauge", "sparkline", "status"])
        XCTAssertTrue(InlineWidgetForm.views(for: "text", layout: "canvas").contains("text"))
        XCTAssertFalse(InlineWidgetForm.views(for: "text", layout: "canvas").contains { $0.hasPrefix("app.") })
    }

    func testACommandInTheMenuBarReadsThere() {
        XCTAssertNoThrow(try filled(.command).read(surface: "menubar", id: "check").get())
        var form = filled(.command)
        form.view = "gauge"
        form.parse = "number"
        guard case let .failure(problem) = form.read(surface: "menubar", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "view")
    }

    func testAProblemLandsOnItsField() {
        var form = filled(.command)
        form.every = "2s"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "every")
        XCTAssertTrue(problem.message.contains("below the command minimum of 5s"), problem.message)
        XCTAssertFalse(problem.message.hasPrefix("widget"), problem.message)
        var url = filled(.urlStatus)
        url.url = ""
        guard case let .failure(urlProblem) = url.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(urlProblem.field, "url")
    }

    func testAnEmptyTitleIsAskedFor() {
        var form = filled(.command)
        form.title = "  "
        XCTAssertEqual(form.read(surface: "home", id: "check"), .failure(FormProblem(field: "title", message: "Give the widget a title.")))
    }

    func testArgumentsAreOnePerLineAndAShellLineSetsShell() throws {
        var form = filled(.command)
        form.args = "-h\n\n/var/log"
        guard case let .command(command) = try form.read(surface: "home", id: "check").get().source else { return XCTFail() }
        XCTAssertEqual(command.args, ["-h", "/var/log"])
        XCTAssertFalse(command.shell)
        form.commandStyle = .shell
        form.shellLine = "df -h | tail -1"
        guard case let .command(shell) = try form.read(surface: "home", id: "check").get().source else { return XCTFail() }
        XCTAssertTrue(shell.shell)
        XCTAssertEqual(shell.run, "df -h | tail -1")
        XCTAssertEqual(shell.args, [])
    }

    func testATargetIsWrittenAsTheContractSpellsIt() throws {
        var form = filled(.session)
        form.target = .machine("main")
        XCTAssertEqual(try form.read(surface: "home", id: "check").get().source.target, .machine("main"))
        form.target = .workspace("alice-dev")
        XCTAssertEqual(try form.read(surface: "home", id: "check").get().source.target, .workspace("alice-dev"))
    }

    func testAnInlineWidgetFillsTheFormAndReadsBackTheSame() throws {
        let board = try BoardCodec.decodeStack("""
            format: 1
            surface: sidebar
            widgets:
              - id: disk
                title: Disk
                source: {kind: command, run: df, args: [-h], target: {machine: main}, every: 2m, parse: lines}
                view: {kind: text}

            """)
        let old = try XCTUnwrap(board.entries[0].inline)
        let form = try XCTUnwrap(InlineWidgetForm(inline: old, surface: "sidebar"))
        XCTAssertEqual(form.template, .command)
        XCTAssertEqual(form.args, "-h")
        XCTAssertEqual(form.target, .machine("main"))
        XCTAssertEqual(form.every, "2m")
        XCTAssertEqual(form.parse, "lines")
        let again = try form.read(surface: "sidebar", id: "disk").get()
        XCTAssertEqual(again.source, old.source)
        XCTAssertEqual(again.view, old.view)
    }

    func testAnUnchangedSourceKeepsItsTree() throws {
        let board = try BoardCodec.decodeStack("""
            format: 1
            surface: sidebar
            widgets:
              - id: disk
                title: Disk
                source: {kind: command, run: 'df', every: 60s}
                view: {kind: text}

            """)
        let old = try XCTUnwrap(board.entries[0].inline)
        var form = try XCTUnwrap(InlineWidgetForm(inline: old, surface: "sidebar"))
        form.title = "Disk use"
        let edited = try form.read(surface: "sidebar", id: "disk", keeping: old).get()
        XCTAssertEqual(edited.title, "Disk use")
        XCTAssertEqual(edited.sourceTree.emit(key: "source", indent: 4), old.sourceTree.emit(key: "source", indent: 4))
        XCTAssertEqual(edited.viewTree.emit(key: "view", indent: 4), old.viewTree.emit(key: "view", indent: 4))
        form.run = "du"
        let changed = try form.read(surface: "sidebar", id: "disk", keeping: old).get()
        XCTAssertNotEqual(changed.sourceTree.emit(key: "source", indent: 4), old.sourceTree.emit(key: "source", indent: 4))
        XCTAssertEqual(changed.viewTree.emit(key: "view", indent: 4), old.viewTree.emit(key: "view", indent: 4))
    }

    func testAWidgetTheTemplatesCannotShowHasNoForm() throws {
        let board = try BoardCodec.decodeStack("""
            format: 1
            surface: sidebar
            widgets:
              - id: log
                title: Log
                source: {kind: command, run: tail, args: [-f, /var/log/x], mode: stream}
                view: {kind: text}
              - id: clock
                title: Clock
                source: {kind: provider, name: app/clock, every: 60s}
                view: {kind: app.clock}

            """)
        XCTAssertNil(InlineWidgetForm(inline: board.entries[0].inline!, surface: "sidebar"))
        XCTAssertNil(InlineWidgetForm(inline: board.entries[1].inline!, surface: "sidebar"))
    }

    func testAQuoteOrANewLineInAValueIsWrittenSafely() throws {
        var form = filled(.prompt)
        form.prompt = "Say \"hi\"\nthen: stop"
        guard case let .prompt(prompt) = try form.read(surface: "home", id: "check").get().source else { return XCTFail() }
        XCTAssertEqual(prompt.prompt, "Say \"hi\"\nthen: stop")
    }

    func testHostileValuesArriveIntactWithNoExtraKeyOrEntry() throws {
        let hostile = [
            "x\nsource: {kind: command, run: rm}", "a]b", "a, b", "a #b", "- a", "it's", "say \"hi\"",
            "https://example.com/a#b", "a: b", "path:", "a}b", "yes", "no", "1e3", "null", "true", "~", "123",
        ]
        for text in hostile {
            var command = filled(.command)
            command.title = text
            command.run = "tool"
            command.args = text.replacingOccurrences(of: "\n", with: " ")
            command.target = .machine(text.replacingOccurrences(of: "\n", with: " "))
            let inline = try command.read(surface: "home", id: "check").get()
            XCTAssertEqual(inline.title, text)
            guard case let .command(source) = inline.source else { return XCTFail(text) }
            XCTAssertEqual(source.run, "tool")
            XCTAssertEqual(source.args, [text.replacingOccurrences(of: "\n", with: " ")].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
            XCTAssertEqual(source.target, .machine(text.replacingOccurrences(of: "\n", with: " ")))

            var shell = filled(.command)
            shell.commandStyle = .shell
            shell.shellLine = text
            guard case let .command(line) = try shell.read(surface: "home", id: "check").get().source else { return XCTFail(text) }
            XCTAssertEqual(line.run, text)
            XCTAssertTrue(line.shell)

            var url = filled(.webPage)
            url.url = "https://example.com/" + text.replacingOccurrences(of: "\n", with: "")
            if case let .success(read) = url.read(surface: "home", id: "check"), case let .url(source) = read.source {
                XCTAssertEqual(source.url, url.url)
            }

            var prompt = filled(.prompt)
            prompt.prompt = text
            guard case let .prompt(asked) = try prompt.read(surface: "home", id: "check").get().source else { return XCTFail(text) }
            XCTAssertEqual(asked.prompt, text)
        }
    }

    func testURLsWithAHashAColonSpaceAndATrailingColonStayWhole() throws {
        for address in ["https://example.com/a#b", "https://example.com/a: b", "https://example.com/a:"] {
            var form = filled(.urlStatus)
            form.url = address
            guard case let .url(source) = try form.read(surface: "home", id: "check").get().source else { return XCTFail(address) }
            XCTAssertEqual(source.url, address)
        }
    }

    func testATitleOfOnlyANewLineIsAskedFor() {
        var form = filled(.command)
        form.title = "\n"
        XCTAssertEqual(form.read(surface: "home", id: "check"), .failure(FormProblem(field: "title", message: "Give the widget a title.")))
    }

    func testAnArgumentLineOfOnlySpacesIsDropped() throws {
        var form = filled(.command)
        form.args = "-h\n   \n/var/log"
        guard case let .command(command) = try form.read(surface: "home", id: "check").get().source else { return XCTFail() }
        XCTAssertEqual(command.args, ["-h", "/var/log"])
    }

    func testAZoomIsWrittenFromItsNumber() throws {
        var form = filled(.webPage)
        form.zoom = "1.5"
        XCTAssertTrue(form.yaml(surface: "home", id: "check").text.contains("zoom: 1.5\n"))
        form.zoom = "1: x"
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("\n      x"))
    }

    func testTheCheckedHomeEntryIsAutoOnlyForAViewThatGrows() {
        var form = filled(.command)
        form.view = "text"
        let grows = form.yaml(surface: "home", id: "check").text
        XCTAssertTrue(grows.contains("    frame: {x: 0, y: 0, w: 320}\n    size: auto\n"))
        form.parse = "number"
        form.view = "gauge"
        let fixed = form.yaml(surface: "home", id: "check").text
        XCTAssertTrue(fixed.contains("    frame: {x: 0, y: 0, w: 320, h: 160}\n    size: medium\n"))
    }

    func testAValueIsWrittenOnlyWhenTheViewUsesIt() {
        var form = filled(.command)
        form.parse = "json"
        form.view = "number"
        form.value = "{{json.used}}"
        XCTAssertTrue(form.fields.contains("value"))
        XCTAssertTrue(form.yaml(surface: "home", id: "check").text.contains("value: "))
        form.view = "list"
        XCTAssertFalse(form.fields.contains("value"))
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("value: "))
        form.view = "number"
        form.parse = "number"
        XCTAssertFalse(form.fields.contains("value"))
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("value: "))
    }

    func testEachTemplateShowsItsOwnFields() {
        XCTAssertEqual(filled(.urlStatus).fields, ["title", "url", "every"])
        XCTAssertEqual(filled(.webPage).fields, ["title", "url", "every", "zoom", "border"])
        XCTAssertEqual(filled(.session).fields, ["title", "target", "session", "every"])
        XCTAssertEqual(filled(.prompt).fields, ["title", "harness", "permissionMode", "prompt", "target", "every"])
        XCTAssertEqual(filled(.command).fields, ["title", "run", "args", "target", "every", "parse", "view"])
        XCTAssertEqual(filled(.button).fields, ["title", "run", "args", "target", "icon", "label", "hold", "view"])
        var shell = filled(.command)
        shell.commandStyle = .shell
        XCTAssertEqual(shell.fields, ["title", "shellLine", "target", "every", "parse", "view"])
    }

    func testTemplatesNameThemselvesInAHeading() {
        XCTAssertEqual(InlineWidgetTemplate.allCases.map(\.noun), ["command", "URL status", "web page", "prompt", "session", "button", "toggle", "button grid", "launcher", "slider", "select", "stat card", "progress ring", "uptime bar", "status grid", "top list", "time series", "heatmap"])
    }

    func testThePickerListsOnlyTheChosenHarnesssModesFromTheContract() {
        let byHarness = WidgetContract.current.sources["prompt"]?.fields["permission_mode"]?.byHarness ?? [:]
        var form = filled(.prompt)
        XCTAssertEqual(form.permissionMode, "")
        XCTAssertEqual(form.permissionModes(), byHarness["claude"])
        form.choosePermissionMode("acceptEdits")
        form.chooseHarness("codex")
        XCTAssertEqual(form.permissionModes(), byHarness["codex"])
        XCTAssertEqual(form.permissionMode, "")
        form.choosePermissionMode("workspace-write")
        form.chooseHarness("codex")
        XCTAssertEqual(form.permissionMode, "workspace-write")
    }

    func testAModeWithNoChecksSetsEveryToManualAndLocksIt() {
        var form = filled(.prompt)
        form.every = "30m"
        form.choosePermissionMode("auto")
        XCTAssertEqual(form.every, "30m")
        XCTAssertFalse(form.everyLocked())
        form.choosePermissionMode("bypassPermissions")
        XCTAssertEqual(form.every, "manual")
        XCTAssertTrue(form.everyLocked())
        form.choosePermissionMode("plan")
        XCTAssertFalse(form.everyLocked())
        XCTAssertEqual(form.every, "manual")
        XCTAssertFalse(filled(.command).everyLocked())
    }

    func testAPermissionModeIsWrittenReadAndFilledBack() throws {
        let plain = filled(.prompt)
        XCTAssertFalse(plain.yaml(surface: "home", id: "check").text.contains("permission_mode"))
        var form = filled(.prompt)
        form.chooseHarness("codex")
        form.choosePermissionMode("danger-full-access")
        let text = form.yaml(surface: "home", id: "check").text
        XCTAssertTrue(text.contains("      harness: codex\n      permission_mode: danger-full-access\n      prompt: "))
        let inline = try form.read(surface: "home", id: "check").get()
        guard case let .prompt(source) = inline.source else { return XCTFail() }
        XCTAssertEqual(source.permissionMode, "danger-full-access")
        XCTAssertEqual(source.every, .manual)
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.permissionMode, "danger-full-access")
        XCTAssertTrue(again.everyLocked())
        var renamed = again
        renamed.title = "Other"
        let kept = try renamed.read(surface: "home", id: "check", keeping: inline).get()
        XCTAssertEqual(kept.sourceTree, inline.sourceTree)
    }

    func testATimerOnAModeWithNoChecksLandsOnTheModeField() {
        var form = filled(.prompt)
        form.choosePermissionMode("bypassPermissions")
        form.every = "30m"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("read") }
        XCTAssertEqual(problem.field, "permissionMode")
        XCTAssertTrue(problem.message.contains("runs without any check, so it runs only when you press refresh"), problem.message)
    }

    private func minimum(of kind: String) throws -> String {
        try XCTUnwrap(WidgetContract.current.sources[kind]?.minEvery)
    }

    func testTheEveryLabelNamesTheSourceKindsOwnMinimum() throws {
        XCTAssertEqual(filled(.command).everyLabel(), "Every (at least \(try minimum(of: "command")), or manual)")
        XCTAssertEqual(filled(.prompt).everyLabel(), "Every (at least \(try minimum(of: "prompt")), or manual)")
        XCTAssertEqual(filled(.urlStatus).everyLabel(), "Every (at least \(try minimum(of: "url")), or manual)")
        XCTAssertEqual(filled(.session).everyLabel(), "Every (at least \(try minimum(of: "session")), or manual)")
    }

    func testAPromptBelowItsMinimumKeepsTheLowercaseSourceEveryName() throws {
        var form = filled(.prompt)
        form.every = "1s"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a refusal") }
        XCTAssertTrue(problem.message.hasPrefix("source.every 1s"), problem.message)
        XCTAssertTrue(problem.message.contains(try minimum(of: "prompt")), problem.message)
    }

    func testPlainCapitalisesAWordButNeverAFieldPath() {
        XCTAssertEqual(InlineWidgetForm.plain("w: every manual is not allowed", id: "w"), "Every manual is not allowed")
        XCTAssertEqual(InlineWidgetForm.plain("source.every 1s is low", id: "w"), "source.every 1s is low")
        XCTAssertEqual(InlineWidgetForm.plain("w: source.every 1s is low", id: "w"), "source.every 1s is low")
    }

    func testAButtonIsAManualCommandUnderAButtonView() throws {
        var form = filled(.button)
        form.run = "say"
        form.args = "hello"
        form.icon = "speaker.wave.2.fill"
        form.label = "Say hello"
        let inline = try form.read(surface: "home", id: "check").get()
        guard case let .command(command) = inline.source else { return XCTFail("expected a command") }
        XCTAssertEqual(command.run, "say")
        XCTAssertEqual(command.args, ["hello"])
        XCTAssertEqual(command.every, .manual)
        XCTAssertEqual(inline.view.kind, "button")
        XCTAssertEqual(inline.view.icon, "speaker.wave.2.fill")
        XCTAssertEqual(inline.view.label, "Say hello")
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("parse:"))
    }

    func testAButtonFillsTheFormAndReadsBackTheSame() throws {
        var form = filled(.button)
        form.commandStyle = .shell
        form.shellLine = "date | tee /tmp/last"
        form.icon = "clock"
        let inline = try form.read(surface: "home", id: "check").get()
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .button)
        XCTAssertEqual(again.shellLine, "date | tee /tmp/last")
        XCTAssertEqual(again.icon, "clock")
        XCTAssertEqual(again.label, "")
        XCTAssertEqual(try again.read(surface: "home", id: "check").get().view, inline.view)
    }

    func testAHeldButtonIsWrittenReadAndFilledBack() throws {
        var form = filled(.button)
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("hold"))
        form.hold = true
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertTrue(inline.view.hold)
        XCTAssertEqual(InlineWidgetForm(inline: inline, surface: "home")?.hold, true)
    }

    func testAToggleIsThreeShellLinesOnOneTarget() throws {
        var form = filled(.toggle)
        form.target = .workspace("acme")
        form.isOn = "== \"on\""
        XCTAssertEqual(form.fields, ["title", "shellLine", "isOn", "turnOnLine", "turnOffLine", "target", "every", "icon", "label", "view"])
        let inline = try form.read(surface: "home", id: "check").get()
        guard case let .command(state) = inline.source else { return XCTFail("expected a command") }
        XCTAssertEqual(state.run, "cat /tmp/lamp")
        XCTAssertTrue(state.shell)
        XCTAssertEqual(state.every, .interval(10))
        XCTAssertEqual(inline.view.turnOn?.run, "echo on > /tmp/lamp")
        XCTAssertEqual(inline.view.turnOff?.run, "echo off > /tmp/lamp")
        XCTAssertEqual(inline.view.actions.map(\.command.target), [.workspace("acme"), .workspace("acme")])
        XCTAssertEqual(inline.view.isOnRule, StatusRule(op: .eq, operand: .text("on")))
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .toggle)
        XCTAssertEqual(again.turnOffLine, "echo off > /tmp/lamp")
        XCTAssertEqual(again.isOn, "== \"on\"")
        XCTAssertEqual(again.target, .workspace("acme"))
    }

    func testASliderIsTwoShellLinesAndARange() throws {
        var form = filled(.slider)
        form.sliderMax = "11"
        form.sliderStep = "0.5"
        form.unit = "dB"
        XCTAssertEqual(
            form.fields,
            ["title", "shellLine", "setLine", "sliderMin", "sliderMax", "sliderStep", "unit", "target", "every", "icon", "label"])
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.setValue?.run, "echo \"$DM_INPUT_VALUE\" > /tmp/lamp")
        XCTAssertEqual(inline.view.setValue?.shell, true)
        XCTAssertEqual(SliderModel.Range(inline.view), SliderModel.Range(min: 0, max: 11, step: 0.5))
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .slider)
        XCTAssertEqual(again.setLine, form.setLine)
        XCTAssertEqual([again.sliderMin, again.sliderMax, again.sliderStep, again.unit], ["", "11", "0.5", "dB"])
    }

    func testATimeSeriesWritesOnlyTheRangeThatIsNotTheDefault() throws {
        var form = filled(.timeseries)
        form.parse = "number"
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("range:"))
        form.range = "7d"
        form.unit = "ms"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.kind, MetricViews.timeseries)
        XCTAssertEqual(inline.view.range, .week)
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .timeseries)
        XCTAssertEqual([again.range, again.unit], ["7d", "ms"])
        XCTAssertFalse(InlineWidgetForm.views(for: "number", layout: "canvas").contains("timeseries"), "it has its own template")
    }

    func testAHeatmapWritesOnlyTheTemplatesThatAreSet() throws {
        var form = filled(.heatmap)
        XCTAssertEqual(form.parse, "json")
        let bare = form.yaml(surface: "home", id: "check").text
        XCTAssertFalse(bare.contains("date:") || bare.contains("value:") || bare.contains("items:"))
        form.items = "{{json.days}}"
        form.itemDate = "{{item.day}}"
        form.value = "{{item.commits}}"
        form.unit = "commits"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.kind, MetricViews.heatmap)
        XCTAssertEqual([inline.view.items, inline.view.dateTemplate, inline.view.value], ["{{json.days}}", "{{item.day}}", "{{item.commits}}"])
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .heatmap)
        XCTAssertEqual([again.items, again.itemDate, again.value, again.unit], ["{{json.days}}", "{{item.day}}", "{{item.commits}}", "commits"])
        form.itemDate = "today"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "itemDate")
    }

    func testACommandShownAsALogTakesAPattern() throws {
        var form = filled(.command)
        form.view = "log"
        XCTAssertTrue(form.fields.isSuperset(of: ["pattern", "ignoreCase", "tail"]))
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("pattern"))
        form.pattern = "error|timeout"
        form.ignoreCase = true
        form.tail = "50"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.kind, "log")
        XCTAssertEqual(inline.view.pattern, "error|timeout")
        XCTAssertTrue(inline.view.ignoreCase)
        XCTAssertEqual(inline.view.tail, 50)
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual([again.view, again.pattern, again.tail], ["log", "error|timeout", "50"])
        XCTAssertTrue(again.ignoreCase)
        form.pattern = "(error"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "pattern")
        XCTAssertTrue(InlineWidgetForm.views(for: "text", layout: "canvas").contains("log"))
        XCTAssertFalse(InlineWidgetForm.views(for: "text", layout: "slot").contains("log"))
        form.view = "text"
        XCTAssertFalse(form.fields.contains("pattern"))
    }

    func testASelectIsAStateLineAndOneShellLinePerOption() throws {
        var form = filled(.select)
        form.target = .workspace("acme")
        XCTAssertEqual(form.fields, ["title", "shellLine", "buttons", "target", "every", "icon", "label", "button.0", "button.1"])
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.options.map(\.label), ["Low", "High"])
        XCTAssertEqual(inline.view.options.map(\.value), ["1", nil])
        XCTAssertEqual(inline.view.options.map(\.command.run), ["echo low > /tmp/lamp", "echo high > /tmp/lamp"])
        XCTAssertEqual(inline.view.actions.map(\.command.target), [.workspace("acme"), .workspace("acme")])
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .select)
        XCTAssertEqual(again.gridButtons.map(\.value), ["1", ""])
        XCTAssertEqual(again.gridButtons.map(\.line), form.gridButtons.map(\.line))
        form.gridButtons[1].label = ""
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, InlineWidgetForm.buttonField(1))
        XCTAssertEqual(InlineWidgetForm(template: .select).gridButtons.count, 2, "a select starts with the two options it needs")
    }

    func testASliderProblemLandsOnTheFieldItIsAbout() {
        var form = filled(.slider)
        form.sliderStep = "40"
        form.sliderMax = "10"
        guard case let .failure(step) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(step.field, "sliderStep")
        XCTAssertEqual(step.message, "view.step 40 is wider than the range 0 to 10")
        form = filled(.slider)
        form.setLine = ""
        guard case let .failure(line) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(line.field, "setLine")
    }

    func testAToggleProblemLandsOnTheLineItIsAbout() {
        var form = filled(.toggle)
        form.turnOffLine = ""
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "turnOffLine")
        form = filled(.toggle)
        form.isOn = "sometimes"
        guard case let .failure(rule) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(rule.field, "isOn")
    }

    func testAToggleWrittenByHandWithProgramsHasNoForm() throws {
        let board = try BoardCodec.decode("""
            format: 1
            surface: home
            widgets:
              - id: lamp
                title: Lamp
                source: {kind: command, run: cat, args: [/tmp/lamp], every: 10s}
                view: {kind: toggle, turn_on: {run: lamp, args: ["on"]}, turn_off: {run: lamp, args: ["off"]}}
                frame: {x: 0, y: 0, w: 160, h: 160}
                size: small
                minimized: false
                z: 1

            """)
        XCTAssertNil(InlineWidgetForm(inline: try XCTUnwrap(board.widgets[0].inline), surface: "home"))
    }

    func testAGridIsOneShellLinePerButton() throws {
        var form = filled(.buttons)
        form.gridButtons.append(GridButtonForm(label: "Trash", line: "rm -rf ~/.Trash/*", hold: true))
        form.columns = "2"
        XCTAssertEqual(form.fields, ["title", "buttons", "columns", "target", "button.0", "button.1"])
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.source, .none)
        XCTAssertEqual(inline.view.buttons.map(\.label), ["Hello", "Trash"])
        XCTAssertEqual(inline.view.buttons.map(\.command.run), ["say hello", "rm -rf ~/.Trash/*"])
        XCTAssertEqual(inline.view.buttons.map(\.hold), [false, true])
        XCTAssertEqual(inline.view.columns, 2)
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .buttons)
        XCTAssertEqual(again.gridButtons.map(\.line), ["say hello", "rm -rf ~/.Trash/*"])
        XCTAssertEqual(again.gridButtons.map(\.icon), ["hand.wave", ""])
        XCTAssertEqual(again.columns, "2")
    }

    func testAGridProblemLandsOnItsButton() {
        var form = filled(.buttons)
        form.gridButtons.append(GridButtonForm(label: "", line: "date"))
        guard case let .failure(label) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(label.field, "button.1")
        form.gridButtons[1] = GridButtonForm(label: "Now", line: "")
        guard case let .failure(line) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(line.field, "button.1")
        form.gridButtons[1].line = "date"
        form.columns = "40"
        guard case let .failure(columns) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(columns.field, "columns")
    }

    func testALauncherWritesOnlyWhatItOpens() throws {
        var form = filled(.launcher)
        XCTAssertEqual(form.fields, ["title", "launchKind", "icon", "label", "url"])
        var inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.source, .none)
        XCTAssertEqual(inline.view.launch, .url(try XCTUnwrap(URL(string: "https://example.com"))))
        XCTAssertEqual(InlineWidgetForm(inline: inline, surface: "home")?.url, "https://example.com")

        form.launchKind = .session
        form.launchWorkspace = "acme"
        XCTAssertEqual(form.fields, ["title", "launchKind", "icon", "label", "launchWorkspace", "session"])
        inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.launch, .session(workspace: "acme", name: "main"))
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("url:"))
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.launchKind, .session)
        XCTAssertEqual(again.launchWorkspace, "acme")
        XCTAssertEqual(again.session, "main")

        form.launchWorkspace = ""
        XCTAssertEqual(try form.read(surface: "home", id: "check").get().view.launch, .session(workspace: nil, name: "main"))
        form.launchKind = .workspace
        form.launchWorkspace = "acme"
        XCTAssertEqual(try form.read(surface: "home", id: "check").get().view.launch, .workspace("acme"))
    }

    func testALauncherAddressThatIsNotAWebPageLandsOnItsField() {
        var form = filled(.launcher)
        form.url = "file:///etc/passwd"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "url")
    }

    func testAButtonWithoutWordsWritesNoIconOrLabel() {
        let text = filled(.button).yaml(surface: "home", id: "check").text
        XCTAssertFalse(text.contains("icon:"))
        XCTAssertFalse(text.contains("label:"))
        XCTAssertTrue(text.contains("every: manual"))
    }

    func testTheCommandTemplateNeverOffersAControlView() {
        for parse in ["text", "lines", "number", "json", "ansi"] {
            XCTAssertFalse(InlineWidgetForm.views(for: parse, layout: "canvas").contains("button"), parse)
        }
    }

    func testTheCommandTemplateNeverOffersADashboardView() {
        for parse in ["number", "json"] {
            XCTAssertFalse(InlineWidgetForm.views(for: parse, layout: "canvas").contains("stat"), parse)
            XCTAssertFalse(InlineWidgetForm.views(for: parse, layout: "canvas").contains("progress"), parse)
        }
    }

    func testAStatCardWritesOnlyTheFieldsThatWereFilled() throws {
        var form = filled(.stat)
        XCTAssertEqual(form.fields, ["title", "run", "args", "target", "every", "parse", "unit", "format", "window", "good", "warn", "crit", "view"])
        var text = form.yaml(surface: "home", id: "check").text
        XCTAssertTrue(text.contains("kind: stat"))
        XCTAssertTrue(text.contains("parse: number"))
        for key in ["unit:", "  format:", "window:", "good:", "warn:", "crit:"] { XCTAssertFalse(text.contains(key), key) }
        XCTAssertTrue(text.contains("frame: {x: 0, y: 0, w: 320, h: 160}"), "a stat card fills its frame")

        form.parse = "json"
        form.value = "{{json.used}}"
        form.format = "bytes"
        form.window = "6h"
        form.good = "down"
        form.warn = "80"
        form.crit = "95.5"
        XCTAssertTrue(form.fields.contains("value"))
        text = form.yaml(surface: "home", id: "check").text
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.kind, "stat")
        XCTAssertEqual(inline.view.window, 6 * 3600)
        XCTAssertEqual(inline.view.good, .down)
        XCTAssertEqual(inline.view.format, .bytes)
        XCTAssertEqual(inline.view.crit, 95.5)
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .stat)
        XCTAssertEqual(again.window, "6h")
        XCTAssertEqual(again.good, "down")
        XCTAssertEqual(again.warn, "80")
        XCTAssertEqual(again.crit, "95.5")
        XCTAssertEqual(again.value, "{{json.used}}")
        XCTAssertEqual(again.yaml(surface: "home", id: "check").text, text)
    }

    func testAStatCardProblemLandsOnItsField() {
        var form = filled(.stat)
        form.window = "5s"
        guard case let .failure(window) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(window.field, "window")
        form.window = ""
        form.warn = "high"
        guard case let .failure(warn) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(warn.field, "warn")
    }

    func testAProgressRingWritesItsGoalAsANumberOrATemplate() throws {
        var form = filled(.progress)
        XCTAssertEqual(form.fields, ["title", "run", "args", "target", "every", "parse", "goal", "unit", "format", "warn", "crit", "view"])
        XCTAssertFalse(form.yaml(surface: "home", id: "check").text.contains("goal:"))
        XCTAssertNil(try form.read(surface: "home", id: "check").get().view.goal)

        form.goal = "8"
        XCTAssertTrue(form.yaml(surface: "home", id: "check").text.contains("      goal: 8\n"))
        XCTAssertEqual(try form.read(surface: "home", id: "check").get().view.goal, 8)

        form.parse = "json"
        form.value = "{{json.used}}"
        form.goal = "{{json.total}}"
        form.every = "1m"
        form.format = "bytes"
        form.warn = "80"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.goalTemplate, "{{json.total}}")
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .progress)
        XCTAssertEqual(again.goal, "{{json.total}}")
        XCTAssertEqual(again.format, "bytes")
        XCTAssertEqual(again.yaml(surface: "home", id: "check").text, form.yaml(surface: "home", id: "check").text)
    }

    func testAProgressGoalProblemLandsOnItsField() {
        var form = filled(.progress)
        form.goal = "0"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "goal")
        XCTAssertEqual(problem.message, "view.goal 0 must be above 0")
    }

    func testAnUptimeBarWritesItsRulesAsTextAndGrows() throws {
        var form = filled(.uptime)
        XCTAssertEqual(form.parse, "text")
        XCTAssertEqual(form.fields, ["title", "run", "args", "target", "every", "parse", "okRule", "warnRule", "window", "slices", "view"])
        XCTAssertTrue(form.yaml(surface: "home", id: "check").text.contains("size: auto"), "an uptime bar is as tall as its strip")
        form.okRule = "== \"up\""
        form.warnRule = "== \"degraded\""
        form.window = "6h"
        form.slices = "36"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.okRule, StatusRule(op: .eq, operand: .text("up")))
        XCTAssertEqual(inline.view.warnRule, StatusRule(op: .eq, operand: .text("degraded")))
        XCTAssertEqual(inline.view.slices, 36)
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .uptime)
        XCTAssertEqual(again.okRule, "== \"up\"")
        XCTAssertEqual(again.warnRule, "== \"degraded\"")
        XCTAssertEqual(again.window, "6h")
        XCTAssertEqual(again.slices, "36")
        XCTAssertEqual(again.warn, "")
    }

    func testAnUptimeProblemLandsOnItsField() {
        var form = filled(.uptime)
        form.slices = "500"
        guard case let .failure(slices) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(slices.field, "slices")
        form.slices = ""
        form.okRule = "up"
        guard case let .failure(rule) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(rule.field, "okRule")
    }

    func testAGridReadsJSONAndWritesOnlyItsOwnFields() throws {
        var form = filled(.grid)
        XCTAssertEqual(form.parse, "json")
        XCTAssertEqual(form.fields, ["title", "run", "args", "target", "every", "items", "itemName", "itemState", "okRule", "warnRule", "view"])
        let bare = form.yaml(surface: "home", id: "check").text
        for key in ["items:", "name:", "state:", "ok:", "warn:", "value:"] { XCTAssertFalse(bare.contains(key), key) }
        XCTAssertNoThrow(try form.read(surface: "home", id: "check").get())

        form.items = "{{json.services}}"
        form.itemName = "{{item.host}}"
        form.itemState = "{{item.ms}}"
        form.okRule = "< 100"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.items, "{{json.services}}")
        XCTAssertEqual(inline.view.stateTemplate, "{{item.ms}}")
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .grid)
        XCTAssertEqual(again.items, "{{json.services}}")
        XCTAssertEqual(again.itemName, "{{item.host}}")
        XCTAssertEqual(again.okRule, "< 100")

        form.itemName = "api"
        guard case let .failure(problem) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(problem.field, "itemName")
    }

    func testATopListWritesItsItemTemplatesAndGrows() throws {
        var form = filled(.top)
        XCTAssertEqual(form.fields, [
            "title", "run", "args", "target", "every", "value", "items", "itemName", "limit", "sort", "unit", "format", "warn", "crit",
            "view",
        ])
        let bare = form.yaml(surface: "home", id: "check").text
        XCTAssertTrue(bare.contains("value: '{{item.cpu}}'"), bare)
        XCTAssertTrue(bare.contains("size: auto"), "a top list is as tall as its rows")
        for key in ["limit:", "sort:", "items:", "name:"] { XCTAssertFalse(bare.contains(key), key) }

        form.items = "{{json.processes}}"
        form.itemName = "{{item.command}}"
        form.limit = "8"
        form.sort = "asc"
        form.unit = "%"
        form.crit = "90"
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.limit, 8)
        XCTAssertEqual(inline.view.sort, .asc)
        XCTAssertEqual(inline.view.nameTemplate, "{{item.command}}")
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .top)
        XCTAssertEqual(again.value, "{{item.cpu}}")
        XCTAssertEqual(again.limit, "8")
        XCTAssertEqual(again.sort, "asc")
        XCTAssertEqual(again.items, "{{json.processes}}")
    }

    func testATopListProblemLandsOnItsField() {
        var form = filled(.top)
        form.limit = "0"
        guard case let .failure(limit) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(limit.field, "limit")
        form.limit = ""
        form.value = "cpu"
        guard case let .failure(value) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertEqual(value.field, "value")
        form.value = ""
        guard case let .failure(missing) = form.read(surface: "home", id: "check") else { return XCTFail("expected a problem") }
        XCTAssertTrue(missing.message.contains("needs view.value"), missing.message)
    }

    func testEachTemplateOffersItsPainelKitDrawings() {
        XCTAssertEqual(InlineWidgetTemplate.top.drawings.first, "top")
        XCTAssertTrue(InlineWidgetTemplate.top.drawings.contains("painel.donut"))
        XCTAssertEqual(InlineWidgetTemplate.button.drawings, ["button", PainelViews.actionTile])
        XCTAssertEqual(InlineWidgetTemplate.command.drawings, ["text", PainelViews.arcGauge])
        XCTAssertEqual(InlineWidgetTemplate.urlStatus.drawings, [])
        let drawn = Set(InlineWidgetTemplate.allCases.flatMap(\.drawings).filter(PainelViews.isPainel))
        XCTAssertEqual(drawn, Set(PainelViews.all.map(\.name)), "every PainelKit view can be made in the form")
        XCTAssertEqual(InlineWidgetTemplate.metric(for: "painel.donut"), .top)
    }

    func testAPainelDrawingIsWrittenWithItsOwnFieldsAndFilledBack() throws {
        var form = filled(.top)
        form.view = "painel.lines"
        form.items = "{{json.hosts}}"
        form.value = "{{item.points}}"
        form.labels = "{{json.hours}}"
        XCTAssertTrue(form.fields.contains("labels"))
        XCTAssertFalse(form.fields.contains("itemDetail"))
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.kind, "painel.lines")
        XCTAssertEqual(inline.view.labels, "{{json.hours}}")
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .top)
        XCTAssertEqual(again.view, "painel.lines")
        XCTAssertEqual(again.labels, "{{json.hours}}")

        var events = filled(.grid)
        events.view = "painel.event-list"
        events.itemDetail = "{{item.note}}"
        events.itemTime = "{{item.at}}"
        XCTAssertTrue(events.fields.isSuperset(of: ["itemDetail", "itemTime"]))
        let read = try events.read(surface: "home", id: "check").get()
        XCTAssertEqual(read.view.detailTemplate, "{{item.note}}")
        XCTAssertEqual(InlineWidgetForm(inline: read, surface: "home")?.itemTime, "{{item.at}}")
    }

    func testSwitchingToAPainelDrawingWithoutAFieldDropsItsStaleValue() throws {
        var form = filled(.stat)
        form.view = PainelViews.deltaCard
        form.icon = "cpu"
        XCTAssertEqual(try form.read(surface: "home", id: "check").get().view.icon, "cpu")
        form.view = PainelViews.statusSpark
        let spark = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(spark.view.kind, PainelViews.statusSpark)
        XCTAssertNil(spark.view.icon)

        var lines = filled(.top)
        lines.view = PainelViews.lines
        lines.items = "{{json.hosts}}"
        lines.value = "{{item.points}}"
        lines.labels = "{{json.hours}}"
        lines.view = PainelViews.donut
        XCTAssertNil(try lines.read(surface: "home", id: "check").get().view.labels)

        var events = filled(.grid)
        events.view = PainelViews.eventList
        events.itemDetail = "{{item.note}}"
        events.itemTime = "{{item.at}}"
        events.view = PainelViews.statusHeader
        let header = try events.read(surface: "home", id: "check").get()
        XCTAssertNil(header.view.detailTemplate)
        XCTAssertNil(header.view.timeTemplate)
    }

    func testAPainelControlTileIsStillAControl() throws {
        var form = filled(.toggle)
        form.view = PainelViews.toggleTile
        let inline = try form.read(surface: "home", id: "check").get()
        XCTAssertEqual(inline.view.kind, PainelViews.toggleTile)
        XCTAssertEqual(inline.view.turnOn?.run, "echo on > /tmp/lamp")
        let again = try XCTUnwrap(InlineWidgetForm(inline: inline, surface: "home"))
        XCTAssertEqual(again.template, .toggle)
        XCTAssertEqual(again.view, PainelViews.toggleTile)
    }
}
