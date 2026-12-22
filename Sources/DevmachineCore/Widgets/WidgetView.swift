import Foundation

public enum NumberFormat: String, Hashable, Sendable {
    case plain, percent, bytes, duration
}

/// `< 300`, `== "ok"`: what makes a status ok or a warning.
public struct StatusRule: Hashable, Sendable {
    public enum Op: String, Hashable, Sendable { case lt = "<", le = "<=", gt = ">", ge = ">=", eq = "==", ne = "!=" }
    public enum Operand: Hashable, Sendable {
        case number(Double)
        case text(String)
    }

    public let op: Op
    public let operand: Operand

    public init(op: Op, operand: Operand) {
        self.op = op
        self.operand = operand
    }

    private static var numberRule: Regex<(Substring, Substring, Substring)> {
        /(<=|>=|<|>|==|!=)[\t\n\f\r ]*(-?[0-9]+(?:\.[0-9]+)?)/.matchingSemantics(.unicodeScalar)
    }
    private static var textRule: Regex<(Substring, Substring, Substring)> {
        /(==|!=)[\t\n\f\r ]*"([^"]*)"/.matchingSemantics(.unicodeScalar)
    }

    public static func parse(_ text: String) -> StatusRule? {
        let rule = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = rule.wholeMatch(of: numberRule), let op = Op(rawValue: String(match.1)),
           let number = Double(match.2) {
            return StatusRule(op: op, operand: .number(number))
        }
        if let match = rule.wholeMatch(of: textRule), let op = Op(rawValue: String(match.1)) {
            return StatusRule(op: op, operand: .text(String(match.2)))
        }
        return nil
    }

    public var comparesBySize: Bool { op != .eq && op != .ne }

    public func matches(number: Double?, text: String) -> Bool {
        switch operand {
        case let .text(expected):
            return op == .eq ? text == expected : text != expected
        case let .number(expected):
            guard let number else { return false }
            switch op {
            case .lt: return number < expected
            case .le: return number <= expected
            case .gt: return number > expected
            case .ge: return number >= expected
            case .eq: return number == expected
            case .ne: return number != expected
            }
        }
    }
}

public struct ListItemTemplate: Hashable, Sendable {
    public var title: String
    public var subtitle: String?
    public var status: String?
    public var link: String?

    public init(title: String = "{{item}}", subtitle: String? = nil, status: String? = nil, link: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.status = status
        self.link = link
    }
}

/// One command a control view runs on a press. `key` names it to the
/// runner; `label` is what its tile says, when it has its own.
public struct ViewAction: Hashable, Sendable {
    public let key: String
    public let label: String?
    public let icon: String?
    public let hold: Bool
    /// What the state reads while this option of a select is the current
    /// one; nil compares its label. It only marks, so no approval covers it.
    public let value: String?
    public let command: CommandSource

    public init(
        key: String, label: String? = nil, icon: String? = nil, hold: Bool = false, value: String? = nil,
        command: CommandSource
    ) {
        self.value = value
        self.key = key
        self.label = label
        self.icon = icon
        self.hold = hold
        self.command = command
    }
}

public struct WidgetView: Hashable, Sendable {
    public var kind: String
    public var wrap = true
    public var tail: Int?
    public var value: String?
    public var unit: String?
    public var format = NumberFormat.plain
    public var hideZero = false
    public var min: Double = 0
    public var max: Double?
    public var warn: Double?
    public var crit: Double?
    public var okRule: StatusRule?
    public var warnRule: StatusRule?
    public var item = ListItemTemplate()
    public var zoom: Double = 1
    /// A web page with no border fills its frame: no card, no title row.
    public var border = true
    /// A control tile's SF Symbol and words; nil draws the view's own icon
    /// and the widget's title.
    public var icon: String?
    public var label: String?
    /// A button that fires only after being held, for a command that ends
    /// or removes something.
    public var hold = false
    /// A toggle is on when its source's value matches; nil reads the
    /// common words (`ToggleModel.onWords`).
    public var isOnRule: StatusRule?
    public var turnOn: CommandSource?
    public var turnOff: CommandSource?
    /// How far one move of a slider goes; nil is 1. `setValue` is the
    /// command that runs with the chosen value when the handle is let go.
    public var step: Double?
    public var setValue: CommandSource?
    /// A grid's buttons in the order written; each key is its place.
    public var buttons: [ViewAction] = []
    public var columns: Int?
    /// A select's options in the order written; each key is its place.
    public var options: [ViewAction] = []
    /// What a launcher opens on a press. It runs nothing.
    public var launch: LauncherTarget?
    /// How far back a view with a past looks, in seconds; nil is the
    /// view's own default.
    public var window: TimeInterval?
    /// Whether a stat card's rise is good news.
    public var good = GoodDirection.up
    /// What a progress ring measures against: a number, or a template that
    /// reads one out of the same JSON answer. Neither means 100.
    public var goal: Double?
    public var goalTemplate: String?
    /// How many slices an uptime bar cuts its window into; nil is 48.
    public var slices: Int?
    /// Where a grid or a top list finds its array in the JSON; nil is the
    /// root. `nameTemplate` and `stateTemplate` read one item each.
    public var items: String?
    public var nameTemplate: String?
    public var stateTemplate: String?
    /// Where a heatmap reads each item's day or moment; nil is `{{item.date}}`.
    public var dateTemplate: String?
    /// A series view's x labels: one list in the JSON, like `{{json.hours}}`.
    public var labels: String?
    /// What an event or pipeline line writes after its name, and at its end.
    public var detailTemplate: String?
    public var timeTemplate: String?
    /// How many rows a top list keeps (nil is 5), and in which order.
    public var limit: Int?
    public var sort = TopSort.desc
    /// A log view's regular expression; nil keeps every line.
    public var pattern: String?
    public var ignoreCase = false
    /// The range a time series opens on.
    public var range = TimeSeriesRange.hour

    public init(kind: String) {
        self.kind = kind
        let family = PainelViews.family(of: kind)
        if family == "gauge" || family == ControlViews.slider { max = 100 }
    }

    /// The older view this one reads its data like (`PainelViews`); itself
    /// for every other view.
    public var family: String { PainelViews.family(of: kind) }

    /// Every command a press on this view can run, beside its source. The
    /// approval covers all of them.
    public var actions: [ViewAction] {
        if kind == ControlViews.buttons { return buttons }
        if kind == ControlViews.select { return options }
        if kind == ControlViews.slider {
            return setValue.map { [ViewAction(key: SliderModel.set, command: $0)] } ?? []
        }
        guard family == ControlViews.toggle else { return [] }
        return [
            turnOn.map { ViewAction(key: ToggleModel.turnOn, command: $0) },
            turnOff.map { ViewAction(key: ToggleModel.turnOff, command: $0) },
        ].compactMap { $0 }
    }

    public func action(_ key: String) -> ViewAction? {
        actions.first { $0.key == key }
    }

    public var windowSeconds: TimeInterval {
        window ?? (family == MetricViews.uptime ? UptimeModel.defaultWindow : StatModel.defaultWindow)
    }

    public var sliceCount: Int {
        Swift.max(1, slices ?? UptimeModel.defaultSlices)
    }
}

/// Reads a view with the contract's accept table and the rules the CLI
/// also applies.
public enum WidgetViewReader {
    public static func read(
        _ value: WidgetValue, source: WidgetSource, sourceWritesParse: Bool, scope: WidgetScope,
        contract: WidgetContract = .current
    ) throws -> WidgetView {
        guard let fields = value.object else { throw WidgetSpecProblem([], "view must be a mapping with a kind") }
        let kinds = contract.views.keys.sorted().joined(separator: ", ")
        guard let kind = fields["kind"]?.string else {
            throw WidgetSpecProblem(["kind"], "view.kind is missing; it is one of \(kinds)")
        }
        guard let spec = contract.views[kind] else {
            throw WidgetSpecProblem(["kind"], "view.kind \"\(kind)\" is not one of \(kinds)")
        }
        let known = spec.fields ?? [:]
        for key in fields.keys.sorted() where key != "kind" && known[key] == nil {
            throw WidgetSpecProblem([key], "view.\(key) is not a field of a \(kind) view")
        }
        guard contract.view(kind, accepts: source.outputToken, sourceKind: source.kind) else {
            let gives = source.outputToken ?? "a session screen"
            throw WidgetSpecProblem(
                ["kind"], "view.kind \"\(kind)\" takes \(spec.accepts.joined(separator: ", ")), and this \(source.kind) source gives \(gives)")
        }
        if kind == "web", sourceWritesParse {
            throw WidgetSpecProblem(["kind"], "a web view loads the page itself: remove source.parse")
        }
        let parsesJSON = source.outputToken == ParseMode.json.rawValue

        var view = WidgetView(kind: kind)
        if let wrap = fields["wrap"] {
            guard let flag = wrap.bool else { throw WidgetSpecProblem(["wrap"], "view.wrap must be true or false") }
            view.wrap = flag
        }
        if let tail = fields["tail"], tail.number != 0 {
            guard let lines = tail.number, lines == lines.rounded(), (1...2000).contains(Int(lines)) else {
                throw WidgetSpecProblem(["tail"], "view.tail \(tail.text) is outside 1 to 2000 lines")
            }
            view.tail = Int(lines)
        }
        let family = PainelViews.family(of: kind)
        if family == MetricViews.top {
            guard let written = try itemTemplate(fields, "value", known: known, parsesJSON: parsesJSON, scope: scope) else {
                throw WidgetSpecProblem([], "a top view needs view.value: the number of each item, such as \"{{item.cpu}}\"")
            }
            view.value = written
        } else if family == MetricViews.heatmap {
            view.value = try itemTemplate(fields, "value", known: known, parsesJSON: parsesJSON, scope: scope)
        } else if known["value"] != nil {
            view.value = try valueTemplate(fields["value"], parsesJSON: parsesJSON)
        }
        view.unit = fields["unit"]?.text
        if let format = fields["format"]?.text {
            guard let parsed = NumberFormat(rawValue: format) else {
                throw WidgetSpecProblem(["format"], "view.format \"\(format)\" is one of plain, percent, bytes, duration")
            }
            view.format = parsed
        }
        if let hideZero = fields["hide_zero"] {
            guard let flag = hideZero.bool else { throw WidgetSpecProblem(["hide_zero"], "view.hide_zero must be true or false") }
            view.hideZero = flag
        }
        if known["ok"]?.type == "rule" {
            view.okRule = try rule(fields, "ok", source: source)
            view.warnRule = try rule(fields, "warn", source: source)
        } else {
            view.warn = try number(fields, "warn")
            view.crit = try number(fields, "crit")
        }
        view.min = try number(fields, "min") ?? view.min
        view.max = try number(fields, "max") ?? view.max
        if family == "gauge", let max = view.max, view.min >= max {
            throw WidgetSpecProblem(["min"], "view.min must be below view.max")
        }
        if let border = fields["border"] {
            guard let flag = border.bool else { throw WidgetSpecProblem(["border"], "view.border must be true or false") }
            view.border = flag
        }
        if let zoom = try number(fields, "zoom") {
            guard (0.5...2).contains(zoom) else { throw WidgetSpecProblem(["zoom"], "view.zoom is between 0.5 and 2") }
            view.zoom = zoom
        }
        view.icon = try words(fields, "icon")
        view.label = try words(fields, "label")
        if let hold = fields["hold"] {
            guard let flag = hold.bool else { throw WidgetSpecProblem(["hold"], "view.hold must be true or false") }
            view.hold = flag
        }
        if let spec = known["window"], let written = fields["window"], written != .null {
            view.window = try duration(written, "window", spec: spec)
        }
        if let spec = known["good"], let written = fields["good"], written != .null {
            guard let direction = GoodDirection(rawValue: written.text) else {
                throw WidgetSpecProblem(["good"], "view.good \"\(written.text)\" is one of \((spec.values ?? []).joined(separator: ", "))")
            }
            view.good = direction
        }
        if known["items"] != nil, let written = try words(fields, "items") {
            guard parsesJSON else { throw WidgetSpecProblem(["items"], "view.items only applies when source.parse is json") }
            guard JSONPath.path(of: written) != nil else {
                throw WidgetSpecProblem(["items"], "view.items \"\(written)\" names the list as one template, like \"{{json.services}}\"")
            }
            view.items = written
        }
        view.nameTemplate = try itemTemplate(fields, "name", known: known, parsesJSON: parsesJSON, scope: scope)
        view.stateTemplate = try itemTemplate(fields, "state", known: known, parsesJSON: parsesJSON, scope: scope)
        view.dateTemplate = try itemTemplate(fields, "date", known: known, parsesJSON: parsesJSON, scope: scope)
        view.detailTemplate = try itemTemplate(fields, "detail", known: known, parsesJSON: parsesJSON, scope: scope)
        view.timeTemplate = try itemTemplate(fields, "time", known: known, parsesJSON: parsesJSON, scope: scope)
        if known["labels"] != nil, let written = try words(fields, "labels") {
            guard parsesJSON else { throw WidgetSpecProblem(["labels"], "view.labels only applies when source.parse is json") }
            guard JSONPath.path(of: written) != nil else {
                throw WidgetSpecProblem(["labels"], "view.labels \"\(written)\" names a list as one template, like \"{{json.hours}}\"")
            }
            view.labels = written
        }
        if let spec = known["limit"], let written = fields["limit"], written != .null {
            let low = spec.min?.number.map(Int.init) ?? 1
            let high = spec.max?.number.map(Int.init) ?? 50
            guard case .int = written, let count = written.number, (low...high).contains(Int(count)) else {
                throw WidgetSpecProblem(["limit"], "view.limit \(written.text) is outside \(low) to \(high)")
            }
            view.limit = Int(count)
        }
        if let spec = known["sort"], let written = fields["sort"], written != .null {
            guard let sort = TopSort(rawValue: written.text) else {
                throw WidgetSpecProblem(["sort"], "view.sort \"\(written.text)\" is one of \((spec.values ?? []).joined(separator: ", "))")
            }
            view.sort = sort
        }
        if let spec = known["range"], let written = fields["range"], written != .null {
            guard let range = TimeSeriesRange(rawValue: written.text) else {
                throw WidgetSpecProblem(["range"], "view.range \"\(written.text)\" is one of \((spec.values ?? []).joined(separator: ", "))")
            }
            view.range = range
        }
        if let spec = known["slices"], let written = fields["slices"], written != .null {
            let low = spec.min?.number.map(Int.init) ?? 4
            let high = spec.max?.number.map(Int.init) ?? SparklineHistory.capacity
            guard case .int = written, let count = written.number, (low...high).contains(Int(count)) else {
                throw WidgetSpecProblem(["slices"], "view.slices \(written.text) is outside \(low) to \(high)")
            }
            view.slices = Int(count)
        }
        if known["goal"] != nil, let written = fields["goal"], written != .null {
            switch written {
            case .int, .double:
                guard let goal = written.number, goal > 0 else { throw WidgetSpecProblem(["goal"], "view.goal \(written.text) must be above 0") }
                view.goal = goal
            case let .string(template) where template.contains("{{"):
                guard parsesJSON else {
                    throw WidgetSpecProblem(["goal"], "view.goal reads a field only when source.parse is json: write a number")
                }
                if let problem = JSONPath.problem(in: template) {
                    throw WidgetSpecProblem(["goal"], problem.replacingOccurrences(of: "view.value", with: "view.goal"))
                }
                view.goalTemplate = template
            default:
                throw WidgetSpecProblem(["goal"], "view.goal \(written.text) is a number, or a template such as \"{{json.total}}\"")
            }
        }
        if family == "button" { try checkButton(source) }
        if family == ControlViews.toggle {
            view.isOnRule = try rule(fields, "is_on", source: source)
            view.turnOn = try action(fields, ToggleModel.turnOn, spec: known, kind: kind, scope: scope, contract: contract)
            view.turnOff = try action(fields, ToggleModel.turnOff, spec: known, kind: kind, scope: scope, contract: contract)
        }
        if kind == ControlViews.slider {
            view.step = try number(fields, "step")
            let range = SliderModel.Range(view)
            guard range.min < range.max else {
                throw WidgetSpecProblem(["max"], "view.max \(NumberText.plain(range.max)) must be above view.min \(NumberText.plain(range.min))")
            }
            guard range.step > 0 else {
                throw WidgetSpecProblem(["step"], "view.step \(NumberText.plain(range.step)) must be above 0")
            }
            guard range.step <= range.max - range.min else {
                throw WidgetSpecProblem(
                    ["step"],
                    "view.step \(NumberText.plain(range.step)) is wider than the range \(NumberText.plain(range.min)) to \(NumberText.plain(range.max))")
            }
            view.setValue = try action(fields, SliderModel.set, spec: known, kind: kind, scope: scope, contract: contract)
        }
        if kind == ControlViews.buttons {
            view.buttons = try gridButtons(fields["buttons"], spec: known["buttons"], scope: scope, contract: contract)
            if let columns = fields["columns"], columns != .null {
                guard let count = columns.number, count == count.rounded(), (1...6).contains(Int(count)) else {
                    throw WidgetSpecProblem(["columns"], "view.columns \(columns.text) is outside 1 to 6")
                }
                view.columns = Int(count)
            }
        }
        if kind == LogFilter.viewKind {
            if let written = fields["pattern"], written != .null {
                guard case let .string(text) = written else {
                    throw WidgetSpecProblem(["pattern"], "view.pattern must be text: a regular expression in quotes")
                }
                view.pattern = text.isEmpty ? nil : text
            }
            if let flag = fields["ignore_case"] {
                guard let value = flag.bool else {
                    throw WidgetSpecProblem(["ignore_case"], "view.ignore_case must be true or false")
                }
                view.ignoreCase = value
            }
            do {
                _ = try LogFilter(pattern: view.pattern, ignoreCase: view.ignoreCase)
            } catch let problem as LogPatternProblem {
                throw WidgetSpecProblem(["pattern"], problem.message)
            }
        }
        if kind == ControlViews.select {
            view.options = try selectOptions(fields["options"], spec: known["options"], scope: scope, contract: contract)
        }
        if kind == ControlViews.launcher {
            view.launch = try LauncherTarget.read(
                url: try words(fields, "url"), workspace: try words(fields, "workspace"), session: try words(fields, "session"))
        }
        if let item = fields["item"] {
            guard let itemFields = item.object else { throw WidgetSpecProblem(["item"], "view.item must be a mapping") }
            for key in itemFields.keys.sorted() where !["title", "subtitle", "status", "link"].contains(key) {
                throw WidgetSpecProblem(["item", key], "view.item.\(key) is not a field of a list item")
            }
            for key in itemFields.keys.sorted() {
                if let problem = itemProblem(in: itemFields[key]?.text ?? "", label: "view.item.\(key)",
                                             parsesJSON: parsesJSON, scope: scope) {
                    throw WidgetSpecProblem(["item", key], problem)
                }
            }
            view.item = ListItemTemplate(
                title: itemFields["title"]?.text ?? "{{item}}", subtitle: itemFields["subtitle"]?.text,
                status: itemFields["status"]?.text, link: itemFields["link"]?.text)
        }
        return view
    }

    /// A button runs its source on a press, so the source is a command that
    /// never runs by itself.
    private static func checkButton(_ source: WidgetSource) throws {
        guard case let .command(command) = source else { return }
        if command.mode == .stream {
            throw WidgetSpecProblem(["kind"], "a button runs its command when it is pressed, and a stream runs all the time: remove source.mode")
        }
        if command.every != .manual {
            throw WidgetSpecProblem(["kind"], "a button runs its command when it is pressed: write source.every: manual")
        }
    }

    private static func action(
        _ fields: [String: WidgetValue], _ key: String, spec: [String: WidgetContract.FieldSpec], kind: String,
        scope: WidgetScope, contract: WidgetContract
    ) throws -> CommandSource {
        guard let value = fields[key], value != .null else {
            throw WidgetSpecProblem([], "a \(kind) view needs view.\(key): the command a press runs, such as {run: say, args: [hello]}")
        }
        return try WidgetSourceReader.readAction(
            value, at: [key], label: "view.\(key)", scope: scope, contract: contract, allowed: spec[key]?.fields ?? [:])
    }

    private static let buttonLooks: Set<String> = ["label", "icon", "hold"]

    private static func gridButtons(
        _ value: WidgetValue?, spec: WidgetContract.FieldSpec?, scope: WidgetScope, contract: WidgetContract
    ) throws -> [ViewAction] {
        let most = spec?.max?.number.map(Int.init) ?? 12
        guard let items = value?.list, !items.isEmpty else {
            throw WidgetSpecProblem(
                value == nil ? [] : ["buttons"],
                "a buttons view needs view.buttons: a list such as [{label: Hello, run: say, args: [hello]}]")
        }
        guard items.count <= most else {
            throw WidgetSpecProblem(["buttons"], "view.buttons has \(items.count) buttons, and a grid holds at most \(most)")
        }
        let allowed = (spec?.fields ?? [:]).filter { !buttonLooks.contains($0.key) }
        return try items.enumerated().map { index, item in
            let label = "view.buttons[\(index)]"
            let path = ["buttons", String(index)]
            guard let fields = item.object else {
                throw WidgetSpecProblem(path, "\(label) must be a mapping with label and run")
            }
            for key in fields.keys.sorted() where spec?.fields?[key] == nil {
                let names = (spec?.fields ?? [:]).keys.sorted().joined(separator: ", ")
                throw WidgetSpecProblem(path + [key], "\(label).\(key) is not a field of a button: it takes \(names)")
            }
            let name: String?
            let icon: String?
            do {
                name = try words(fields, "label")
                icon = try words(fields, "icon")
            } catch let problem as WidgetSpecProblem {
                throw WidgetSpecProblem(path + problem.path, problem.message.replacingOccurrences(of: "view.", with: label + "."))
            }
            guard let name else { throw WidgetSpecProblem(path, "\(label) needs label: the words on the button") }
            var hold = false
            if let value = fields["hold"] {
                guard let flag = value.bool else { throw WidgetSpecProblem(path + ["hold"], "\(label).hold must be true or false") }
                hold = flag
            }
            let command = try WidgetSourceReader.readAction(
                .object(fields.filter { !buttonLooks.contains($0.key) }), at: path, label: label, scope: scope,
                contract: contract, allowed: allowed)
            return ViewAction(key: String(index), label: name, icon: icon, hold: hold, command: command)
        }
    }

    private static let optionLooks: Set<String> = ["label", "value"]

    /// A select's options: each a label, what the state reads for it, and
    /// the command choosing it runs. No two may read the same state.
    private static func selectOptions(
        _ value: WidgetValue?, spec: WidgetContract.FieldSpec?, scope: WidgetScope, contract: WidgetContract
    ) throws -> [ViewAction] {
        let least = spec?.min?.number.map(Int.init) ?? 2
        let most = spec?.max?.number.map(Int.init) ?? 12
        guard let items = value?.list, !items.isEmpty else {
            throw WidgetSpecProblem(
                value == nil ? [] : ["options"],
                "a select view needs view.options: a list such as [{label: Low, run: fan, args: [low]}, {label: High, run: fan, args: [high]}]")
        }
        guard items.count >= least else {
            throw WidgetSpecProblem(
                ["options"], "view.options has \(items.count) option, and a select needs at least \(least): one option is a button")
        }
        guard items.count <= most else {
            throw WidgetSpecProblem(["options"], "view.options has \(items.count) options, and a select holds at most \(most)")
        }
        let allowed = (spec?.fields ?? [:]).filter { !optionLooks.contains($0.key) }
        var seen: [String: Int] = [:]
        return try items.enumerated().map { index, item in
            let label = "view.options[\(index)]"
            let path = ["options", String(index)]
            guard let fields = item.object else {
                throw WidgetSpecProblem(path, "\(label) must be a mapping with label and run")
            }
            for key in fields.keys.sorted() where spec?.fields?[key] == nil {
                let names = (spec?.fields ?? [:]).keys.sorted().joined(separator: ", ")
                throw WidgetSpecProblem(path + [key], "\(label).\(key) is not a field of an option: it takes \(names)")
            }
            let name: String?
            do {
                name = try words(fields, "label")
            } catch let problem as WidgetSpecProblem {
                throw WidgetSpecProblem(path + problem.path, problem.message.replacingOccurrences(of: "view.", with: label + "."))
            }
            guard let name else { throw WidgetSpecProblem(path, "\(label) needs label: the words of the option") }
            var reads: String?
            if let written = fields["value"], written != .null {
                switch written {
                case .list, .object:
                    throw WidgetSpecProblem(
                        path + ["value"],
                        "\(label).value must be text or a number: what the state reads while this option is the current one")
                default:
                    reads = written.text
                }
            }
            let command = try WidgetSourceReader.readAction(
                .object(fields.filter { !optionLooks.contains($0.key) }), at: path, label: label, scope: scope,
                contract: contract, allowed: allowed)
            let option = ViewAction(key: String(index), label: name, value: reads, command: command)
            let state = SelectModel.reads(option)
            if let first = seen[state] {
                throw WidgetSpecProblem(
                    path, "\(label) reads the same state as view.options[\(first)] (\"\(state)\"): give one of them its own value")
            }
            seen[state] = index
            return option
        }
    }

    /// A template filled once per item: `{{item}}`, `{{item.name}}`.
    private static func itemTemplate(
        _ fields: [String: WidgetValue], _ key: String, known: [String: WidgetContract.FieldSpec], parsesJSON: Bool,
        scope: WidgetScope
    ) throws -> String? {
        guard known[key]?.type == "template", let written = try words(fields, key) else { return nil }
        if let problem = itemProblem(in: written, label: "view.\(key)", parsesJSON: parsesJSON, scope: scope) {
            throw WidgetSpecProblem([key], problem)
        }
        guard written.firstMatch(of: ListModel.itemTemplate) != nil else {
            throw WidgetSpecProblem([key], "view.\(key) \"\(written)\" reads each item: write it like \"{{item.\(key)}}\"")
        }
        return written
    }

    private static func words(_ fields: [String: WidgetValue], _ key: String) throws -> String? {
        guard let value = fields[key], value != .null else { return nil }
        switch value {
        case .list, .object: throw WidgetSpecProblem([key], "view.\(key) must be text")
        default: break
        }
        let trimmed = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func valueTemplate(_ value: WidgetValue?, parsesJSON: Bool) throws -> String? {
        let template = value.map(\.text).flatMap { $0.isEmpty ? nil : $0 }
        switch (template, parsesJSON) {
        case (nil, true):
            throw WidgetSpecProblem(["value"], "view.value picks what to show out of the JSON: write it like \"{{json.used}}\"")
        case (.some, false):
            throw WidgetSpecProblem(["value"], "view.value only applies when source.parse is json")
        case let (.some(template), true):
            if let problem = JSONPath.problem(in: template) { throw WidgetSpecProblem(["value"], problem) }
            return template
        case (nil, false):
            return nil
        }
    }

    private static func itemProblem(in text: String, label: String, parsesJSON: Bool, scope: WidgetScope) -> String? {
        for match in text.matches(of: WidgetSourceReader.templatePattern) where match.1 != "item" {
            if match.1.wholeMatch(of: WidgetSourceReader.listReferencePattern) != nil {
                if parsesJSON { continue }
                return "template \(match.0) in \(label) reads a field, and only JSON items have fields: use {{item}}"
            }
            if let problem = WidgetSourceReader.templateProblem(in: String(match.0), label: label, scope: scope) {
                return problem
            }
        }
        return nil
    }

    /// A Go duration inside the field's own limits, such as `1h`.
    private static func duration(_ value: WidgetValue, _ key: String, spec: WidgetContract.FieldSpec) throws -> TimeInterval {
        let low = spec.min?.string ?? "1m"
        let high = spec.max?.string ?? "24h"
        guard case let .string(text) = value, let seconds = GoDuration.seconds(text) else {
            throw WidgetSpecProblem([key], "view.\(key) \(value.text) is not a duration such as \(spec.defaultValue?.text ?? "1h")")
        }
        guard seconds >= GoDuration.seconds(low) ?? 60, seconds <= GoDuration.seconds(high) ?? 86_400 else {
            throw WidgetSpecProblem([key], "view.\(key) \(text) is outside \(low) to \(high)")
        }
        return seconds
    }

    private static func number(_ fields: [String: WidgetValue], _ key: String) throws -> Double? {
        guard let value = fields[key] else { return nil }
        switch value {
        case .int, .double: return value.number
        default: throw WidgetSpecProblem([key], "view.\(key) must be a number")
        }
    }

    private static func rule(_ fields: [String: WidgetValue], _ key: String, source: WidgetSource) throws -> StatusRule? {
        guard let text = fields[key]?.text else { return nil }
        guard let rule = StatusRule.parse(text) else {
            throw WidgetSpecProblem([key], "view.\(key) \"\(text)\" is not a rule such as < 300 or == \"ok\"")
        }
        if source.outputToken == ParseMode.text.rawValue, rule.comparesBySize {
            let written = text.trimmingCharacters(in: .whitespacesAndNewlines)
            throw WidgetSpecProblem(
                [key], "view.\(key) \"\(written)\" compares by size, and this \(source.kind) source gives text: use == or !=")
        }
        return rule
    }
}
