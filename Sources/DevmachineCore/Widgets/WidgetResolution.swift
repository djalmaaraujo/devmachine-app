import Foundation

public struct EngineVersion: Comparable, Hashable, Sendable {
    public let major: Int
    public let minor: Int

    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let major = Int(parts[0]) else { return nil }
        let minor = parts.count == 2 ? Int(parts[1]) : 0
        guard let minor else { return nil }
        self.init(major: major, minor: minor)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { (lhs.major, lhs.minor) < (rhs.major, rhs.minor) }
}

/// A widget's `requires.engine`: comma-separated terms that must all hold.
public struct EngineConstraint: Equatable, Sendable {
    struct Term: Equatable, Sendable {
        let op: String
        let version: EngineVersion
    }

    let terms: [Term]

    private static let operators = [">=", "<=", "==", ">", "<", "="]

    public static func parse(_ text: String) -> EngineConstraint? {
        let pieces = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !pieces.isEmpty else { return nil }
        var terms: [Term] = []
        for piece in pieces {
            let op = operators.first { piece.hasPrefix($0) } ?? "="
            let rest = piece.hasPrefix(op) ? String(piece.dropFirst(op.count)) : piece
            guard let version = EngineVersion(rest) else { return nil }
            terms.append(Term(op: op, version: version))
        }
        return EngineConstraint(terms: terms)
    }

    public func allows(_ version: EngineVersion) -> Bool {
        terms.allSatisfy { term in
            switch term.op {
            case ">=": return version >= term.version
            case "<=": return version <= term.version
            case ">": return version > term.version
            case "<": return version < term.version
            default: return version == term.version
            }
        }
    }
}

public enum WidgetTemplate {
    public static func resolve(_ template: String, inputs: [String: CatalogInput], values: [String: BoardScalar]) -> String {
        template.replacing(/\{\{\s*(inputs|context)\.([A-Za-z0-9_-]+)\s*\}\}/) { match in
            guard match.1 == "inputs" else { return "" }
            let key = String(match.2)
            return (values[key] ?? inputs[key]?.defaultValue)?.text ?? ""
        }
    }

    public static func arguments(of widget: CatalogWidget, values: [String: BoardScalar]) -> [String: String] {
        widget.source.with.mapValues { resolve($0, inputs: widget.inputs, values: values) }
    }
}

/// A widget that runs something itself instead of a provider of the app.
/// `source` keeps its templates: they are filled once, at run time, with the
/// area's real context, so a value can never pull in another value. Approval
/// state uses `ApprovalSubject.hash(for:context:)` with that same context.
public struct ResolvedSource: Equatable, Sendable {
    public let source: WidgetSource
    public let view: WidgetView
    public let every: WidgetEvery
    public let needsApproval: Bool
    public let package: String?
    public let packagePath: String?
    /// Declared inputs only: their defaults, then the board's `with`.
    public let inputs: [String: String]
    /// The context keys a package widget declares; nil for a widget written in
    /// a board, which may read whatever its area gives.
    public let contextKeys: Set<String>?
    /// Nil for a widget written in a board.
    public let trust: WidgetTrust?
    /// Set only for a third-party widget: its approval hash covers the commit.
    public let packageCommit: String?
    public let packageSourceURL: String?
    let contextReads: ContextReads

    public init(
        source: WidgetSource, view: WidgetView, every: WidgetEvery, needsApproval: Bool, package: String?,
        packagePath: String?, inputs: [String: String] = [:], contextKeys: Set<String>? = nil,
        trust: WidgetTrust? = nil, packageCommit: String? = nil, packageSourceURL: String? = nil
    ) {
        self.source = source
        self.view = view
        self.every = every
        self.needsApproval = needsApproval
        self.package = package
        self.packagePath = packagePath
        self.inputs = inputs
        self.contextKeys = contextKeys
        self.trust = trust
        self.packageCommit = packageCommit
        self.packageSourceURL = packageSourceURL
        self.contextReads = ContextReads(source: source, view: view, declared: contextKeys)
    }

    /// Only the context keys the source reads go in, so a shell line gets,
    /// and its approval covers, just the values it names; home gives none,
    /// so `{{context.x}}` reads as empty there.
    public func values(context: [String: String]) -> TemplateValues {
        TemplateValues(inputs: inputs, context: readContext(context))
    }

    /// Target, url, prompt and session as they run, and what a person reads.
    /// A command's process comes from `command(context:)`, never from this.
    public func resolved(context: [String: String]) throws -> WidgetSource {
        try source.resolved(with: values(context: context))
    }

    /// One of the view's commands as it runs on a press, its templates
    /// filled with the same context the approval hashed; nil when the view
    /// has no such command.
    ///
    /// `value` is the number a slider was let go at. It is put on the
    /// view's own range and step here, so nothing outside what the
    /// approval covers can run; any other command takes none.
    public func action(
        _ key: String, context: [String: String], value: Double? = nil
    ) throws -> (command: CommandSource, process: TargetCommand)? {
        guard let action = view.action(key) else { return nil }
        let values = values(context: context)
        guard case let .command(filled) = try WidgetSource.command(action.command).resolved(with: values) else { return nil }
        var word: String?
        if view.kind == ControlViews.slider, key == SliderModel.set {
            guard let value, value.isFinite else {
                throw WidgetCommandError.refused("a slider's set command needs the value it was moved to")
            }
            guard SliderModel.Range(view).isValid else {
                throw WidgetCommandError.refused("the slider's min, max and step do not make a range")
            }
            word = SliderModel.argument(value, view: view)
        }
        return (filled, try ArgvBuilder.command(action.command, values: values, package: nil, packagePath: nil, value: word))
    }

    /// The process of a command source; nil for any other kind.
    public func command(context: [String: String]) throws -> TargetCommand? {
        guard case let .command(command) = source else { return nil }
        return try ArgvBuilder.command(
            command, values: values(context: context), package: package, packagePath: packagePath)
    }
}

public struct ResolvedWidget: Equatable, Sendable {
    public let widget: CatalogWidget
    public let provider: String
    public let viewKind: String
    public let arguments: [String: String]
    public let every: TimeInterval
    public let minimum: CanvasSize
    public var source: ResolvedSource? = nil
    public var title: String? = nil
    public var listArguments: [String: [String]] = [:]

    public var grows: Bool { WidgetContract.current.viewGrows(viewKind) }
}

extension ResolvedSource {
    /// The same source on another schedule; `every` is not in the approval
    /// hash, so a decision still counts.
    public func withEvery(_ every: WidgetEvery) -> ResolvedSource {
        ResolvedSource(
            source: source, view: view, every: every, needsApproval: needsApproval, package: package,
            packagePath: packagePath, inputs: inputs, contextKeys: contextKeys, trust: trust,
            packageCommit: packageCommit, packageSourceURL: packageSourceURL)
    }
}

/// What a board entry becomes: something to draw, or a placeholder that
/// keeps its place, so a missing package never loses a layout.
public enum WidgetResolution: Equatable, Sendable {
    case ready(ResolvedWidget)
    case needsPackage(package: String, reason: String)
    case notFound(type: String)
    case needsNewerApp(type: String, reason: String)
    /// The entry exists but cannot sit in its area; the reason is the CLI's.
    case refused(type: String, reason: String)
    /// Only a fresh catalog says whose code a package provider written in a
    /// board runs, and at which commit third-party code is, so neither runs
    /// nor offers approval until one is read.
    case waitingForCatalog(type: String)

    public var waitsForCatalog: Bool {
        if case .waitingForCatalog = self { return true }
        return false
    }

    public static func resolve(
        _ instance: BoardWidget, in catalog: WidgetCatalog, contract: WidgetContract = .current
    ) -> WidgetResolution {
        if instance.isInline { return resolveInline(instance, catalog: catalog, contract: contract) }
        let resolution = resolveTyped(instance, in: catalog, contract: contract)
        guard case var .ready(resolved) = resolution else { return resolution }
        if let problem = InputShapes.problem(instance.with, inputs: resolved.widget.inputs, id: instance.id) {
            return .refused(type: instance.type, reason: problem.message)
        }
        if let every = instance.everyOverride,
           let problem = EntryOverrideRules.everyProblem(
               id: instance.id, type: instance.type, every: every, resolved: resolved, catalog: catalog, contract: contract) {
            return .refused(type: instance.type, reason: problem)
        }
        if instance.isAuto, !contract.viewGrows(resolved.viewKind) {
            let sizes = (resolved.widget.sizes.isEmpty ? WidgetContract.presetOrder : resolved.widget.sizes).joined(separator: ", ")
            return .refused(
                type: instance.type,
                reason: "\(instance.id): size auto follows the content, and the \(resolved.viewKind) view does not grow: use \(sizes)")
        }
        resolved.listArguments = ListArguments.of(resolved.widget, values: instance.with)
        return .ready(EntryOverrideRules.applied(resolved, title: instance.titleOverride, every: instance.everyOverride))
    }

    private static func resolveTyped(
        _ instance: BoardWidget, in catalog: WidgetCatalog, contract: WidgetContract
    ) -> WidgetResolution {
        guard let widget = catalog.widget(named: instance.type) else { return .notFound(type: instance.type) }
        guard widget.available else { return .needsPackage(package: widget.package, reason: widget.unavailableReason) }
        let engine = EngineVersion(contract.engine) ?? EngineVersion(major: 1, minor: 0)
        if !widget.requiresEngine.isEmpty {
            guard let constraint = EngineConstraint.parse(widget.requiresEngine), constraint.allows(engine) else {
                return .needsNewerApp(
                    type: widget.name, reason: "it needs engine \(widget.requiresEngine); this app implements \(contract.engine)")
            }
        }
        if widget.source.kind != "provider" || PackageProviderName.parts(widget.source.name) != nil {
            return resolveSource(instance, widget: widget, catalog: catalog, contract: contract)
        }
        let provider = widget.source.name
        guard contract.sourceKinds.contains(widget.source.kind), let minimum = contract.minimumInterval(for: provider) else {
            return .needsNewerApp(type: widget.name, reason: "this app has no provider \(provider)")
        }
        guard contract.view(widget.viewKind, accepts: provider) else {
            return .needsNewerApp(type: widget.name, reason: "this app has no view \(widget.viewKind) for \(provider)")
        }
        let every = max(minimum, GoDuration.seconds(widget.source.every) ?? minimum)
        return .ready(ResolvedWidget(
            widget: widget, provider: provider, viewKind: widget.viewKind,
            arguments: WidgetTemplate.arguments(of: widget, values: instance.with), every: every,
            minimum: CanvasLayout.minimumSize(
                sizes: widget.sizes, grows: contract.viewGrows(widget.viewKind), contract: contract)))
    }

    private static func resolveSource(
        _ instance: BoardWidget, widget: CatalogWidget, catalog: WidgetCatalog, contract: WidgetContract
    ) -> WidgetResolution {
        if widget.source.kind == "provider", let parts = PackageProviderName.parts(widget.source.name),
           parts.package != widget.package {
            return .refused(
                type: widget.name,
                reason: "source.name \(widget.source.name): a package widget reads only its own package's providers, written \(widget.package)/<command>")
        }
        let scope = WidgetScope.package(inputs: Set(widget.inputs.keys), contextKeys: Set(widget.context.keys))
        let source: WidgetSource
        let view: WidgetView
        do {
            source = try WidgetSourceReader.read(
                raisingEvery(of: widget.source.raw, contract: contract), scope: scope, contract: contract,
                packageProviders: catalog.packageProviderIndex)
            view = try WidgetViewReader.read(
                widget.view, source: source, sourceWritesParse: widget.source.raw["parse"] != nil, scope: scope,
                contract: contract)
        } catch let problem as WidgetSpecProblem {
            return .needsNewerApp(type: widget.name, reason: problem.message)
        } catch {
            return .needsNewerApp(type: widget.name, reason: "\(error)")
        }
        if case let .command(command) = source, let refused = ArgvBuilder.refusal(command) {
            return .needsNewerApp(type: widget.name, reason: refused.message)
        }
        let inputs = widget.inputs.compactMapValues { $0.defaultValue?.text }
            .merging(instance.with.filter { widget.inputs[$0.key] != nil }.mapValues(\.text)) { _, chosen in chosen }
        let every = floored(source.every, kind: source.kind, contract: contract)
        let thirdParty = widget.trust == .thirdParty
        let runsCode = source.runsCode || !view.actions.isEmpty
        if thirdParty, runsCode, catalog.isStale { return .waitingForCatalog(type: widget.name) }
        return .ready(ResolvedWidget(
            widget: widget, provider: "", viewKind: view.kind, arguments: [:], every: every.seconds ?? 0,
            minimum: CanvasLayout.minimumSize(
                sizes: widget.sizes, grows: contract.viewGrows(view.kind), contract: contract),
            source: ResolvedSource(
                source: source, view: view, every: every, needsApproval: thirdParty && runsCode,
                package: widget.package, packagePath: widget.packagePath, inputs: inputs,
                contextKeys: Set(widget.context.keys), trust: widget.trust,
                packageCommit: thirdParty ? widget.packageSource?.commit ?? "" : nil,
                packageSourceURL: widget.packageSource?.url)))
    }

    /// A widget written in a board carries its own source and view, already
    /// checked by the board reader. An agent may have written it, so whatever
    /// runs code waits for approval; a package provider also waits for the
    /// catalog, which it is checked against.
    public static func resolveInline(
        _ instance: BoardWidget, catalog: WidgetCatalog? = nil, contract: WidgetContract = .current
    ) -> WidgetResolution {
        guard let inline = instance.inline else { return .notFound(type: instance.type) }
        let widget = CatalogWidget.inline(
            id: instance.id, title: inline.title, sizes: inline.sizes, fits: inline.fits, viewKind: inline.view.kind)
        let minimum = CanvasLayout.minimumSize(
            sizes: widget.sizes, grows: contract.viewGrows(inline.view.kind), contract: contract)
        if case let .provider(provider) = inline.source {
            guard let floor = contract.minimumInterval(for: provider.name),
                  contract.view(inline.view.kind, accepts: provider.name)
            else { return .needsNewerApp(type: instance.id, reason: "this app has no provider \(provider.name)") }
            return .ready(ResolvedWidget(
                widget: widget, provider: provider.name, viewKind: inline.view.kind, arguments: provider.with,
                every: max(floor, GoDuration.seconds(provider.every) ?? floor), minimum: minimum, title: inline.title))
        }
        var source = inline.source
        if case let .packageProvider(provider) = source {
            guard let catalog, !catalog.isStale else { return .waitingForCatalog(type: instance.id) }
            switch checked(provider, against: catalog.packageProviderIndex) {
            case let .success(filled): source = .packageProvider(filled)
            case let .failure(problem): return .refused(type: instance.id, reason: problem.message)
            }
        }
        if case let .command(command) = source, let refused = ArgvBuilder.refusal(command) {
            return .needsNewerApp(type: instance.id, reason: refused.message)
        }
        let every = floored(source.every, kind: source.kind, contract: contract)
        let thirdParty = thirdPartyProvider(of: source, in: catalog)
        return .ready(ResolvedWidget(
            widget: widget, provider: "", viewKind: inline.view.kind, arguments: [:], every: every.seconds ?? 0,
            minimum: minimum,
            source: ResolvedSource(
                source: source, view: inline.view, every: every,
                needsApproval: source.runsCode || contract.needsApproval(source.kind) || !inline.view.actions.isEmpty,
                package: nil, packagePath: nil,
                trust: thirdParty.map { _ in .thirdParty }, packageCommit: thirdParty.map { $0.packageSource?.commit ?? "" },
                packageSourceURL: thirdParty?.packageSource?.url),
            title: inline.title))
    }

    /// An inline widget of a third-party provider binds its approval to the
    /// package's commit, as a catalog widget of that package does.
    private static func thirdPartyProvider(of source: WidgetSource, in catalog: WidgetCatalog?) -> CatalogProvider? {
        guard case let .packageProvider(provider) = source,
              let entry = catalog?.providers?.first(where: { $0.name == provider.name }),
              entry.trust == .thirdParty
        else { return nil }
        return entry
    }

    /// The CLI's BoardProviderProblems: the package, its provider and its
    /// minimum, which the board reader could not know without the catalog.
    private static func checked(
        _ provider: PackageProviderSource, against index: PackageProviderIndex
    ) -> Result<PackageProviderSource, WidgetSpecProblem> {
        let spec: PackageProviderSpec?
        do {
            spec = try index.spec(for: provider.name)
        } catch let problem as WidgetSpecProblem {
            return .failure(problem)
        } catch {
            return .failure(WidgetSpecProblem(["name"], "\(error)"))
        }
        guard let spec else { return .success(provider) }
        if case let .interval(seconds) = provider.every, let floor = GoDuration.seconds(spec.minEvery), seconds < floor {
            return .failure(WidgetSpecProblem(
                ["every"],
                "source.every \(GoDurationText.short(seconds)) is below the \(provider.name) minimum of \(spec.minEvery)"))
        }
        var filled = provider
        filled.returns = spec.returns
        return .success(filled)
    }

    /// The CLI refused a catalog widget under the minimum, so a lower value
    /// here comes from an older contract and is raised rather than refused.
    private static func raisingEvery(of raw: WidgetValue, contract: WidgetContract) -> WidgetValue {
        guard var fields = raw.object, let kind = fields["kind"]?.string, let text = fields["every"]?.string,
              let seconds = GoDuration.seconds(text), let floor = contract.minimumInterval(forSource: kind),
              let floorText = contract.sources[kind]?.minEvery, seconds < floor
        else { return raw }
        fields["every"] = .string(floorText)
        return .object(fields)
    }

    private static func floored(_ every: WidgetEvery, kind: String, contract: WidgetContract) -> WidgetEvery {
        guard case let .interval(seconds) = every, let floor = contract.minimumInterval(forSource: kind) else { return every }
        return .interval(max(floor, seconds))
    }
}

public enum WidgetResolutionCopy {
    public static func title(_ resolution: WidgetResolution) -> String {
        switch resolution {
        case let .ready(resolved): return resolved.title ?? WidgetTitle.make(type: resolved.widget.name)
        case let .needsPackage(package, _): return "Needs the \(package) package"
        case .notFound: return "Widget not found"
        case .needsNewerApp: return "Needs a newer app"
        case .refused: return "Cannot go here"
        case .waitingForCatalog: return "Waiting for the widget catalog…"
        }
    }

    public static func detail(_ resolution: WidgetResolution, release: String) -> String {
        switch resolution {
        case .ready: return ""
        case let .needsPackage(package, reason):
            return reason.isEmpty ? "Add the \(package) package to a machine, then sync." : reason
        case let .notFound(type):
            return "\(type) is not in packages release \(release) or in your own packages folder."
        case let .needsNewerApp(_, reason):
            return "This app cannot draw it: \(reason)."
        case let .refused(_, reason):
            return reason + "."
        case .waitingForCatalog:
            return "Only devmachine widgets list says whose code it runs and at which commit, so it waits for a fresh answer."
        }
    }
}

public enum WidgetTitle {
    private static let acronyms = ["api": "API", "cli": "CLI", "pr": "PR", "prs": "PRs"]

    public static func make(type: String) -> String {
        phrase(widgetPart(type), capitalizesFirst: true)
    }

    /// Two widgets with the same name from different packages ("usage")
    /// would read the same, so each takes its package's name in front.
    public static func make(type: String, in catalog: WidgetCatalog?) -> String {
        let widget = widgetPart(type)
        let package = type.split(separator: "/", maxSplits: 1).first.map(String.init) ?? type
        guard let catalog, catalog.widgets.contains(where: { $0.widget == widget && $0.package != package }) else {
            return make(type: type)
        }
        return displayName(package: package) + " " + phrase(widget, capitalizesFirst: false)
    }

    public static func displayName(package: String) -> String {
        words(package).map { word($0, capitalized: true) }.joined(separator: " ")
    }

    private static func widgetPart(_ type: String) -> String {
        type.split(separator: "/").last.map(String.init) ?? type
    }

    private static func phrase(_ name: String, capitalizesFirst: Bool) -> String {
        words(name).enumerated()
            .map { word($0.element, capitalized: capitalizesFirst && $0.offset == 0) }
            .joined(separator: " ")
    }

    private static func words(_ name: String) -> [String] {
        name.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
    }

    private static func word(_ word: String, capitalized: Bool) -> String {
        if let acronym = acronyms[word.lowercased()] { return acronym }
        return capitalized ? word.prefix(1).uppercased() + word.dropFirst() : word
    }
}

public enum WidgetGallery {
    /// What the "+" gallery lists for a surface: usable ones first, then by name.
    public static func entries(_ catalog: WidgetCatalog, surface: String) -> [CatalogWidget] {
        catalog.widgets
            .filter { $0.surfaces.contains(surface) }
            .sorted { ($0.available ? 0 : 1, $0.name) < ($1.available ? 0 : 1, $1.name) }
    }

    public struct UnavailableHint: Equatable, Sendable {
        public let advice: String
        public let command: String?

        public init(advice: String, command: String?) {
            self.advice = advice
            self.command = command
        }
    }

    /// The CLI writes `unavailable_reason` as "advice: devmachine …"; the
    /// command part is offered on its own so it can be copied and run.
    public static func hint(_ reason: String) -> UnavailableHint {
        guard let range = reason.range(of: ": devmachine ") else { return UnavailableHint(advice: reason, command: nil) }
        let command = String(reason[reason.index(range.lowerBound, offsetBy: 2)...])
        return UnavailableHint(advice: String(reason[..<range.lowerBound]), command: command)
    }
}
