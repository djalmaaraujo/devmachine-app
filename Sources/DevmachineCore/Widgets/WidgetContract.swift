import Foundation

/// The widget engine contract this app implements. The CLI owns it
/// (`devmachine widgets schema --json`); `current` must equal the vendored
/// golden copy, which `WidgetContractTests` checks.
public struct WidgetContract: Decodable, Equatable, Sendable {
    public struct Surface: Decodable, Equatable, Sendable {
        public let layout: String
        public let status: String
        public let context: [String: ContextSlot]
    }

    public struct ContextSlot: Decodable, Equatable, Sendable {
        public let type: String
        public let presence: String
    }

    public struct ProviderArg: Decodable, Equatable, Sendable {
        public let type: String
        public let required: Bool
    }

    /// `context` maps an area context key to `required` or `optional`; a
    /// provider that needs `session` runs only where the area gives one.
    public struct Provider: Decodable, Equatable, Sendable {
        public let args: [String: ProviderArg]
        public let minEvery: String
        public let returns: [String: String]
        public let context: [String: String]

        enum CodingKeys: String, CodingKey {
            case args, returns, context
            case minEvery = "min_every"
        }

        public init(args: [String: ProviderArg], minEvery: String, returns: [String: String], context: [String: String] = [:]) {
            self.args = args
            self.minEvery = minEvery
            self.returns = returns
            self.context = context
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            args = try c.decode([String: ProviderArg].self, forKey: .args)
            minEvery = try c.decode(String.self, forKey: .minEvery)
            returns = try c.decode([String: String].self, forKey: .returns)
            context = try c.decodeIfPresent([String: String].self, forKey: .context) ?? [:]
        }
    }

    /// `byHarness` holds an `enum-by-harness` field's values for each
    /// harness, and `dangerous` the values that run without any check.
    public struct FieldSpec: Decodable, Equatable, Sendable {
        public let type: String
        public let required: Bool
        public let defaultValue: WidgetValue?
        public let values: [String]?
        public let min: WidgetValue?
        public let max: WidgetValue?
        public let fields: [String: FieldSpec]?
        public let byHarness: [String: [String]]?
        public let dangerous: [String]?

        enum CodingKeys: String, CodingKey {
            case type, required, values, min, max, fields, dangerous
            case defaultValue = "default"
            case byHarness = "by_harness"
        }

        public init(
            type: String, required: Bool = false, defaultValue: WidgetValue? = nil, values: [String]? = nil,
            min: WidgetValue? = nil, max: WidgetValue? = nil, fields: [String: FieldSpec]? = nil,
            byHarness: [String: [String]]? = nil, dangerous: [String]? = nil
        ) {
            self.type = type
            self.required = required
            self.defaultValue = defaultValue
            self.values = values
            self.min = min
            self.max = max
            self.fields = fields
            self.byHarness = byHarness
            self.dangerous = dangerous
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try c.decode(String.self, forKey: .type)
            required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
            defaultValue = try c.decodeIfPresent(WidgetValue.self, forKey: .defaultValue)
            values = try c.decodeIfPresent([String].self, forKey: .values)
            min = try c.decodeIfPresent(WidgetValue.self, forKey: .min)
            max = try c.decodeIfPresent(WidgetValue.self, forKey: .max)
            fields = try c.decodeIfPresent([String: FieldSpec].self, forKey: .fields)
            byHarness = try c.decodeIfPresent([String: [String]].self, forKey: .byHarness)
            dangerous = try c.decodeIfPresent([String].self, forKey: .dangerous)
        }
    }

    public struct SourceSpec: Decodable, Equatable, Sendable {
        public let minEvery: String?
        public let approval: Bool
        public let fields: [String: FieldSpec]

        enum CodingKeys: String, CodingKey {
            case approval, fields
            case minEvery = "min_every"
        }

        public init(minEvery: String?, approval: Bool, fields: [String: FieldSpec]) {
            self.minEvery = minEvery
            self.approval = approval
            self.fields = fields
        }
    }

    /// `layouts` limits where the view may sit (nil: anywhere); a view that
    /// `grows` takes its content's height (`size: auto`) in a stack or on Home.
    public struct ViewSpec: Decodable, Equatable, Sendable {
        public let accepts: [String]
        public let fields: [String: FieldSpec]?
        public let layouts: [String]?
        public let grows: Bool

        enum CodingKeys: String, CodingKey { case accepts, fields, layouts, grows }

        public init(accepts: [String], fields: [String: FieldSpec]? = nil, layouts: [String]? = nil, grows: Bool = false) {
            self.accepts = accepts
            self.fields = fields
            self.layouts = layouts
            self.grows = grows
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            accepts = try c.decode([String].self, forKey: .accepts)
            fields = try c.decodeIfPresent([String: FieldSpec].self, forKey: .fields)
            layouts = try c.decodeIfPresent([String].self, forKey: .layouts)
            grows = try c.decodeIfPresent(Bool.self, forKey: .grows) ?? false
        }
    }

    /// What a stack board entry may say instead of a canvas frame.
    public struct StackEntrySpec: Decodable, Equatable, Sendable {
        public let forbids: [String]
        public let size: String
        public let collapsed: String
    }

    public struct CanvasEntrySpec: Decodable, Equatable, Sendable {
        public let size: String
        public let frame: String
    }

    /// The menu bar title: one-line widgets drawn by `views`, text cut at
    /// `textMax`, every source raised to `minEvery`.
    public struct SlotEntrySpec: Decodable, Equatable, Sendable {
        public let forbids: [String]
        public let views: [String]
        public let textMax: Int
        public let minEvery: String

        enum CodingKeys: String, CodingKey {
            case forbids, views
            case textMax = "text_max"
            case minEvery = "min_every"
        }
    }

    /// A popover tab fills the popover, so the keys in `ignores` are read
    /// and never used.
    public struct TabsEntrySpec: Decodable, Equatable, Sendable {
        public let forbids: [String]
        public let ignores: [String]
    }

    /// One input type of a `widget.yml`; `with` says what a board's value
    /// for it holds, `fields` what the input itself may declare.
    public struct InputTypeSpec: Decodable, Equatable, Sendable {
        public let fields: [String: FieldSpec]?
        public let with: String

        public init(fields: [String: FieldSpec]? = nil, with: String) {
            self.fields = fields
            self.with = with
        }
    }

    /// Where a `choice` input's options come from: a fixed list (`values`),
    /// or a list in the configuration (`config`), which the app reads live.
    public struct OptionSourceSpec: Decodable, Equatable, Sendable {
        public let values: [String]?
        public let config: String?

        public init(values: [String]? = nil, config: String? = nil) {
            self.values = values
            self.config = config
        }
    }

    /// How a package's own command feeds a widget: its name, what its
    /// package.yml may declare, where it runs and when its widgets ask.
    public struct PackageProviderRules: Decodable, Equatable, Sendable {
        public let name: String
        public let reserved: [String]
        public let minEvery: String
        public let returns: [String]
        public let optional: String
        public let targets: [String]
        public let output: String
        public let with: String
        public let approval: String
        public let trust: [String]

        enum CodingKeys: String, CodingKey {
            case name, reserved, returns, optional, targets, output, with, approval, trust
            case minEvery = "min_every"
        }
    }

    public struct Formats: Decodable, Equatable, Sendable {
        public let widget: Int
        public let board: Int
    }

    public let engine: String
    public let layouts: [String]
    public let unit: Int
    public let snap: Int
    public let presets: [String: [Int]]
    public let stackRow: Int
    public let stackEntry: StackEntrySpec
    public let canvasEntry: CanvasEntrySpec
    public let slotMax: Int
    public let slotEntry: SlotEntrySpec
    public let tabsEntry: TabsEntrySpec
    public let surfaces: [String: Surface]
    public let contextTypes: [String: [String: String]]
    public let providers: [String: Provider]
    public let packageProvider: PackageProviderRules
    public let views: [String: ViewSpec]
    public let sourceKinds: [String]
    public let sources: [String: SourceSpec]
    public let formats: Formats
    public let inputTypes: [String: InputTypeSpec]
    public let optionSources: [String: OptionSourceSpec]
    public let entryOverrides: [String: FieldSpec]

    enum CodingKeys: String, CodingKey {
        case engine, layouts, unit, snap, presets, surfaces, providers, views, sources, formats
        case contextTypes = "context_types"
        case sourceKinds = "source_kinds"
        case stackRow = "stack_row"
        case stackEntry = "stack_entry"
        case canvasEntry = "canvas_entry"
        case slotMax = "slot_max"
        case slotEntry = "slot_entry"
        case tabsEntry = "tabs_entry"
        case packageProvider = "package_provider"
        case inputTypes = "input_types"
        case optionSources = "option_sources"
        case entryOverrides = "entry_overrides"
    }

    /// Keeps only the names an option source's fixed list allows, so the app
    /// never offers or places a value the CLI would leave out.
    public func allowed(_ names: [String], from source: String) -> [String] {
        guard let values = optionSources[source]?.values else { return names }
        return names.filter(values.contains)
    }

    public static let presetOrder = ["small", "medium", "large", "wide", "tall"]

    public func presetCells(_ name: String) -> (columns: Int, rows: Int)? {
        guard let cells = presets[name], cells.count == 2 else { return nil }
        return (cells[0], cells[1])
    }

    public func minimumInterval(for provider: String) -> TimeInterval? {
        providers[provider].flatMap { GoDuration.seconds($0.minEvery) }
    }

    public var packageProviderFloor: TimeInterval {
        GoDuration.seconds(packageProvider.minEvery) ?? 5
    }

    public func viewGrows(_ kind: String) -> Bool {
        views[kind]?.grows ?? false
    }

    public func layout(of surface: String) -> String {
        surfaces[surface]?.layout ?? "stack"
    }

    public var slotFloor: TimeInterval {
        GoDuration.seconds(slotEntry.minEvery) ?? 30
    }

    public func requiredContext(ofProvider name: String) -> Set<String> {
        Set((providers[name]?.context ?? [:]).filter { $0.value == "required" }.keys)
    }

    public func view(_ kind: String, accepts provider: String) -> Bool {
        views[kind]?.accepts.contains(provider) ?? false
    }

    public func minimumInterval(forSource kind: String) -> TimeInterval? {
        sources[kind]?.minEvery.flatMap(GoDuration.seconds)
    }

    public func needsApproval(_ kind: String) -> Bool {
        sources[kind]?.approval ?? false
    }

    /// A source's output token (a parse value, or a provider's name), or
    /// `kind:<source kind>` for a view that takes anything of that kind.
    public func view(_ kind: String, accepts token: String?, sourceKind: String) -> Bool {
        guard let accepts = views[kind]?.accepts else { return false }
        if let token, accepts.contains(token) { return true }
        return accepts.contains("kind:" + sourceKind)
    }
}

extension WidgetContract {
    public static let current = engine17

    private static let target = FieldSpec(type: "target", defaultValue: .string("local"))
    private static let timeout = FieldSpec(type: "duration", defaultValue: .string("30s"), max: .string("10m"))

    /// What a control view runs on a press: a command source's own fields,
    /// without a schedule, a script or a way to read its output.
    private static let actionFields: [String: FieldSpec] = [
        "run": FieldSpec(type: "string", required: true),
        "args": FieldSpec(type: "list"),
        "shell": FieldSpec(type: "bool", defaultValue: .bool(false)),
        "target": target,
        "timeout": timeout,
    ]
    private static let action = FieldSpec(type: "object", required: true, fields: actionFields)
    private static let numberFormat = FieldSpec(
        type: "enum", defaultValue: .string("plain"), values: ["plain", "percent", "bytes", "duration"])
    /// One button of a grid: what a press runs, and how its tile looks.
    private static let gridButton = actionFields.merging([
        "label": FieldSpec(type: "string", required: true),
        "icon": FieldSpec(type: "string"),
        "hold": FieldSpec(type: "bool", defaultValue: .bool(false)),
    ]) { _, added in added }

    /// One option of a select: what choosing it runs, its words, and what
    /// the state reads while it is the current one.
    private static let selectOption = actionFields.merging([
        "label": FieldSpec(type: "string", required: true),
        "value": FieldSpec(type: "string"),
    ]) { _, added in added }

    public static let engine17 = WidgetContract(
        engine: "1.10",
        layouts: ["canvas", "stack", "slot", "tabs"],
        unit: 80,
        snap: 8,
        presets: ["small": [2, 2], "medium": [4, 2], "large": [4, 4], "wide": [8, 2], "tall": [2, 4]],
        stackRow: 40,
        stackEntry: StackEntrySpec(forbids: ["frame", "z"], size: "preset | auto", collapsed: "bool"),
        canvasEntry: CanvasEntrySpec(
            size: "preset | custom | auto", frame: "x, y, w, h; h left out with size auto"),
        slotMax: 3,
        slotEntry: SlotEntrySpec(
            forbids: ["frame", "size", "collapsed", "z", "minimized"],
            views: ["text", "number", "status", "app.brand"], textMax: 24, minEvery: "30s"),
        tabsEntry: TabsEntrySpec(forbids: ["frame", "z", "minimized", "collapsed"], ignores: ["size"]),
        surfaces: [
            "home": Surface(layout: "canvas", status: "available", context: [:]),
            "sidebar": Surface(
                layout: "stack", status: "available",
                context: ["selected": ContextSlot(type: "workspace", presence: "optional")]),
            "context-sidebar": Surface(
                layout: "stack", status: "available",
                context: [
                    "machine": ContextSlot(type: "machine", presence: "always"),
                    "session": ContextSlot(type: "session", presence: "always"),
                    "workspace": ContextSlot(type: "workspace", presence: "optional"),
                    "path": ContextSlot(type: "path", presence: "optional"),
                    "repo": ContextSlot(type: "repo", presence: "optional"),
                    "branch": ContextSlot(type: "string", presence: "optional"),
                    "harness": ContextSlot(type: "string", presence: "optional"),
                ]),
            "menubar": Surface(layout: "slot", status: "available", context: [:]),
            "menubar-panel": Surface(layout: "tabs", status: "available", context: [:]),
        ],
        contextTypes: [
            "machine": ["name": "string"],
            "workspace": ["name": "string", "machine": "machine", "user": "string", "path": "path"],
            "session": ["name": "string", "kind": "string", "harness": "string?"],
            "repo": ["owner": "string", "name": "string"],
            "path": [:],
            "string": [:],
        ],
        providers: [
            "app/clock": Provider(
                args: [:], minEvery: "5s", returns: ["time": "string", "date": "string", "host": "string"]),
            "app/summary": Provider(
                args: [:], minEvery: "5s",
                returns: ["sessions": "int", "harness_sessions": "int", "workspaces": "int"]),
            "app/machines": Provider(
                args: ["machines": ProviderArg(type: "list", required: false)], minEvery: "5s",
                returns: ["list": "machine_stats"]),
            "app/harness-usage": Provider(
                args: ["harness": ProviderArg(type: "string", required: true)], minEvery: "5s",
                returns: ["harness": "string", "windows": "list", "error": "string?"]),
            "app/workspaces": Provider(args: [:], minEvery: "5s", returns: ["workspaces": "workspace_sessions"]),
            "app/session-context": Provider(
                args: [:], minEvery: "5s",
                returns: [
                    "cwd": "path", "harness": "string?", "plan": "plan?", "prs": "list",
                    "links": "list", "agents": "list", "monitors": "list", "shells": "list",
                ],
                context: ["session": "required"]),
            "app/shortcuts": Provider(
                args: [:], minEvery: "5s", returns: ["shortcuts": "list"], context: ["session": "required"]),
            "app/publish-port": Provider(args: [:], minEvery: "5s", returns: ["available": "bool"]),
            "app/session-ask": Provider(
                args: [:], minEvery: "5s", returns: ["chat": "object?", "messages": "list"],
                context: ["session": "required"]),
            "app/brand": Provider(args: [:], minEvery: "5s", returns: ["mark": "string"]),
            "app/open-pull-requests": Provider(args: [:], minEvery: "5s", returns: ["count": "number"]),
            "app/pull-requests-panel": Provider(
                args: [:], minEvery: "5s", returns: ["pull_requests": "list", "owners": "list", "error": "string?"]),
            "app/usage-panel": Provider(args: [:], minEvery: "5s", returns: ["harnesses": "list"]),
            "app/agent-approvals": Provider(args: [:], minEvery: "5s", returns: ["waiting": "list"]),
            "app/agent-sessions": Provider(args: [:], minEvery: "5s", returns: ["sessions": "list"]),
            "app/agent-usage-summary": Provider(args: [:], minEvery: "5s", returns: ["today": "number", "week": "number", "harnesses": "list", "models": "list"]),
            "app/scheduled-tasks": Provider(args: [:], minEvery: "5s", returns: ["tasks": "list", "error": "string?"]),
            "app/quick-prompt": Provider(args: [:], minEvery: "5s", returns: ["chat": "object?"]),
            "app/pull-request-checks": Provider(
                args: [:], minEvery: "5s", returns: ["pull_requests": "list", "error": "string?"]),
        ],
        packageProvider: PackageProviderRules(
            name: "<package>/<command>", reserved: ["app"], minEvery: "5s",
            returns: ["string", "number", "bool", "list", "object"], optional: "?", targets: ["machine", "workspace"],
            output: "json", with: "--<key> <value> after the command, keys sorted", approval: "third-party",
            trust: ["official", "local", "third-party"]),
        views: PainelViews.adding(to: [
            "app.clock": ViewSpec(accepts: ["app/clock"]),
            "app.summary": ViewSpec(accepts: ["app/summary"], grows: true),
            "app.machines": ViewSpec(accepts: ["app/machines"], grows: true),
            "app.harness-usage": ViewSpec(accepts: ["app/harness-usage"], grows: true),
            "app.workspaces": ViewSpec(accepts: ["app/workspaces"], layouts: ["stack"], grows: true),
            "app.shortcuts": ViewSpec(accepts: ["app/shortcuts"], layouts: ["stack"], grows: true),
            "app.publish-port": ViewSpec(accepts: ["app/publish-port"], layouts: ["stack"], grows: true),
            "app.monitors": ViewSpec(accepts: ["app/session-context"], layouts: ["stack"], grows: true),
            "app.shells": ViewSpec(accepts: ["app/session-context"], layouts: ["stack"], grows: true),
            "app.sub-agents": ViewSpec(accepts: ["app/session-context"], layouts: ["stack"], grows: true),
            "app.todo": ViewSpec(accepts: ["app/session-context"], layouts: ["stack"], grows: true),
            "app.pull-requests": ViewSpec(accepts: ["app/session-context"], layouts: ["stack"], grows: true),
            "app.links": ViewSpec(accepts: ["app/session-context"], layouts: ["stack"], grows: true),
            "app.ask": ViewSpec(accepts: ["app/session-ask"], layouts: ["stack"], grows: true),
            "app.brand": ViewSpec(accepts: ["app/brand"], layouts: ["slot"]),
            "app.pull-requests-panel": ViewSpec(accepts: ["app/pull-requests-panel"], layouts: ["tabs", "canvas", "stack"]),
            "app.usage-panel": ViewSpec(accepts: ["app/usage-panel"], layouts: ["tabs"]),
            "app.agent-approvals": ViewSpec(accepts: ["app/agent-approvals"], layouts: ["canvas"], grows: true),
            "app.agent-sessions": ViewSpec(accepts: ["app/agent-sessions"], layouts: ["canvas"], grows: true),
            "app.agent-usage-summary": ViewSpec(accepts: ["app/agent-usage-summary"], layouts: ["canvas"]),
            "app.scheduled-tasks": ViewSpec(accepts: ["app/scheduled-tasks"], layouts: ["canvas"], grows: true),
            "app.quick-prompt": ViewSpec(accepts: ["app/quick-prompt"], layouts: ["canvas"]),
            "app.pull-request-checks": ViewSpec(accepts: ["app/pull-request-checks"], layouts: ["canvas"], grows: true),
            "text": ViewSpec(accepts: ["text", "lines", "ansi"], fields: [
                "wrap": FieldSpec(type: "bool", defaultValue: .bool(true)),
                "tail": FieldSpec(type: "int", min: .int(1), max: .int(2000)),
            ], grows: true),
            "number": ViewSpec(accepts: ["number", "json", "app/open-pull-requests"], fields: [
                "value": FieldSpec(type: "template"),
                "unit": FieldSpec(type: "string"),
                "format": numberFormat,
                "hide_zero": FieldSpec(type: "bool", defaultValue: .bool(false)),
            ], grows: true),
            "gauge": ViewSpec(accepts: ["number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "min": FieldSpec(type: "number", defaultValue: .int(0)),
                "max": FieldSpec(type: "number", defaultValue: .int(100)),
                "unit": FieldSpec(type: "string"),
                "warn": FieldSpec(type: "number"),
                "crit": FieldSpec(type: "number"),
            ]),
            "status": ViewSpec(accepts: ["status", "number", "json", "text"], fields: [
                "value": FieldSpec(type: "template"),
                "ok": FieldSpec(type: "rule"),
                "warn": FieldSpec(type: "rule"),
            ], grows: true),
            "list": ViewSpec(accepts: ["lines", "json"], fields: [
                "item": FieldSpec(type: "object", fields: [
                    "title": FieldSpec(type: "template", defaultValue: .string("{{item}}")),
                    "subtitle": FieldSpec(type: "template"),
                    "status": FieldSpec(type: "template"),
                    "link": FieldSpec(type: "template"),
                ]),
            ], grows: true),
            "sparkline": ViewSpec(accepts: ["number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "unit": FieldSpec(type: "string"),
                "max": FieldSpec(type: "number"),
            ]),
            "stat": ViewSpec(accepts: ["number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "unit": FieldSpec(type: "string"),
                "format": numberFormat,
                "window": FieldSpec(type: "duration", defaultValue: .string("1h"), min: .string("1m"), max: .string("24h")),
                "good": FieldSpec(type: "enum", defaultValue: .string("up"), values: ["up", "down", "none"]),
                "warn": FieldSpec(type: "number"),
                "crit": FieldSpec(type: "number"),
            ]),
            "progress": ViewSpec(accepts: ["number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "goal": FieldSpec(type: "amount", defaultValue: .int(100)),
                "unit": FieldSpec(type: "string"),
                "format": numberFormat,
                "warn": FieldSpec(type: "number"),
                "crit": FieldSpec(type: "number"),
            ]),
            "uptime": ViewSpec(accepts: ["status", "number", "json", "text"], fields: [
                "value": FieldSpec(type: "template"),
                "ok": FieldSpec(type: "rule"),
                "warn": FieldSpec(type: "rule"),
                "window": FieldSpec(type: "duration", defaultValue: .string("24h"), min: .string("10m"), max: .string("168h")),
                "slices": FieldSpec(type: "int", defaultValue: .int(48), min: .int(4), max: .int(120)),
            ], grows: true),
            "grid": ViewSpec(accepts: ["json"], fields: [
                "items": FieldSpec(type: "template"),
                "name": FieldSpec(type: "template", defaultValue: .string("{{item.name}}")),
                "state": FieldSpec(type: "template", defaultValue: .string("{{item.state}}")),
                "ok": FieldSpec(type: "rule"),
                "warn": FieldSpec(type: "rule"),
            ]),
            "top": ViewSpec(accepts: ["json"], fields: [
                "items": FieldSpec(type: "template"),
                "name": FieldSpec(type: "template", defaultValue: .string("{{item.name}}")),
                "value": FieldSpec(type: "template", required: true),
                "limit": FieldSpec(type: "int", defaultValue: .int(5), min: .int(1), max: .int(50)),
                "sort": FieldSpec(type: "enum", defaultValue: .string("desc"), values: ["desc", "asc", "none"]),
                "unit": FieldSpec(type: "string"),
                "format": numberFormat,
                "max": FieldSpec(type: "number"),
                "warn": FieldSpec(type: "number"),
                "crit": FieldSpec(type: "number"),
            ], grows: true),
            "timeseries": ViewSpec(accepts: ["number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "unit": FieldSpec(type: "string"),
                "format": numberFormat,
                "range": FieldSpec(type: "enum", defaultValue: .string("1h"), values: ["1h", "24h", "7d"]),
            ]),
            "heatmap": ViewSpec(accepts: ["json"], fields: [
                "items": FieldSpec(type: "template"),
                "date": FieldSpec(type: "template", defaultValue: .string("{{item.date}}")),
                "value": FieldSpec(type: "template", defaultValue: .string("{{item.value}}")),
                "unit": FieldSpec(type: "string"),
                "format": numberFormat,
            ]),
            "log": ViewSpec(accepts: ["text", "lines", "ansi"], fields: [
                "pattern": FieldSpec(type: "string"),
                "ignore_case": FieldSpec(type: "bool", defaultValue: .bool(false)),
                "tail": FieldSpec(type: "int", defaultValue: .int(200), min: .int(1), max: .int(2000)),
            ]),
            "markdown": ViewSpec(accepts: ["text"], grows: true),
            "web": ViewSpec(accepts: ["kind:url"], fields: [
                "border": FieldSpec(type: "bool", defaultValue: .bool(true)),
                "zoom": FieldSpec(type: "number", defaultValue: .int(1), min: .double(0.5), max: .int(2)),
            ]),
            "terminal": ViewSpec(accepts: ["ansi", "text", "kind:session"], fields: [
                "tail": FieldSpec(type: "int", min: .int(1), max: .int(2000)),
            ]),
            "button": ViewSpec(accepts: ["kind:command"], fields: [
                "hold": FieldSpec(type: "bool", defaultValue: .bool(false)),
                "icon": FieldSpec(type: "string"),
                "label": FieldSpec(type: "string"),
            ]),
            "toggle": ViewSpec(accepts: ["text", "number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "is_on": FieldSpec(type: "rule"),
                "icon": FieldSpec(type: "string"),
                "label": FieldSpec(type: "string"),
                "turn_on": action,
                "turn_off": action,
            ]),
            "buttons": ViewSpec(accepts: ["kind:none"], fields: [
                "buttons": FieldSpec(type: "list", required: true, min: .int(1), max: .int(12), fields: gridButton),
                "columns": FieldSpec(type: "int", min: .int(1), max: .int(6)),
            ]),
            "launcher": ViewSpec(accepts: ["kind:none"], fields: [
                "icon": FieldSpec(type: "string"),
                "label": FieldSpec(type: "string"),
                "url": FieldSpec(type: "url"),
                "workspace": FieldSpec(type: "string"),
                "session": FieldSpec(type: "string"),
            ]),
            "slider": ViewSpec(accepts: ["text", "number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "min": FieldSpec(type: "number", defaultValue: .int(0)),
                "max": FieldSpec(type: "number", defaultValue: .int(100)),
                "step": FieldSpec(type: "number", defaultValue: .int(1)),
                "unit": FieldSpec(type: "string"),
                "icon": FieldSpec(type: "string"),
                "label": FieldSpec(type: "string"),
                "set": action,
            ]),
            "select": ViewSpec(accepts: ["text", "number", "json"], fields: [
                "value": FieldSpec(type: "template"),
                "icon": FieldSpec(type: "string"),
                "label": FieldSpec(type: "string"),
                "options": FieldSpec(type: "list", required: true, min: .int(2), max: .int(12), fields: selectOption),
            ]),
        ]),
        sourceKinds: ["provider", "command", "url", "prompt", "session", "none"],
        sources: [
            "provider": SourceSpec(minEvery: nil, approval: false, fields: [
                "name": FieldSpec(type: "provider", required: true),
                "with": FieldSpec(type: "args"),
                "every": FieldSpec(type: "every", required: true),
                "target": FieldSpec(type: "target"),
                "timeout": timeout,
            ]),
            "command": SourceSpec(minEvery: "5s", approval: true, fields: [
                "run": FieldSpec(type: "string"),
                "script": FieldSpec(type: "path"),
                "args": FieldSpec(type: "list"),
                "shell": FieldSpec(type: "bool", defaultValue: .bool(false)),
                "target": target,
                "every": FieldSpec(type: "every"),
                "timeout": timeout,
                "mode": FieldSpec(type: "enum", defaultValue: .string("poll"), values: ["poll", "stream"]),
                "keep": FieldSpec(type: "int", defaultValue: .int(200), min: .int(1), max: .int(2000)),
                "parse": FieldSpec(
                    type: "enum", defaultValue: .string("text"), values: ["text", "lines", "number", "json", "ansi"]),
            ]),
            "url": SourceSpec(minEvery: "5s", approval: false, fields: [
                "url": FieldSpec(type: "url", required: true),
                "every": FieldSpec(type: "every", required: true),
                "timeout": timeout,
                "parse": FieldSpec(type: "enum", defaultValue: .string("status"), values: ["status", "text", "json"]),
            ]),
            "prompt": SourceSpec(minEvery: "5m", approval: true, fields: [
                "harness": FieldSpec(type: "enum", required: true, values: ["claude", "codex"]),
                "permission_mode": FieldSpec(
                    type: "enum-by-harness",
                    byHarness: [
                        "claude": ["manual", "dontAsk", "plan", "acceptEdits", "auto", "bypassPermissions"],
                        "codex": [
                            "read-only", "workspace-write", "danger-full-access", "approve-for-me",
                            "dangerously-bypass-approvals-and-sandbox",
                        ],
                    ],
                    dangerous: ["bypassPermissions", "danger-full-access", "dangerously-bypass-approvals-and-sandbox"]),
                "prompt": FieldSpec(type: "string", required: true),
                "target": target,
                "every": FieldSpec(type: "every", defaultValue: .string("manual")),
                "timeout": FieldSpec(type: "duration", defaultValue: .string("5m"), max: .string("10m")),
            ]),
            "session": SourceSpec(minEvery: "2s", approval: true, fields: [
                "target": target,
                "session": FieldSpec(type: "string", required: true),
                "every": FieldSpec(type: "every", required: true),
            ]),
            "none": SourceSpec(minEvery: nil, approval: false, fields: [:]),
        ],
        formats: Formats(widget: 1, board: 1),
        inputTypes: [
            "string": InputTypeSpec(with: "string"),
            "number": InputTypeSpec(with: "number"),
            "boolean": InputTypeSpec(with: "bool"),
            "choice": InputTypeSpec(
                fields: [
                    "from": FieldSpec(type: "enum", required: true, values: ["harnesses", "machines", "workspaces"]),
                    "many": FieldSpec(type: "bool", defaultValue: .bool(false)),
                ],
                with: "string, or a list of strings when many"),
        ],
        optionSources: [
            "harnesses": OptionSourceSpec(values: ["claude", "codex"]),
            "machines": OptionSourceSpec(config: "machines"),
            "workspaces": OptionSourceSpec(config: "workspaces"),
        ],
        entryOverrides: ["title": FieldSpec(type: "string"), "every": FieldSpec(type: "every")])
}
