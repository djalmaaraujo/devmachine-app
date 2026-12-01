import Foundation

/// Reads a widget's source with the rules the CLI validator also applies,
/// so the app never runs something the CLI would have refused.
public enum WidgetSourceReader {
    /// Go's `\s` is ASCII only, and Go matches runes, not grapheme clusters.
    static var templatePattern: Regex<(Substring, Substring)> {
        /\{\{[\t\n\f\r ]*([^}]*?)[\t\n\f\r ]*\}\}/.matchingSemantics(.unicodeScalar)
    }
    static var referencePattern: Regex<(Substring, Substring, Substring)> {
        /(inputs|context)\.([a-z][a-z0-9_-]*)/.matchingSemantics(.unicodeScalar)
    }
    static var listReferencePattern: Regex<Substring> {
        /item(?:\.[A-Za-z0-9_-]+)*/.matchingSemantics(.unicodeScalar)
    }

    public static func read(
        _ value: WidgetValue, scope: WidgetScope, contract: WidgetContract = .current,
        packageProviders: PackageProviderIndex = .unknown
    ) throws -> WidgetSource {
        guard let fields = value.object else {
            throw WidgetSpecProblem([], "source must be a mapping with a kind")
        }
        let kinds = contract.sourceKinds.joined(separator: ", ")
        guard let kind = fields["kind"]?.string, !kind.isEmpty else {
            throw WidgetSpecProblem(["kind"], "every widget needs source.kind: it is one of \(kinds)")
        }
        guard contract.sourceKinds.contains(kind), let spec = contract.sources[kind] else {
            throw WidgetSpecProblem(["kind"], "source.kind \"\(kind)\" is not one of \(kinds)")
        }
        for key in fields.keys.sorted() where key != "kind" && spec.fields[key] == nil {
            throw WidgetSpecProblem([key], "source.\(key) is not a field of a \(kind) source")
        }
        try checkTemplates(fields.filter { $0.key != "script" && $0.key != "name" }, path: [], scope: scope)
        let reader = Fields(fields: fields, spec: spec, kind: kind, contract: contract)
        switch kind {
        case "provider": return try reader.provider(index: packageProviders)
        case "command": return .command(try reader.command(scope: scope))
        case "url": return .url(try reader.url())
        case "prompt": return .prompt(try reader.prompt())
        case "none": return .none
        default: return .session(try reader.session())
        }
    }

    /// One command a control view runs on a press, read with the rules of a
    /// command source. It has no schedule, no script and no parse: it runs
    /// when pressed, and only whether it worked is shown. `label` names it in
    /// a problem, such as `view.turn_on`.
    static func readAction(
        _ value: WidgetValue, at path: [String], label: String, scope: WidgetScope, contract: WidgetContract,
        allowed: [String: WidgetContract.FieldSpec]
    ) throws -> CommandSource {
        guard let fields = value.object else {
            throw WidgetSpecProblem(path, "\(label) must be a mapping with run, the program or shell line it runs")
        }
        let names = allowed.keys.sorted().joined(separator: ", ")
        for key in fields.keys.sorted() where allowed[key] == nil {
            throw WidgetSpecProblem(path + [key], "\(label).\(key) is not a field of what a press runs: it takes \(names)")
        }
        guard let spec = contract.sources["command"] else {
            throw WidgetSpecProblem(path, "\(label): this app has no command source")
        }
        do {
            try checkTemplates(fields, path: [], scope: scope)
            var whole = fields
            whole["every"] = .string("manual")
            let reader = Fields(fields: whole, spec: spec, kind: "command", contract: contract)
            guard try reader.text("run") != nil else {
                throw WidgetSpecProblem(["run"], "\(label) needs run: the program or shell line it runs")
            }
            return try reader.command(scope: scope)
        } catch let problem as WidgetSpecProblem {
            throw WidgetSpecProblem(path + problem.path, problem.message.replacingOccurrences(of: "source.", with: label + "."))
        }
    }

    /// The CLI's message for the first template in `text` it refuses, or nil.
    static func templateProblem(in text: String, label: String, scope: WidgetScope) -> String? {
        for match in text.matches(of: templatePattern) {
            let template = String(match.0)
            if match.1.wholeMatch(of: listReferencePattern) != nil {
                return "template \(template) in \(label): item only works inside a list view's item"
            }
            guard let reference = match.1.wholeMatch(of: referencePattern) else {
                return "template \(template) in \(label) names neither inputs.<name> nor context.<name>"
            }
            let name = String(reference.2)
            if reference.1 == "inputs" {
                guard let inputs = scope.inputs else {
                    return "template \(template) in \(label): a widget written in a board has no inputs"
                }
                if !inputs.contains(name) { return "template \(template) in \(label) needs inputs.\(name)" }
            } else if !scope.contextKeys.contains(name) {
                return "template \(template) in \(label) needs context.\(name) to be declared"
            }
        }
        return nil
    }

    private static func label(_ path: [String]) -> String {
        path.reduce("source") { label, part in
            Int(part) != nil ? "\(label)[\(part)]" : "\(label).\(part)"
        }
    }

    private static func checkTemplates(_ fields: [String: WidgetValue], path: [String], scope: WidgetScope) throws {
        for key in fields.keys.sorted() {
            try checkTemplates(in: fields[key] ?? .null, path: path + [key], scope: scope)
        }
    }

    private static func checkTemplates(in value: WidgetValue, path: [String], scope: WidgetScope) throws {
        switch value {
        case let .string(text):
            if let problem = templateProblem(in: text, label: label(path), scope: scope) {
                throw WidgetSpecProblem(path, problem)
            }
        case let .list(items):
            for (index, item) in items.enumerated() {
                try checkTemplates(in: item, path: path + [String(index)], scope: scope)
            }
        case let .object(fields):
            try checkTemplates(fields, path: path, scope: scope)
        default:
            break
        }
    }

    private struct Fields {
        let fields: [String: WidgetValue]
        let spec: WidgetContract.SourceSpec
        let kind: String
        let contract: WidgetContract

        /// The CLI decodes into Go fields, so an empty or null value is the
        /// same as a field not written.
        func given(_ key: String) -> WidgetValue? {
            switch fields[key] {
            case nil, .null?, .string("")?: return nil
            case let value?: return value
            }
        }

        func text(_ key: String) throws -> String? {
            guard let value = given(key) else { return nil }
            guard let text = Self.scalar(value) else { throw WidgetSpecProblem([key], "source.\(key) must be text") }
            return text
        }

        static func scalar(_ value: WidgetValue) -> String? {
            switch value {
            case .string, .int, .double, .bool, .null: return value.text
            case .list, .object: return nil
            }
        }

        func required(_ key: String) throws -> String {
            guard let value = try text(key), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw WidgetSpecProblem([key], "a \(kind) source needs source.\(key)")
            }
            return value
        }

        func bool(_ key: String) throws -> Bool {
            guard let value = given(key) else { return spec.fields[key]?.defaultValue?.bool ?? false }
            guard let flag = value.bool else { throw WidgetSpecProblem([key], "source.\(key) must be true or false") }
            return flag
        }

        func choice(_ key: String) throws -> String {
            let allowed = spec.fields[key]?.values ?? []
            guard let value = try text(key) ?? spec.fields[key]?.defaultValue?.string else {
                throw WidgetSpecProblem([key], "a \(kind) source needs source.\(key): \(allowed.joined(separator: ", "))")
            }
            guard allowed.contains(value) else {
                throw WidgetSpecProblem([key], "source.\(key) \"\(value)\" is one of \(allowed.joined(separator: ", "))")
            }
            return value
        }

        func list(_ key: String) throws -> [String] {
            guard let value = given(key) else { return [] }
            guard let items = value.list else { throw WidgetSpecProblem([key], "source.\(key) must be a list") }
            return try items.enumerated().map { index, item in
                guard let text = Self.scalar(item) else {
                    throw WidgetSpecProblem([key, String(index)], "source.\(key)[\(index)] must be one value")
                }
                return text
            }
        }

        func every(required: Bool) throws -> WidgetEvery {
            let minimum = contract.sources[kind]?.minEvery
            guard let text = try text("every") ?? spec.fields["every"]?.defaultValue?.string else {
                guard !required else {
                    let floor = minimum.map { ", at least \($0)," } ?? ""
                    throw WidgetSpecProblem(["every"], "a \(kind) source needs source.every\(floor) or manual")
                }
                return .manual
            }
            if text == "manual" { return .manual }
            guard let seconds = GoDuration.seconds(text) else {
                throw WidgetSpecProblem(["every"], "source.every \"\(text)\" is a duration such as 60s, or manual")
            }
            let floor = minimum.flatMap(GoDuration.seconds) ?? 0
            if seconds < floor {
                throw WidgetSpecProblem(["every"], "source.every \(text) is below the \(kind) minimum of \(minimum ?? "")")
            }
            return .interval(seconds)
        }

        func timeout() throws -> TimeInterval {
            let field = spec.fields["timeout"]
            let text = try text("timeout") ?? field?.defaultValue?.string ?? "30s"
            guard let seconds = GoDuration.seconds(text) else {
                throw WidgetSpecProblem(["timeout"], "source.timeout \"\(text)\" is not a duration: write it like 30s or 5m")
            }
            guard seconds > 0 else { throw WidgetSpecProblem(["timeout"], "source.timeout \(text) must be above zero") }
            if let maxText = field?.max?.string, let max = GoDuration.seconds(maxText), seconds > max {
                throw WidgetSpecProblem(["timeout"], "source.timeout \(text) is above the \(maxText) maximum")
            }
            return seconds
        }

        func target() throws -> WidgetTarget {
            let help = "write local, {machine: <name>} or {workspace: <name>}"
            guard let value = fields["target"], value != .null else { return .local }
            switch value {
            case .string("local"):
                return .local
            case let .object(object):
                var machine = ""
                var workspace = ""
                for key in object.keys.sorted() {
                    guard let name = object[key].flatMap(Self.scalar) else {
                        throw WidgetSpecProblem(["target"], "source.target: \(help)")
                    }
                    switch key {
                    case "machine": machine = name
                    case "workspace": workspace = name
                    default: throw WidgetSpecProblem(["target"], "source.target has an unknown key \"\(key)\": \(help)")
                    }
                }
                guard machine.isEmpty != workspace.isEmpty else {
                    throw WidgetSpecProblem(["target"], "source.target names one machine or one workspace: \(help)")
                }
                return machine.isEmpty ? .workspace(workspace) : .machine(machine)
            case .list:
                throw WidgetSpecProblem(["target"], "source.target: \(help)")
            default:
                throw WidgetSpecProblem(["target"], "source.target \"\(value.text)\": \(help)")
            }
        }

        func provider(index: PackageProviderIndex) throws -> WidgetSource {
            let name = try text("name") ?? ""
            if PackageProviderName.claims(name, reserved: contract.packageProvider.reserved) {
                return .packageProvider(try packageProvider(name: name, index: index))
            }
            guard let provider = contract.providers[name] else {
                let known = contract.providers.keys.sorted().joined(separator: ", ")
                throw WidgetSpecProblem(
                    ["name"], "source.name \"\(name)\" is not a provider engine \(contract.engine) knows: \(known)")
            }
            if given("target") != nil {
                throw WidgetSpecProblem(["target"], "source.target: \(name) is the app's own data, so it takes no target")
            }
            if given("timeout") != nil {
                throw WidgetSpecProblem(["timeout"], "source.timeout: \(name) is the app's own data, so it takes no timeout")
            }
            var with: [String: String] = [:]
            if let value = given("with") {
                guard let arguments = value.object else {
                    throw WidgetSpecProblem(["with"], "source.with is a mapping of argument names to values")
                }
                for key in arguments.keys.sorted() {
                    guard provider.args[key] != nil else {
                        throw WidgetSpecProblem(["with", key], "source.with.\(key) is not an argument of \(name)")
                    }
                    guard let text = arguments[key].flatMap(Self.scalar) else {
                        throw WidgetSpecProblem(["with", key], "source.with.\(key) must be one value")
                    }
                    with[key] = text
                }
            }
            for key in provider.args.keys.sorted() where provider.args[key]?.required == true && with[key] == nil {
                throw WidgetSpecProblem(["with"], "source.with.\(key) is required by \(name)")
            }
            guard let every = try text("every") else {
                throw WidgetSpecProblem(
                    ["every"], "every widget needs source.every, at least \(provider.minEvery) for \(name)")
            }
            guard let seconds = GoDuration.seconds(every) else {
                throw WidgetSpecProblem(["every"], "source.every \"\(every)\" is not a duration: write it like 60s or 5m")
            }
            if let minimum = GoDuration.seconds(provider.minEvery), seconds < minimum {
                throw WidgetSpecProblem(
                    ["every"], "source.every \(every) is below the \(name) minimum of \(provider.minEvery)")
            }
            return .provider(ProviderSource(name: name, with: with, every: every))
        }

        /// The CLI's checkPackageProvider, in its order: the name's shape, the
        /// package and its provider, the target, the flags, the timeout, every.
        func packageProvider(name: String, index: PackageProviderIndex) throws -> PackageProviderSource {
            guard PackageProviderName.parts(name) != nil else {
                throw WidgetSpecProblem(["name"], PackageProviderName.shapeProblem(name))
            }
            let spec = try index.spec(for: name)
            let minimum = spec?.minEvery ?? contract.packageProvider.minEvery
            guard given("target") != nil else {
                throw WidgetSpecProblem([], Self.machineOrWorkspace(name))
            }
            let target = try target()
            guard target != .local else { throw WidgetSpecProblem(["target"], Self.machineOrWorkspace(name)) }
            var with: [String: String] = [:]
            if let value = given("with") {
                guard let arguments = value.object else {
                    throw WidgetSpecProblem(["with"], "source.with is a mapping of flag names to values")
                }
                for key in arguments.keys.sorted() {
                    guard key.wholeMatch(of: ArgvBuilder.flagName) != nil else {
                        throw WidgetSpecProblem(
                            ["with", key],
                            "source.with.\(key): \(name) gets it as --\(key), so write the key in lower case letters, digits, "
                                + "dashes and underscores, starting with a letter")
                    }
                    guard let text = arguments[key].flatMap(Self.scalar) else {
                        throw WidgetSpecProblem(["with", key], "source.with.\(key) must be one value")
                    }
                    with[key] = text
                }
            }
            let timeout = try timeout()
            guard let every = try text("every") else {
                throw WidgetSpecProblem(["every"], "every widget needs source.every, at least \(minimum) for \(name), or manual")
            }
            let interval: WidgetEvery
            if every == "manual" {
                interval = .manual
            } else {
                guard let seconds = GoDuration.seconds(every) else {
                    throw WidgetSpecProblem(
                        ["every"], "source.every \"\(every)\" is neither a duration nor manual: write it like 60s, 5m or manual")
                }
                if let floor = GoDuration.seconds(minimum), seconds < floor {
                    throw WidgetSpecProblem(["every"], "source.every \(every) is below the \(name) minimum of \(minimum)")
                }
                interval = .interval(seconds)
            }
            return PackageProviderSource(
                name: name, with: with, target: target, every: interval, timeout: timeout, returns: spec?.returns ?? [:])
        }

        private static func machineOrWorkspace(_ name: String) -> String {
            "source.name \(name): a package provider runs on a machine or workspace: "
                + "write source.target: {machine: <name>} or {workspace: <name>}"
        }

        func command(scope: WidgetScope) throws -> CommandSource {
            let run = try text("run")
            let script = try text("script")
            switch (run, script) {
            case (.some, .some): throw WidgetSpecProblem(["script"], "a command source has run or script, not both")
            case (nil, nil): throw WidgetSpecProblem([], "a command source needs run or script")
            default: break
            }
            let shell = try bool("shell")
            let args = try list("args")
            if let refused = ArgvBuilder.refusal(CommandSource(
                run: run, script: script, args: args, shell: shell, target: .local, every: .manual, timeout: 0, mode: .poll,
                keep: 0, parse: .text)) {
                throw WidgetSpecProblem([refused.field], refused.message)
            }
            if let run, !shell, Self.hasSpaceOutsideTemplates(run) {
                throw WidgetSpecProblem(
                    ["run"],
                    "source.run \"\(run)\" has spaces: put each argument in source.args, or set shell: true to run it as a shell line")
            }
            if let run, !shell { try checkProgramWord(run) }
            if let script { try checkScript(script, scope: scope) }
            let mode = CommandMode(rawValue: try choice("mode")) ?? .poll
            let parse = ParseMode(rawValue: try choice("parse")) ?? .text
            var keep = spec.fields["keep"]?.defaultValue?.number.map(Int.init) ?? 200
            if let value = given("keep"), value.number != 0 {
                guard mode == .stream else { throw WidgetSpecProblem(["keep"], "source.keep is only for mode: stream") }
                guard let number = value.number, number == number.rounded(), (1...2000).contains(Int(number)) else {
                    throw WidgetSpecProblem(["keep"], "source.keep \(value.text) is outside 1 to 2000 lines")
                }
                keep = Int(number)
            }
            let every: WidgetEvery
            let timeout: TimeInterval
            if mode == .stream {
                if given("every") != nil {
                    throw WidgetSpecProblem(["every"], "a stream runs while the widget is on screen: remove source.every")
                }
                if given("timeout") != nil {
                    throw WidgetSpecProblem(["timeout"], "a stream has no timeout: remove source.timeout")
                }
                guard [.text, .lines, .ansi].contains(parse) else {
                    throw WidgetSpecProblem(["parse"], "a stream reads text, lines or ansi, not \(parse.rawValue)")
                }
                every = .continuous
                timeout = 0
            } else {
                every = try self.every(required: true)
                timeout = try self.timeout()
            }
            return CommandSource(
                run: run, script: script, args: args, shell: shell, target: try target(), every: every,
                timeout: timeout, mode: mode, keep: keep, parse: parse)
        }

        private func checkProgramWord(_ run: String) throws {
            let program = run.replacing(WidgetSourceReader.templatePattern, with: "x")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if program.hasPrefix("-") {
                throw WidgetSpecProblem(
                    ["run"],
                    "source.run \"\(run)\" starts with -: a program name never does — name the program, and put options in source.args")
            }
            if program.contains("=") {
                throw WidgetSpecProblem(
                    ["run"],
                    "source.run \"\(run)\" has =: it reads as a variable to set, not a program — name the program, or set shell: true")
            }
        }

        private func checkScript(_ script: String, scope: WidgetScope) throws {
            if script.contains(WidgetSourceReader.templatePattern) {
                throw WidgetSpecProblem(["script"], "source.script cannot hold a template: it names one file")
            }
            switch scope {
            case .inline:
                guard script.hasPrefix("/") else {
                    throw WidgetSpecProblem(
                        ["script"], "source.script \"\(script)\": a widget written in a board names an absolute path on the target")
                }
            case .package:
                guard !script.hasPrefix("/"), Self.staysInside(script) else {
                    throw WidgetSpecProblem(
                        ["script"],
                        "source.script \"\(script)\": a package widget names a file inside its package, relative to package.yml")
                }
            }
        }

        static func staysInside(_ relative: String) -> Bool {
            var depth = 0
            for part in relative.split(separator: "/") where part != "." {
                depth += part == ".." ? -1 : 1
                if depth < 0 { return false }
            }
            return depth > 0
        }

        static func hasSpaceOutsideTemplates(_ text: String) -> Bool {
            text.replacing(WidgetSourceReader.templatePattern, with: "x")
                .trimmingCharacters(in: .whitespacesAndNewlines).contains(where: \.isWhitespace)
        }

        func url() throws -> URLSource {
            let address = try required("url")
            guard address.hasPrefix("http://") || address.hasPrefix("https://") else {
                throw WidgetSpecProblem(["url"], "source.url \"\(address)\" starts with http:// or https://")
            }
            return URLSource(
                url: address, every: try every(required: true), timeout: try timeout(),
                parse: ParseMode(rawValue: try choice("parse")) ?? .status)
        }

        func prompt() throws -> PromptSource {
            let harness = try choice("harness")
            let question = try required("prompt")
            let place = try target()
            let schedule = try every(required: false)
            let limit = try timeout()
            return PromptSource(
                harness: PromptHarness(rawValue: harness) ?? .claude, prompt: question, target: place, every: schedule,
                timeout: limit, permissionMode: try permissionMode(harness: harness, every: schedule))
        }

        func permissionMode(harness: String, every: WidgetEvery) throws -> String? {
            guard let mode = try text("permission_mode") else { return nil }
            let modes = PermissionModes.names(for: harness, contract: contract)
            guard modes.contains(mode) else {
                throw WidgetSpecProblem(["permission_mode"], PermissionModes.listProblem(mode, harness: harness, modes: modes))
            }
            if PermissionModes.isDangerous(mode, contract: contract), case .interval = every {
                throw WidgetSpecProblem(["permission_mode"], PermissionModes.timerProblem(mode))
            }
            return mode
        }

        func session() throws -> SessionSource {
            SessionSource(target: try target(), session: try required("session"), every: try every(required: true))
        }
    }
}
