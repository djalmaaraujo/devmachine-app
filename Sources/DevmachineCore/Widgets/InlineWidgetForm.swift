import Foundation

/// The kinds of widget the app can make by itself.
public enum InlineWidgetTemplate: String, CaseIterable, Sendable, Identifiable {
    case command
    case urlStatus = "url-status"
    case webPage = "web-page"
    case prompt
    case session
    case button
    case toggle
    case buttons
    case launcher
    case slider
    case select
    case stat
    case progress
    case uptime
    case grid
    case top
    case timeseries
    case heatmap

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .command: return "Command"
        case .urlStatus: return "URL status"
        case .webPage: return "Web page"
        case .prompt: return "Prompt"
        case .session: return "Session"
        case .button: return "Button"
        case .toggle: return "Toggle"
        case .buttons: return "Button grid"
        case .launcher: return "Launcher"
        case .slider: return "Slider"
        case .select: return "Select"
        case .stat: return "Stat card"
        case .progress: return "Progress ring"
        case .uptime: return "Uptime bar"
        case .grid: return "Status grid"
        case .top: return "Top list"
        case .timeseries: return "Time series"
        case .heatmap: return "Heatmap"
        }
    }

    public var summary: String {
        switch self {
        case .command: return "Run a command here or on a machine and show its output."
        case .urlStatus: return "Check that an address answers."
        case .webPage: return "Show a web page."
        case .prompt: return "Ask a coding agent and show the answer."
        case .session: return "Show the screen of a session."
        case .button: return "Run a command when you press a tile."
        case .toggle: return "Show on or off, and switch it when you press the tile."
        case .buttons: return "Several buttons in one widget, each with its own command."
        case .launcher: return "Open a web page, a session or a workspace with one press."
        case .slider: return "Set a number through a command by moving a handle."
        case .select: return "Pick one of several options, each with its own command."
        case .stat: return "One big number, how it moved, and its past under it."
        case .progress: return "A value against a goal, as a ring with the percent inside."
        case .uptime: return "How often a check was up, as a strip of slices over a day."
        case .grid: return "One coloured cell per item of a list, with how many are up."
        case .top: return "The largest items of a list, each with a bar and its number."
        case .timeseries: return "One value's history as a chart, over the last hour, day or week."
        case .heatmap: return "Activity by day from a list of dates, darker the more happened."
        }
    }

    /// How a heading names it: "New URL status widget".
    public var noun: String {
        switch self {
        case .command: return "command"
        case .urlStatus: return "URL status"
        case .webPage: return "web page"
        case .prompt: return "prompt"
        case .session: return "session"
        case .button: return "button"
        case .toggle: return "toggle"
        case .buttons: return "button grid"
        case .launcher: return "launcher"
        case .slider: return "slider"
        case .select: return "select"
        case .stat: return "stat card"
        case .progress: return "progress ring"
        case .uptime: return "uptime bar"
        case .grid: return "status grid"
        case .top: return "top list"
        case .timeseries: return "time series"
        case .heatmap: return "heatmap"
        }
    }

    public var preset: String {
        switch self {
        case .webPage, .session, .timeseries: return "large"
        case .button, .toggle, .launcher, .progress: return "small"
        case .command, .urlStatus, .prompt, .buttons, .slider, .select, .stat, .uptime, .grid, .top: return "medium"
        case .heatmap: return "wide"
        }
    }

    /// A tile to press, not an output to read.
    public var isControl: Bool {
        switch self {
        case .button, .toggle, .buttons, .launcher, .slider, .select: return true
        case .command, .urlStatus, .webPage, .prompt, .session, .stat, .progress, .uptime, .grid, .top, .timeseries,
             .heatmap:
            return false
        }
    }

    /// A dashboard view over a command: the Command form's source, with the
    /// view's own fields instead of a "Shown as" choice.
    public var metricView: String? {
        switch self {
        case .stat: return MetricViews.stat
        case .progress: return MetricViews.progress
        case .uptime: return MetricViews.uptime
        case .grid: return MetricViews.grid
        case .top: return MetricViews.top
        case .timeseries: return MetricViews.timeseries
        case .heatmap: return MetricViews.heatmap
        default: return nil
        }
    }

    /// What the template's command may print, the first being its default.
    public var metricParses: [String] {
        switch self {
        case .stat, .progress, .timeseries: return ["number", "json"]
        case .uptime: return ["text", "number", "json"]
        case .grid, .top, .heatmap: return ["json"]
        default: return []
        }
    }

    public static func metric(for view: String) -> InlineWidgetTemplate? {
        let family = PainelViews.family(of: view)
        return allCases.first { $0.metricView == family }
    }

    /// The view this template writes unless the form picks a PainelKit
    /// drawing of the same data.
    public var baseView: String? {
        switch self {
        case .button: return ControlViews.button
        case .toggle: return ControlViews.toggle
        default: return metricView
        }
    }

    /// The views the form offers to draw this template's data with: its own
    /// first, then the PainelKit views of the same family.
    public var drawings: [String] {
        // A command's output picks its view from every view; the arc gauge
        // is the PainelKit one with no template of its own.
        if self == .command { return ["text", PainelViews.arcGauge] }
        guard let base = baseView else { return [] }
        return [base] + PainelViews.kinds(in: base).map(\.name)
    }

    /// The menu bar draws one line, so only what can end in one is offered.
    public static func offered(on layout: String) -> [InlineWidgetTemplate] {
        layout == "slot" ? [.command, .urlStatus] : allCases
    }
}

/// What a launcher opens, as the form's picker names it.
public enum LaunchKind: String, Sendable, CaseIterable {
    case url, session, workspace
}

/// One button of a grid as the form holds it: its command is a shell line.
public struct GridButtonForm: Equatable, Sendable, Identifiable {
    public let id: UUID
    public var label: String
    public var icon: String
    public var line: String
    public var hold: Bool
    /// For an option of a select: what the state reads while it is the
    /// current one; empty compares the label.
    public var value: String

    public init(
        id: UUID = UUID(), label: String = "", icon: String = "", line: String = "", hold: Bool = false, value: String = ""
    ) {
        self.value = value
        self.id = id
        self.label = label
        self.icon = icon
        self.line = line
        self.hold = hold
    }
}

public enum CommandStyle: String, Sendable {
    case program, shell
}

/// A problem the owner can fix, on its form field when the reader named one.
public struct FormProblem: Error, Equatable, Sendable {
    public let field: String?
    public let message: String

    public init(field: String?, message: String) {
        self.field = field
        self.message = message
    }
}

/// The new-widget and edit form. It never builds a widget by itself: it
/// writes a one-entry board and lets `BoardCodec` and the resolver read it,
/// so what the app saves is what the CLI and the board reader accept.
public struct InlineWidgetForm: Equatable, Sendable {
    public var template: InlineWidgetTemplate
    public var title = ""
    public var commandStyle = CommandStyle.program
    public var run = ""
    public var args = ""
    public var shellLine = ""
    public var target = WidgetTarget.local
    public var every = "60s"
    public var parse = "text"
    public var view = "text"
    public var value = ""
    public var url = ""
    public var zoom = "1"
    public var border = true
    public var harness = "claude"
    public var permissionMode = ""
    public var prompt = ""
    public var session = ""
    public var icon = ""
    public var label = ""
    public var hold = false
    /// A toggle's three commands are shell lines: `shellLine` reads the
    /// state, and these switch it.
    public var isOn = ""
    public var turnOnLine = ""
    public var turnOffLine = ""
    /// A slider's set command is a shell line that reads `$DM_INPUT_VALUE`,
    /// and its range is text until the reader takes it.
    public var setLine = ""
    public var sliderMin = ""
    public var sliderMax = ""
    public var sliderStep = ""
    public var gridButtons = [GridButtonForm()]
    /// A launcher opens `url`, or `session` in `launchWorkspace` (empty: on
    /// this Mac), or `launchWorkspace` itself.
    public var launchKind = LaunchKind.url
    public var launchWorkspace = ""
    public var columns = ""
    public static let mostGridButtons = 12
    /// A dashboard view's own fields, as text; an empty one is not written.
    public var unit = ""
    public var format = "plain"
    public var window = ""
    public var good = GoodDirection.up.rawValue
    public var warn = ""
    public var crit = ""
    public var goal = ""
    public var okRule = ""
    public var warnRule = ""
    public var slices = ""
    /// A grid's or a top list's array (empty: the answer itself) and the
    /// templates that read one item.
    public var items = ""
    public var itemName = ""
    public var itemState = ""
    public var itemDate = ""
    public var limit = ""
    public var sort = TopSort.desc.rawValue
    public var range = TimeSeriesRange.hour.rawValue
    /// A PainelKit view's own fields: a series view's x labels, an event
    /// line's detail and time.
    public var labels = ""
    public var itemDetail = ""
    public var itemTime = ""
    /// A log view's pattern, when the Command template is shown as a log.
    public var pattern = ""
    public var ignoreCase = false
    public var tail = ""

    public init(template: InlineWidgetTemplate) {
        self.template = template
        switch template {
        case .command: break
        case .urlStatus:
            parse = "status"
            view = "status"
        case .webPage:
            every = "manual"
            view = "web"
        case .prompt:
            every = "manual"
            view = "markdown"
        case .session:
            every = "5s"
            view = "terminal"
        case .button:
            every = "manual"
            view = ControlViews.button
        case .toggle:
            every = "10s"
            view = ControlViews.toggle
            commandStyle = .shell
        case .slider:
            every = "10s"
            view = ControlViews.slider
            commandStyle = .shell
        case .select:
            every = "10s"
            view = ControlViews.select
            commandStyle = .shell
            gridButtons = [GridButtonForm(), GridButtonForm()]
        case .buttons:
            every = "manual"
            view = ControlViews.buttons
        case .launcher:
            every = "manual"
            view = ControlViews.launcher
        case .stat, .timeseries:
            every = "30s"
        case .heatmap:
            every = "10m"
        case .progress, .uptime, .grid, .top:
            break
        }
        if let metric = template.metricView {
            view = metric
            parse = template.metricParses.first ?? parse
        }
    }

    /// Nil when the templates cannot show this widget as it is; the editor
    /// then offers the title only and keeps the rest as written.
    public init?(inline: InlineWidget, surface: String, contract: WidgetContract = .current) {
        var form: InlineWidgetForm
        switch inline.source {
        case let .command(command):
            guard command.script == nil, command.mode == .poll else { return nil }
            switch PainelViews.family(of: inline.view.kind) {
            case ControlViews.button:
                form = InlineWidgetForm(template: .button)
            case ControlViews.toggle:
                guard command.shell, let on = inline.view.turnOn, let off = inline.view.turnOff, on.shell, off.shell
                else { return nil }
                form = InlineWidgetForm(template: .toggle)
                form.turnOnLine = on.run ?? ""
                form.turnOffLine = off.run ?? ""
                form.isOn = inline.viewTree.value["is_on"]?.text ?? ""
            case ControlViews.select:
                guard command.shell, inline.view.options.allSatisfy({ $0.command.shell && $0.command.target == command.target })
                else { return nil }
                form = InlineWidgetForm(template: .select)
                form.gridButtons = inline.view.options.map {
                    GridButtonForm(label: $0.label ?? "", line: $0.command.run ?? "", value: $0.value ?? "")
                }
            case ControlViews.slider:
                guard command.shell, let set = inline.view.setValue, set.shell, set.target == command.target else { return nil }
                form = InlineWidgetForm(template: .slider)
                form.setLine = set.run ?? ""
                form.sliderMin = inline.viewTree.value["min"]?.text ?? ""
                form.sliderMax = inline.viewTree.value["max"]?.text ?? ""
                form.sliderStep = inline.viewTree.value["step"]?.text ?? ""
                form.unit = inline.viewTree.value["unit"]?.text ?? ""
            default:
                form = InlineWidgetForm(template: InlineWidgetTemplate.metric(for: inline.view.kind) ?? .command)
                form.readMetricFields(inline.viewTree.value)
                if inline.view.kind == LogFilter.viewKind {
                    form.pattern = inline.view.pattern ?? ""
                    form.ignoreCase = inline.view.ignoreCase
                    form.tail = inline.viewTree.value["tail"]?.text ?? ""
                }
            }
            if command.shell {
                form.commandStyle = .shell
                form.shellLine = command.run ?? ""
            } else {
                form.run = command.run ?? ""
                form.args = command.args.joined(separator: "\n")
            }
            form.target = command.target
            form.parse = command.parse.rawValue
        case .none where inline.view.kind == ControlViews.launcher:
            form = InlineWidgetForm(template: .launcher)
            switch inline.view.launch {
            case let .url(url)?:
                form.launchKind = .url
                form.url = url.absoluteString
            case let .session(workspace, name)?:
                form.launchKind = .session
                form.launchWorkspace = workspace ?? ""
                form.session = name
            case let .workspace(name)?:
                form.launchKind = .workspace
                form.launchWorkspace = name
            case nil:
                return nil
            }
        case .none:
            guard inline.view.kind == ControlViews.buttons, inline.view.buttons.allSatisfy(\.command.shell) else { return nil }
            form = InlineWidgetForm(template: .buttons)
            form.gridButtons = inline.view.buttons.map {
                GridButtonForm(label: $0.label ?? "", icon: $0.icon ?? "", line: $0.command.run ?? "", hold: $0.hold)
            }
            form.target = inline.view.buttons.first?.command.target ?? .local
            form.columns = inline.view.columns.map(String.init) ?? ""
        case let .url(url):
            form = InlineWidgetForm(template: inline.view.kind == "web" ? .webPage : .urlStatus)
            form.url = url.url
            form.zoom = inline.viewTree.value["zoom"]?.text ?? "1"
            form.border = inline.viewTree.value["border"]?.bool ?? true
        case let .prompt(prompt):
            form = InlineWidgetForm(template: .prompt)
            form.harness = prompt.harness.rawValue
            form.permissionMode = prompt.permissionMode ?? ""
            form.prompt = prompt.prompt
            form.target = prompt.target
        case let .session(session):
            form = InlineWidgetForm(template: .session)
            form.target = session.target
            form.session = session.session
        default:
            return nil
        }
        guard let every = Self.text(of: inline.source.every) else { return nil }
        form.title = inline.title
        form.every = every
        form.view = inline.view.kind
        form.value = inline.view.value ?? ""
        form.icon = inline.view.icon ?? ""
        form.label = inline.view.label ?? ""
        form.hold = inline.view.hold
        guard let again = try? form.read(surface: surface, id: "check", contract: contract).get(),
              again.source == inline.source, again.view == inline.view
        else { return nil }
        self = form
    }

    /// The fields the form draws; a problem on any other shows above the buttons.
    public func fields(contract: WidgetContract = .current) -> Set<String> {
        var shown: Set<String> = ["title"]
        if template.drawings.count > 1 { shown.insert("view") }
        let own = contract.views[view]?.fields ?? [:]
        if own["labels"] != nil { shown.insert("labels") }
        if own["detail"] != nil { shown.insert("itemDetail") }
        if own["time"] != nil { shown.insert("itemTime") }
        if own["icon"] != nil { shown.insert("icon") }
        switch template {
        case .command:
            shown.formUnion(commandStyle == .shell ? ["shellLine"] : ["run", "args"])
            shown.formUnion(["target", "every", "parse", "view"])
            if usesValue(contract: contract) { shown.insert("value") }
            if view == LogFilter.viewKind { shown.formUnion(["pattern", "ignoreCase", "tail"]) }
        case .urlStatus: shown.formUnion(["url", "every"])
        case .webPage: shown.formUnion(["url", "every", "zoom", "border"])
        case .prompt: shown.formUnion(["harness", "permissionMode", "prompt", "target", "every"])
        case .session: shown.formUnion(["target", "session", "every"])
        case .button:
            shown.formUnion(commandStyle == .shell ? ["shellLine"] : ["run", "args"])
            shown.formUnion(["target", "icon", "label", "hold"])
        case .toggle:
            shown.formUnion(["shellLine", "isOn", "turnOnLine", "turnOffLine", "target", "every", "icon", "label"])
        case .select:
            shown.formUnion(["shellLine", "buttons", "target", "every", "icon", "label"])
            shown.formUnion(gridButtons.indices.map(Self.buttonField))
        case .slider:
            shown.formUnion([
                "shellLine", "setLine", "sliderMin", "sliderMax", "sliderStep", "unit", "target", "every", "icon", "label",
            ])
        case .launcher:
            shown.formUnion(["launchKind", "icon", "label"])
            switch launchKind {
            case .url: shown.insert("url")
            case .session: shown.formUnion(["launchWorkspace", "session"])
            case .workspace: shown.insert("launchWorkspace")
            }
        case .buttons:
            shown.formUnion(["buttons", "columns", "target"])
            shown.formUnion(gridButtons.indices.map(Self.buttonField))
        case .stat:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["unit", "format", "window", "good", "warn", "crit"])
        case .progress:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["goal", "unit", "format", "warn", "crit"])
        case .uptime:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["okRule", "warnRule", "window", "slices"])
        case .grid:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["items", "itemName", "itemState", "okRule", "warnRule"])
        case .top:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["items", "itemName", "limit", "sort", "unit", "format", "warn", "crit"])
        case .timeseries:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["unit", "format", "range"])
        case .heatmap:
            shown.formUnion(metricSourceFields(contract: contract))
            shown.formUnion(["items", "itemDate", "value", "unit", "format"])
        }
        return shown
    }

    private func metricSourceFields(contract: WidgetContract) -> Set<String> {
        var shown: Set<String> = commandStyle == .shell ? ["shellLine"] : ["run", "args"]
        shown.formUnion(["target", "every"])
        if template.metricParses.count > 1 { shown.insert("parse") }
        if usesValue(contract: contract) { shown.insert("value") }
        return shown
    }

    /// The view fields a dashboard template writes, in the order written,
    /// with the form field each one's problem lands on.
    private func metricLines(contract: WidgetContract) -> [(key: String, text: String, field: String)] {
        var lines: [(String, String, String)] = []
        func add(_ key: String, _ text: String, _ field: String, unless skipped: String = "") {
            guard let value = Self.trimmed(text), value != skipped else { return }
            lines.append((key, value, field))
        }
        switch template {
        case .stat:
            add("unit", unit, "unit")
            add("format", format, "format", unless: "plain")
            add("window", window, "window")
            add("good", good, "good", unless: GoodDirection.up.rawValue)
            add("warn", warn, "warn")
            add("crit", crit, "crit")
        case .progress:
            add("goal", goal, "goal")
            add("unit", unit, "unit")
            add("format", format, "format", unless: "plain")
            add("warn", warn, "warn")
            add("crit", crit, "crit")
        case .uptime:
            add("ok", okRule, "okRule")
            add("warn", warnRule, "warnRule")
            add("window", window, "window")
            add("slices", slices, "slices")
        case .grid:
            add("items", items, "items")
            add("name", itemName, "itemName")
            add("state", itemState, "itemState")
            add("ok", okRule, "okRule")
            add("warn", warnRule, "warnRule")
        case .top:
            add("items", items, "items")
            add("name", itemName, "itemName")
            add("limit", limit, "limit")
            add("sort", sort, "sort", unless: TopSort.desc.rawValue)
            add("unit", unit, "unit")
            add("format", format, "format", unless: "plain")
            add("warn", warn, "warn")
            add("crit", crit, "crit")
        case .heatmap:
            add("items", items, "items")
            add("date", itemDate, "itemDate")
            add("unit", unit, "unit")
            add("format", format, "format", unless: "plain")
        case .timeseries:
            add("unit", unit, "unit")
            add("format", format, "format", unless: "plain")
            add("range", range, "range", unless: TimeSeriesRange.hour.rawValue)
        default: break
        }
        if PainelViews.isPainel(view) {
            let own = contract.views[view]?.fields ?? [:]
            if !template.isControl, own["icon"] != nil { add("icon", icon, "icon") }
            if own["labels"] != nil { add("labels", labels, "labels") }
            if own["detail"] != nil { add("detail", itemDetail, "itemDetail") }
            if own["time"] != nil { add("time", itemTime, "itemTime") }
        }
        return lines
    }

    private mutating func readMetricFields(_ view: WidgetValue) {
        unit = view["unit"]?.text ?? ""
        format = view["format"]?.text ?? "plain"
        window = view["window"]?.text ?? ""
        good = view["good"]?.text ?? GoodDirection.up.rawValue
        warn = view["warn"]?.text ?? ""
        crit = view["crit"]?.text ?? ""
        goal = view["goal"]?.text ?? ""
        slices = view["slices"]?.text ?? ""
        items = view["items"]?.text ?? ""
        itemName = view["name"]?.text ?? ""
        itemState = view["state"]?.text ?? ""
        itemDate = view["date"]?.text ?? ""
        limit = view["limit"]?.text ?? ""
        sort = view["sort"]?.text ?? TopSort.desc.rawValue
        range = view["range"]?.text ?? TimeSeriesRange.hour.rawValue
        labels = view["labels"]?.text ?? ""
        itemDetail = view["detail"]?.text ?? ""
        itemTime = view["time"]?.text ?? ""
        if template == .uptime || template == .grid {
            okRule = view["ok"]?.text ?? ""
            warnRule = view["warn"]?.text ?? ""
            warn = ""
        }
    }

    public var fields: Set<String> { fields() }

    /// The chosen harness's modes, in the contract's order.
    public func permissionModes(contract: WidgetContract = .current) -> [String] {
        PermissionModes.names(for: harness, contract: contract)
    }

    /// The label names this source's own minimum, read from the contract.
    public func everyLabel(contract: WidgetContract = .current) -> String {
        let kind: String
        switch template {
        case .command, .button, .toggle, .buttons, .launcher, .slider, .select, .stat, .progress, .uptime, .grid, .top, .timeseries,
             .heatmap:
            kind = "command"
        case .urlStatus, .webPage: kind = "url"
        case .prompt: kind = "prompt"
        case .session: kind = "session"
        }
        return EntryOverrideRules.everyLabel(floor: contract.sources[kind]?.minEvery, allowsManual: true)
    }

    /// A mode with no checks runs only by hand, so Every stays manual.
    public func everyLocked(contract: WidgetContract = .current) -> Bool {
        template == .prompt && PermissionModes.isDangerous(permissionMode, contract: contract)
    }

    /// A mode belongs to one harness, so another harness drops it.
    public mutating func chooseHarness(_ name: String, contract: WidgetContract = .current) {
        harness = name
        if !PermissionModes.names(for: name, contract: contract).contains(permissionMode) { permissionMode = "" }
    }

    public mutating func choosePermissionMode(_ mode: String, contract: WidgetContract = .current) {
        permissionMode = mode
        if PermissionModes.isDangerous(mode, contract: contract) { every = "manual" }
    }

    /// A view's `value` picks out of JSON, so it is written only then.
    public func usesValue(contract: WidgetContract = .current) -> Bool {
        parse == ParseMode.json.rawValue && contract.views[view]?.fields?["value"] != nil
    }

    public static func views(for parse: String, layout: String, contract: WidgetContract = .current) -> [String] {
        contract.views.keys.filter { kind in
            !kind.hasPrefix("app.") && !ControlViews.isControl(kind) && !MetricViews.isMetric(kind)
                && contract.view(kind, accepts: parse, sourceKind: "command")
                && (layout != "slot" || contract.slotEntry.views.contains(kind))
                && (contract.views[kind]?.layouts.map { $0.contains(layout) } ?? true)
        }.sorted()
    }

    public func read(
        surface: String, id: String, keeping old: InlineWidget? = nil, catalog: WidgetCatalog? = nil,
        contract: WidgetContract = .current
    ) -> Result<InlineWidget, FormProblem> {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(FormProblem(field: "title", message: "Give the widget a title."))
        }
        let built = yaml(surface: surface, id: id, contract: contract)
        let canvas = contract.layout(of: surface) == "canvas"
        let inline: InlineWidget
        do {
            let read = canvas
                ? try BoardCodec.decode(built.text, contract: contract).widgets.first?.inline
                : try BoardCodec.decodeStack(built.text, contract: contract).entries.first?.inline
            guard let read else { return .failure(FormProblem(field: nil, message: "The widget could not be read.")) }
            inline = read
        } catch let problem as BoardProblem {
            return .failure(FormProblem(field: problem.line.flatMap { built.fields[$0] }, message: Self.plain(problem.message, id: id)))
        } catch {
            return .failure(FormProblem(field: nil, message: "\(error)"))
        }
        if let reason = Self.refusal(of: inline, surface: surface, id: id, catalog: catalog, contract: contract) {
            return .failure(FormProblem(field: nil, message: Self.plain(reason, id: id)))
        }
        guard let old else { return .success(inline) }
        return .success(InlineWidget(
            title: inline.title,
            sourceTree: old.source == inline.source ? old.sourceTree : inline.sourceTree,
            viewTree: old.view == inline.view ? old.viewTree : inline.viewTree,
            sizes: old.sizes, fits: old.fits, source: inline.source, view: inline.view))
    }

    static func refusal(
        of inline: InlineWidget, surface: String, id: String, catalog: WidgetCatalog?, contract: WidgetContract
    ) -> String? {
        let resolution: WidgetResolution?
        if contract.layout(of: surface) == "canvas" {
            resolution = WidgetResolution.resolveInline(
                BoardWidget(id: id, type: "", frame: BoardFrame(x: 0, y: 0, w: 320, h: 160), size: "medium", z: 0, inline: inline),
                catalog: catalog, contract: contract)
        } else {
            let board = StackBoard(surface: surface, entries: [StackEntry(id: id, type: "", inline: inline)])
            resolution = StackResolution.resolve(board.entries[0], on: board, catalog: catalog, contract: contract)
        }
        switch resolution {
        case let .refused(_, reason)?, let .needsNewerApp(_, reason)?: return reason
        default: return nil
        }
    }

    /// One form field per line, so a reader's line names its field.
    public func yaml(surface: String, id: String, contract: WidgetContract = .current) -> (text: String, fields: [Int: String]) {
        var lines = ["format: 1", "surface: \(Self.block(surface))", "widgets:", "  - id: \(Self.block(id))"]
        var fields: [Int: String] = [:]
        func add(_ line: String, _ field: String?) {
            lines.append(line)
            if let field { fields[lines.count] = field }
        }
        add("    title: \(Self.block(title))", "title")
        let mainField: String
        switch template {
        case .command, .button, .stat, .progress, .uptime, .grid, .top, .timeseries, .heatmap: mainField = commandStyle == .shell ? "shellLine" : "run"
        case .toggle, .slider, .select: mainField = "shellLine"
        case .buttons: mainField = "buttons"
        case .launcher: mainField = "launchKind"
        case .urlStatus, .webPage: mainField = "url"
        case .prompt: mainField = "prompt"
        case .session: mainField = "session"
        }
        add("    source:", mainField)
        switch template {
        case .command, .button, .stat, .progress, .uptime, .grid, .top, .timeseries, .heatmap:
            add("      kind: command", commandStyle == .shell ? "shellLine" : "run")
            if commandStyle == .shell {
                add("      run: \(Self.block(shellLine))", "shellLine")
                add("      shell: true", "shellLine")
            } else {
                add("      run: \(Self.block(run))", "run")
                let words = args.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if !words.isEmpty { add("      args: [\(words.map(Self.flow).joined(separator: ", "))]", "args") }
            }
            add("      target: \(targetText)", "target")
            add("      every: \(Self.block(template.isControl ? "manual" : every))", "every")
            if !template.isControl { add("      parse: \(Self.block(parse))", "parse") }
        case .buttons, .launcher:
            add("      kind: none", nil)
        case .toggle, .slider, .select:
            add("      kind: command", "shellLine")
            add("      run: \(Self.block(shellLine))", "shellLine")
            add("      shell: true", "shellLine")
            add("      target: \(targetText)", "target")
            add("      every: \(Self.block(every))", "every")
        case .urlStatus, .webPage:
            add("      kind: url", "url")
            add("      url: \(Self.block(url))", "url")
            add("      every: \(Self.block(every))", "every")
            if template == .urlStatus { add("      parse: status", nil) }
        case .prompt:
            add("      kind: prompt", "prompt")
            add("      harness: \(Self.block(harness))", "harness")
            if !permissionMode.isEmpty { add("      permission_mode: \(Self.block(permissionMode))", "permissionMode") }
            add("      prompt: \(Self.block(prompt))", "prompt")
            add("      target: \(targetText)", "target")
            add("      every: \(Self.block(every))", "every")
        case .session:
            add("      kind: session", "session")
            add("      target: \(targetText)", "target")
            add("      session: \(Self.block(session))", "session")
            add("      every: \(Self.block(every))", "every")
        }
        add("    view:", "view")
        add("      kind: \(Self.block(view))", "view")
        if template == .webPage { add("      zoom: \(zoomText)", "zoom") }
        if template == .webPage, !border { add("      border: false", "border") }
        if usesValue(contract: contract), !value.isEmpty { add("      value: \(Self.block(value))", "value") }
        if template == .command, view == LogFilter.viewKind {
            if !pattern.isEmpty { add("      pattern: \(Self.block(pattern))", "pattern") }
            if ignoreCase { add("      ignore_case: true", "ignoreCase") }
            if let tail = Self.trimmed(tail) { add("      tail: \(Self.isNumber(tail) ? tail : Self.block(tail))", "tail") }
        }
        for line in metricLines(contract: contract) {
            add("      \(line.key): \(Self.isNumber(line.text) ? line.text : Self.block(line.text))", line.field)
        }
        if template == .buttons {
            if let columns = Self.trimmed(columns) { add("      columns: \(Self.block(columns))", "columns") }
            add("      buttons:", "buttons")
            for (index, button) in gridButtons.enumerated() {
                let field = Self.buttonField(index)
                add("        - label: \(Self.block(button.label.trimmingCharacters(in: .whitespacesAndNewlines)))", field)
                if let icon = Self.trimmed(button.icon) { add("          icon: \(Self.block(icon))", field) }
                add("          run: \(Self.block(button.line))", field)
                add("          shell: true", field)
                if button.hold { add("          hold: true", field) }
                add("          target: \(targetText)", "target")
            }
        } else if template.isControl {
            if let icon = Self.trimmed(icon) { add("      icon: \(Self.block(icon))", "icon") }
            if let label = Self.trimmed(label) { add("      label: \(Self.block(label))", "label") }
            if template == .button, hold { add("      hold: true", "hold") }
        }
        if template == .select {
            add("      options:", "buttons")
            for (index, option) in gridButtons.enumerated() {
                let field = Self.buttonField(index)
                add("        - label: \(Self.block(option.label.trimmingCharacters(in: .whitespacesAndNewlines)))", field)
                if let value = Self.trimmed(option.value) { add("          value: \(Self.block(value))", field) }
                add("          run: \(Self.block(option.line))", field)
                add("          shell: true", field)
                add("          target: \(targetText)", "target")
            }
        }
        if template == .slider {
            for (key, text, field) in [("min", sliderMin, "sliderMin"), ("max", sliderMax, "sliderMax"), ("step", sliderStep, "sliderStep")] {
                guard let value = Self.trimmed(text) else { continue }
                add("      \(key): \(Self.isNumber(value) ? value : Self.block(value))", field)
            }
            if let unit = Self.trimmed(unit) { add("      unit: \(Self.block(unit))", "unit") }
            add("      set:", "setLine")
            add("        run: \(Self.block(setLine))", "setLine")
            add("        shell: true", "setLine")
            add("        target: \(targetText)", "target")
        }
        if template == .launcher {
            let workspace = Self.trimmed(launchWorkspace)
            switch launchKind {
            case .url:
                add("      url: \(Self.block(url.trimmingCharacters(in: .whitespacesAndNewlines)))", "url")
            case .session:
                if let workspace { add("      workspace: \(Self.block(workspace))", "launchWorkspace") }
                add("      session: \(Self.block(session.trimmingCharacters(in: .whitespacesAndNewlines)))", "session")
            case .workspace:
                add("      workspace: \(Self.block(workspace ?? ""))", "launchWorkspace")
            }
        }
        if template == .toggle {
            if let rule = Self.trimmed(isOn) { add("      is_on: \(Self.block(rule))", "isOn") }
            for (key, line, field) in [("turn_on", turnOnLine, "turnOnLine"), ("turn_off", turnOffLine, "turnOffLine")] {
                add("      \(key):", field)
                add("        run: \(Self.block(line))", field)
                add("        shell: true", field)
                add("        target: \(targetText)", "target")
            }
        }
        if contract.layout(of: surface) == "canvas" {
            let grows = contract.viewGrows(view)
            add(grows ? "    frame: {x: 0, y: 0, w: 320}" : "    frame: {x: 0, y: 0, w: 320, h: 160}", nil)
            add(grows ? "    size: auto" : "    size: medium", nil)
            add("    minimized: false", nil)
            add("    z: 1", nil)
        }
        return (lines.joined(separator: "\n") + "\n", fields)
    }

    private var zoomText: String {
        guard let number = Double(zoom), number.isFinite else { return Self.block(zoom) }
        return String(format: "%g", number)
    }

    private var targetText: String {
        switch target {
        case .local: return "local"
        case let .machine(name): return "{machine: \(Self.flow(name))}"
        case let .workspace(name): return "{workspace: \(Self.flow(name))}"
        }
    }

    /// The form field one grid button's problems land on.
    public static func buttonField(_ index: Int) -> String { "button.\(index)" }

    private static func trimmed(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// A number is written bare so the reader takes it as one; anything
    /// else is quoted, and the reader says what is wrong with it.
    private static func isNumber(_ text: String) -> Bool {
        text.wholeMatch(of: /-?[0-9]+(\.[0-9]+)?/) != nil
    }

    private static func block(_ value: String) -> String { YAMLScalarStyle.text(value, in: .block, quoteYAML11Words: true) }
    private static func flow(_ value: String) -> String { YAMLScalarStyle.text(value, in: .flow, quoteYAML11Words: true) }

    static func text(of every: WidgetEvery) -> String? {
        switch every {
        case .manual: return "manual"
        case let .interval(seconds): return GoDurationText.short(seconds)
        case .continuous: return nil
        }
    }

    /// The reader names the widget; the form already shows which one.
    static func plain(_ message: String, id: String) -> String {
        for prefix in ["widget \"\(id)\" written in the board ", "widget \"\(id)\": ", "\(id): "] where message.hasPrefix(prefix) {
            return sentence(message.dropFirst(prefix.count))
        }
        return sentence(message[...])
    }

    /// A field path such as `source.every` stays as the file writes it.
    private static func sentence(_ text: Substring) -> String {
        if text.prefix(while: { $0 != " " }).contains(".") { return String(text) }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
