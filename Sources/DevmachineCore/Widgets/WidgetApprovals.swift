import CryptoKit
import Foundation

/// What an approval is about: only what runs and where, so a change of
/// frequency keeps it and any change of the command asks again.
public enum ApprovalSubject {
    /// A shell line reads its values from the environment, so those values
    /// are part of what runs and a changed one asks again.
    public static func hash(_ source: WidgetSource, values: TemplateValues) throws -> String? {
        let filled = try subject(source, values: values)
        return hash(filled.source, environment: filled.environment)
    }

    /// The source with its templates filled and, for a shell line, the
    /// values it reads: what the hash covers and the card shows.
    static func subject(
        _ source: WidgetSource, values: TemplateValues
    ) throws -> (source: WidgetSource, environment: [String: String]) {
        let resolved = try source.resolved(with: values)
        guard case let .command(command) = source, command.shell else { return (resolved, [:]) }
        return (resolved, values.environment)
    }

    /// What the runner checks right before a run and what the card records a
    /// decision for: the same inputs and the same real context as the run.
    public static func hash(for resolved: ResolvedSource, context: [String: String]) throws -> String? {
        let values = resolved.values(context: context)
        let filled = try subject(resolved.source, values: values)
        return hash(
            filled.source, environment: filled.environment, packageCommit: resolved.packageCommit,
            view: try viewSubject(resolved.view, values: values))
    }

    /// What a control view adds to what runs. A button that must be held is
    /// part of it: a board edit that drops the hold from an approved
    /// button asks again.
    ///
    /// Every command a press can run is part of it too, filled the way the
    /// run fills it, so an edit to any of them asks again: an approval of a
    /// toggle is an approval of its state command, its on and its off.
    static func viewSubject(_ view: WidgetView, values: TemplateValues) throws -> [String: WidgetValue] {
        var fields: [String: WidgetValue] = [:]
        if view.family == ControlViews.button, view.hold { fields["hold"] = .bool(true) }
        if view.kind == ControlViews.slider {
            // The value a slider sends is not approved, so the range it is
            // clamped to has to be: widening it changes what can run.
            let range = SliderModel.Range(view)
            fields["range"] = .object(["min": .double(range.min), "max": .double(range.max), "step": .double(range.step)])
        }
        let actions = try filledActions(view, values: values)
        if !actions.isEmpty {
            fields["actions"] = .object(Dictionary(
                actions.map { item in
                    var command = commandFields(item.action.command, environment: item.environment)
                    if let label = item.action.label { command["label"] = .string(label) }
                    if item.action.hold { command["hold"] = .bool(true) }
                    return (item.action.key, .object(command))
                },
                uniquingKeysWith: { first, _ in first }))
        }
        return fields
    }

    /// A view's commands with their templates filled and, for a shell line,
    /// the values it reads: what the hash covers and the card shows.
    static func filledActions(
        _ view: WidgetView, values: TemplateValues
    ) throws -> [(action: ViewAction, environment: [String: String])] {
        try view.actions.map { action in
            guard case let .command(filled) = try WidgetSource.command(action.command).resolved(with: values) else {
                throw WidgetCommandError.nothingToRun
            }
            return (
                ViewAction(key: action.key, label: action.label, icon: action.icon, hold: action.hold, command: filled),
                action.command.shell ? values.environment : [:])
        }
    }

    private static func target(_ target: WidgetTarget) -> WidgetValue {
        switch target {
        case .local: return .string("local")
        case let .machine(name): return .object(["machine": .string(name)])
        case let .workspace(name): return .object(["workspace": .string(name)])
        }
    }

    /// What one command runs and where, without the `kind` a source adds.
    private static func commandFields(_ command: CommandSource, environment: [String: String]) -> [String: WidgetValue] {
        var fields: [String: WidgetValue] = [
            "args": .list(command.args.map(WidgetValue.string)), "shell": .bool(command.shell),
            "target": target(command.target),
        ]
        if let run = command.run { fields["run"] = .string(run) }
        if let script = command.script { fields["script"] = .string(script) }
        if !environment.isEmpty { fields["env"] = .object(environment.mapValues(WidgetValue.string)) }
        return fields
    }

    /// A third-party widget's subject carries its package's commit, so code
    /// that changed under an unchanged widget asks again.
    public static func canonicalJSON(
        _ source: WidgetSource, environment: [String: String] = [:], packageCommit: String? = nil,
        view: [String: WidgetValue] = [:]
    ) -> String? {
        var fields: [String: WidgetValue]
        switch source {
        case .provider, .url, .none:
            guard view["actions"] != nil else { return nil }
            fields = ["kind": .string(source.kind)]
        case let .command(command):
            fields = commandFields(command, environment: environment)
            fields["kind"] = .string("command")
        case let .prompt(prompt):
            fields = [
                "kind": .string("prompt"), "harness": .string(prompt.harness.rawValue), "prompt": .string(prompt.prompt),
                "target": target(prompt.target),
            ]
            if let mode = prompt.permissionMode { fields["permission_mode"] = .string(mode) }
        case let .session(session):
            fields = ["kind": .string("session"), "session": .string(session.session), "target": target(session.target)]
        case let .packageProvider(provider):
            guard case let .packageCommand(package, command, args)? = try? ArgvBuilder.packageProvider(provider) else {
                return nil
            }
            fields = [
                "kind": .string("provider"), "name": .string("\(package)/\(command)"),
                "args": .list(args.map(WidgetValue.string)), "target": target(provider.target),
            ]
        }
        if let packageCommit { fields["package_commit"] = .string(packageCommit) }
        fields.merge(view) { _, added in added }
        return WidgetValue.object(fields).canonicalJSON
    }

    public static func hash(
        _ source: WidgetSource, environment: [String: String] = [:], packageCommit: String? = nil,
        view: [String: WidgetValue] = [:]
    ) -> String? {
        canonicalJSON(source, environment: environment, packageCommit: packageCommit, view: view).map { text in
            SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }
}

public enum ApprovalDecision: String, Codable, Sendable {
    case allowed, denied
}

/// `waiting` and `denied` carry the hash so the card can record a decision
/// for exactly what it showed.
public enum ApprovalState: Equatable, Sendable {
    case notNeeded
    case waiting(hash: String)
    case allowed
    case denied(hash: String)

    public var canRun: Bool {
        switch self {
        case .notNeeded, .allowed: return true
        case .waiting, .denied: return false
        }
    }
}

/// Decisions by hash, so the same command in two boards is decided once.
public struct WidgetApprovals: Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public let decision: ApprovalDecision
        public let summary: String
        public let decidedAt: Date

        enum CodingKeys: String, CodingKey {
            case decision, summary
            case decidedAt = "decided_at"
        }
    }

    public private(set) var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public func decision(for hash: String) -> ApprovalDecision? { entries[hash]?.decision }

    public mutating func record(_ decision: ApprovalDecision, hash: String, summary: String, at date: Date) {
        entries[hash] = Entry(decision: decision, summary: summary, decidedAt: date)
    }

    public func state(needsApproval: Bool, hash: String?) -> ApprovalState {
        guard needsApproval else { return .notNeeded }
        guard let hash else { return .waiting(hash: "") }
        switch decision(for: hash) {
        case .allowed?: return .allowed
        case .denied?: return .denied(hash: hash)
        case nil: return .waiting(hash: hash)
        }
    }
}

/// Kept in Application Support, never in the CLI's config folder: an agent
/// that can write a board must not be able to approve it too.
public struct WidgetApprovalsFile: Sendable {
    private struct File: Codable {
        let version: Int
        let approvals: [String: WidgetApprovals.Entry]
    }

    public static let version = 1

    /// Posted with the file's URL after a decision is written, so every area
    /// that reads the same file sees it at once.
    public static let didChange = Notification.Name("WidgetApprovalsFile.didChange")

    public static var defaultFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return support.appendingPathComponent("Devmachine/widget-approvals.json")
    }

    public let fileURL: URL

    public init(fileURL: URL = WidgetApprovalsFile.defaultFileURL) {
        self.fileURL = fileURL
    }

    public func load() -> WidgetApprovals {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? decoder.decode(File.self, from: data), file.version == Self.version
        else { return WidgetApprovals() }
        return WidgetApprovals(entries: file.approvals)
    }

    public func save(_ approvals: WidgetApprovals) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(File(version: Self.version, approvals: approvals.entries))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Several areas hold their own copy of the decisions, so one decision is
    /// merged onto what the file holds now; saving a stale copy would drop another area's.
    @discardableResult
    public func record(_ decision: ApprovalDecision, hash: String, summary: String, at date: Date) throws -> WidgetApprovals {
        var approvals = load()
        approvals.record(decision, hash: hash, summary: summary, at: date)
        try save(approvals)
        NotificationCenter.default.post(name: Self.didChange, object: fileURL)
        return approvals
    }
}

/// The words a person reads before allowing a widget: what runs, where and how often.
public enum ApprovalCopy {
    public static func what(_ source: WidgetSource, environment: [String: String] = [:]) -> String {
        switch source {
        case let .command(command):
            let program = command.run ?? command.script ?? ""
            guard !command.shell else {
                let variables = environment.keys.sorted().map { "\($0)=\(word(environment[$0] ?? ""))" }
                return (variables + [program] + command.args.map(RemoteCommands.shellSingleQuoted)).joined(separator: " ")
            }
            return ([program] + command.args.map(word)).joined(separator: " ")
        case let .prompt(prompt):
            let name = prompt.harness == .claude ? "Claude" : "Codex"
            guard let mode = prompt.permissionMode else { return "Ask \(name): \(prompt.prompt)" }
            return "Ask \(name) in permission mode \(mode): \(prompt.prompt)"
        case let .session(session):
            return "Read the screen of session \(session.session)"
        case let .url(url):
            return url.url
        case let .packageProvider(provider):
            guard case let .packageCommand(package, command, args)? = try? ArgvBuilder.packageProvider(provider) else {
                return provider.name
            }
            return (["\(package)/\(command)"] + args.map(word)).joined(separator: " ")
        case let .provider(provider):
            return provider.name
        case .none:
            return ""
        }
    }

    public static func place(_ target: WidgetTarget?) -> String {
        switch target {
        case .local?, nil: return "on this Mac"
        case let .machine(name)?: return "on machine \(name)"
        case let .workspace(name)?: return "in workspace \(name)"
        }
    }

    public static func howOften(_ every: WidgetEvery) -> String {
        switch every {
        case .manual: return "when you press ▶"
        case .continuous: return "all the time while it is on screen"
        case let .interval(seconds): return "every " + GoDurationText.short(seconds)
        }
    }

    /// A control says how it is pressed instead of naming ▶, which it has not.
    public static func howOften(_ every: WidgetEvery, view: WidgetView) -> String {
        switch view.family {
        case ControlViews.button:
            return view.hold ? "when you hold its tile for a second" : "when you press its tile"
        case ControlViews.toggle:
            return "the state \(howOften(every)), on and off when you press its tile"
        case ControlViews.buttons:
            return "each when you press its button"
        case ControlViews.select:
            return "the state \(howOften(every)), an option when you choose it"
        case ControlViews.slider:
            return "the state \(howOften(every)), set when you let go of the slider"
        default:
            return howOften(every)
        }
    }

    /// A view that runs several commands lists each one on its own line,
    /// named, so the card shows everything the approval covers. Where they
    /// run is said once when they all run in one place, else on each line.
    static func listed(
        _ source: WidgetSource, environment: [String: String], view: WidgetView,
        actions: [(action: ViewAction, environment: [String: String])]
    ) -> (what: String, place: String) {
        var rows: [(name: String, what: String, target: WidgetTarget?)] = []
        switch source {
        case .command, .prompt, .session, .packageProvider, .url:
            rows.append(("State", what(source, environment: environment), source.target))
        case .provider, .none:
            break
        }
        for item in actions {
            var line = what(.command(item.action.command), environment: item.environment)
            if view.kind == ControlViews.slider, item.action.key == SliderModel.set {
                line += " " + sliderValue(view, shell: item.action.command.shell)
            }
            rows.append((actionName(item.action), line, item.action.command.target))
        }
        let targets = Set(rows.map { $0.target ?? .local })
        let lines = rows.map { row in
            targets.count > 1 ? "\(row.name): \(row.what) (\(place(row.target)))" : "\(row.name): \(row.what)"
        }
        return (lines.joined(separator: "\n"), targets.count > 1 ? "where each line says" : place(targets.first))
    }

    /// What a slider's set command is handed, in the card's words: the
    /// approval covers the range, never one value.
    static func sliderValue(_ view: WidgetView, shell: Bool) -> String {
        let range = SliderModel.Range(view)
        let numbers = "\(NumberText.plain(range.min)) to \(NumberText.plain(range.max)) in steps of \(NumberText.plain(range.step))"
        return shell
            ? "(with \(SliderModel.valueVariable) set to a number from \(numbers))"
            : "(then a number from \(numbers) as the last argument)"
    }

    static func actionName(_ action: ViewAction) -> String {
        switch action.key {
        case SliderModel.set: return "Set"
        case ToggleModel.turnOn: return "On"
        case ToggleModel.turnOff: return "Off"
        default: return action.label ?? action.key
        }
    }

    private static func word(_ text: String) -> String {
        text.isEmpty || text.contains(where: { $0.isWhitespace || "'\"$`\\;|&<>(){}*?!#~".contains($0) })
            ? RemoteCommands.shellSingleQuoted(text) : text
    }
}

/// The card and the stored summary read the source filled the same way the
/// run fills it, so the owner approves exactly what the hash covers.
public struct ApprovalPrompt: Equatable, Sendable {
    public let what: String
    public let place: String
    public let howOften: String
    /// The git address a third-party package came from, "" when unknown;
    /// nil for any other widget.
    public let thirdPartySource: String?
    /// Red on the card: a permission mode that runs without any check.
    public let danger: String?

    public var summary: String { "\(what) \(place), \(howOften)" }

    public init(_ resolved: ResolvedSource, context: [String: String]) {
        let values = resolved.values(context: context)
        let shown = (try? ApprovalSubject.subject(resolved.source, values: values))
            ?? (source: resolved.source, environment: [:])
        let actions = (try? ApprovalSubject.filledActions(resolved.view, values: values))
            ?? resolved.view.actions.map { (action: $0, environment: [:]) }
        if actions.isEmpty {
            what = ApprovalCopy.what(shown.source, environment: shown.environment)
            place = ApprovalCopy.place(shown.source.target)
        } else {
            let listed = ApprovalCopy.listed(shown.source, environment: shown.environment, view: resolved.view, actions: actions)
            what = listed.what
            place = listed.place
        }
        howOften = ApprovalCopy.howOften(resolved.every, view: resolved.view)
        thirdPartySource = resolved.trust == .thirdParty ? resolved.packageSourceURL ?? "" : nil
        if case let .prompt(prompt) = shown.source, let mode = prompt.permissionMode, PermissionModes.isDangerous(mode) {
            danger = PermissionModes.warning(mode, harness: prompt.harness)
        } else {
            danger = nil
        }
    }
}

/// "1m", "90s" → "1m30s": the way the board writes durations.
public enum GoDurationText {
    public static func short(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        var text = ""
        if hours > 0 { text += "\(hours)h" }
        if minutes > 0 { text += "\(minutes)m" }
        if rest > 0 || text.isEmpty { text += "\(rest)s" }
        return text
    }
}
