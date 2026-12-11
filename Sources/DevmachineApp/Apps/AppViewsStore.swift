import AppKit
import CryptoKit
import DevmachineCore

/// How a views screen reaches its commands: always through the CLI, which
/// finds the machine with the package. A seam, so tests and the demo answer.
struct AppViewsRunner: Sendable {
    /// `apps data <app> <source>`.
    var data: @Sendable (_ app: AppEntry, _ source: String, _ context: AppViewContext) async throws -> AppViewData
    /// `apps run <app> <action>`, and with `await` its second command.
    var run: @Sendable (_ app: AppEntry, _ action: String, _ waits: Bool, _ context: AppViewContext) async throws -> Data

    static let live = AppViewsRunner(
        data: { app, source, context in
            try JSONDecoder().decode(AppViewData.self, from: try await call(app, ["data", app.id, source], context))
        },
        run: { app, action, waits, context in
            try await call(app, ["run", app.id, action] + (waits ? ["--await"] : []), context)
        })

    /// A call's answer or its failure, without a throw to carry across.
    static func attempt<T: Sendable>(_ call: @Sendable () async throws -> T) async -> Result<T, Error> {
        do {
            return .success(try await call())
        } catch {
            return .failure(error)
        }
    }

    private static func call(_ app: AppEntry, _ arguments: [String], _ context: AppViewContext) async throws -> Data {
        let machine = app.machine.isEmpty ? [] : ["--machine", app.machine]
        let input = try JSONEncoder().encode(context)
        return try await Task.detached { try DevmachineCLI.resolve().appsCall(arguments + machine, input: input) }.value
    }
}

/// A form on screen: where it is in its steps, what is typed, and whether
/// its command is running or waiting on something done elsewhere.
struct AppViewFormSession: Identifiable, Equatable {
    enum Phase: Equatable {
        case editing
        case submitting
        /// The command answered and the app is looking again until the
        /// sign-in, or whatever it started, is done.
        case waiting(message: String, url: URL?)
    }

    let id = UUID()
    let name: String
    let form: AppViews.Form
    /// The path of the action that ends it, for `apps run`.
    let path: String
    /// The row it was opened on. A pick step's choice is kept beside it.
    var item: AppJSON
    var steps: [AppViews.Step]
    /// Where each of `steps` is in the form as it is written.
    var origins: [Int]
    /// The step on screen could not be read: nothing goes on until it is.
    var unread = false
    var index = 0
    var state = AppViewFormState()
    var phase = Phase.editing
    var failure: String?
    /// The fields a `fields_from` source printed, by step.
    var fetched: [Int: [AppViews.Input]] = [:]
    /// What a note step's source printed, by step.
    var noted: [Int: AppJSON] = [:]
    var loadingStep = false

    var context: AppViewContext {
        AppViewContext(item: item, values: state.values, pick: state.picked, step: noted[index])
    }

    /// The ids of every secret field met so far: never sent to a source.
    var secrets: Set<String> {
        Set((0..<steps.count).flatMap { inputs(at: $0) }.filter(\.isSecret).map(\.id))
    }
    var step: AppViews.Step? { steps.indices.contains(index) ? steps[index] : nil }
    var isLast: Bool { index >= steps.count - 1 }

    func inputs(at index: Int) -> [AppViews.Input] {
        guard steps.indices.contains(index) else { return [] }
        return steps[index].fields ?? fetched[index] ?? []
    }

    var visibleInputs: [AppViews.Input] { inputs(at: index).filter { context.holds($0.when ?? "") } }
}

/// An action waiting for a yes.
struct AppViewPending: Identifiable, Equatable {
    let id = UUID()
    let action: AppViews.Action
    let path: String
    let item: AppJSON
    var title: String
    var detail: String
    var destructive: Bool
}

/// The detail panel open beside a list.
struct AppViewOpenDetail: Equatable {
    let name: String
    let detail: AppViews.Detail
    var item: AppJSON
    var loading = false
    var failure: String?
    /// What each of the panel's lists printed, by its place; nil while it
    /// is being read.
    var lists: [Int: [AppJSON]] = [:]
    var listFailures: [Int: String] = [:]
    /// One per opening: an answer for another row's panel is dropped.
    var token = UUID()
}

/// One views screen while its app is listed: what its sources printed, what
/// is open, and what is running. Every call goes off the main thread, and a
/// call that is no longer wanted is dropped when it answers.
@MainActor
final class AppViewsStore: ObservableObject {
    struct SourceState: Equatable {
        var items: [AppJSON] = []
        var loaded = false
        var loading = false
        var failure: String?
    }

    let app: AppEntry
    let views: AppViews
    @Published var tab: String
    @Published private(set) var sources: [String: SourceState] = [:]
    @Published var search: [String: String] = [:]
    @Published var filters: [String: [String: String]] = [:]
    @Published var detail: AppViewOpenDetail?
    @Published var form: AppViewFormSession?
    @Published var pending: AppViewPending?
    @Published var shown: AppViewResult.Shown?
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var approval: ApprovalState
    @Published var notice: String?

    private let runner: AppViewsRunner
    private let approvals: WidgetApprovalsFile?
    private let open: @MainActor (URL) -> Void
    private let copy: @MainActor (String) -> Void
    private let sleep: @Sendable (TimeInterval) async -> Void
    private var reads: [String: Task<Void, Never>] = [:]
    private var timers: [String: Task<Void, Never>] = [:]
    private var waiting: Task<Void, Never>?
    private var visible = false

    init(
        app: AppEntry, views: AppViews, runner: AppViewsRunner = .live,
        approvals: WidgetApprovalsFile? = AppViewsStore.liveApprovals(),
        open: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) },
        copy: @escaping @MainActor (String) -> Void = AppModel.copyToClipboard,
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
    ) {
        self.app = app
        self.views = views
        self.runner = runner
        self.approvals = approvals
        self.open = open
        self.copy = copy
        self.sleep = sleep
        tab = views.tabs.first?.id ?? ""
        approval = Self.state(app: app, views: views, approvals: approvals)
        for tab in views.tabs {
            for filter in tab.filters ?? [] where filter.default != nil {
                filters[tab.id, default: [:]][filter.key] = filter.default
            }
        }
    }

    /// Nothing is read from or written to the real file in demo mode or
    /// under XCTest.
    nonisolated static func liveApprovals() -> WidgetApprovalsFile? {
        DemoMode.isActive || NSClassFromString("XCTestCase") != nil ? nil : WidgetApprovalsFile()
    }

    // MARK: Consent

    /// One of the person's own apps runs programs on this Mac, and a
    /// third-party package's runs somebody else's: both are asked about
    /// first, as a widget that runs a command is, and again when a command
    /// of the screen changes.
    nonisolated static func needsApproval(_ app: AppEntry) -> Bool {
        app.package.isEmpty || app.trust == "third-party"
    }

    nonisolated static func approvalHash(app: AppEntry, views: AppViews) -> String {
        let text = (["views", app.id] + views.commands).joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func state(app: AppEntry, views: AppViews, approvals: WidgetApprovalsFile?) -> ApprovalState {
        (approvals?.load() ?? WidgetApprovals()).state(
            needsApproval: needsApproval(app), hash: approvalHash(app: app, views: views))
    }

    func decide(_ decision: ApprovalDecision) {
        let hash = Self.approvalHash(app: app, views: views)
        let summary = "\(app.title): " + views.commands.joined(separator: "; ")
        _ = try? approvals?.record(decision, hash: hash, summary: summary, at: Date())
        approval = decision == .allowed ? .allowed : .denied(hash: hash)
        if approval.canRun, visible { refreshVisible() }
    }

    // MARK: Sources

    var currentTab: AppViews.Tab? { views.tabs.first { $0.id == tab } }

    func state(of source: String) -> SourceState { sources[source] ?? SourceState() }

    /// The sources the screen is drawing now: the tab's, and every tab's
    /// count.
    var visibleSources: Set<String> {
        var names = Set(views.tabs.compactMap { $0.badge?.source })
        if let currentTab { names.insert(currentTab.source) }
        return names
    }

    func appeared() {
        visible = true
        refreshVisible()
    }

    func disappeared() {
        visible = false
        timers.values.forEach { $0.cancel() }
        timers = [:]
    }

    func select(_ tab: String) {
        self.tab = tab
        detail = nil
        if visible { refreshVisible() }
    }

    /// Reads what is on screen that was never read, and keeps the sources
    /// with an `every` fresh while they are.
    private func refreshVisible() {
        guard approval.canRun else { return }
        let wanted = visibleSources
        for name in wanted where !state(of: name).loaded { read(name) }
        for (name, timer) in timers where !wanted.contains(name) {
            timer.cancel()
            timers[name] = nil
        }
        for name in wanted where timers[name] == nil {
            guard let interval = views.sources[name]?.interval else { continue }
            timers[name] = Task { [weak self, sleep] in
                while !Task.isCancelled {
                    await sleep(interval)
                    guard !Task.isCancelled, let self else { return }
                    self.read(name)
                }
            }
        }
    }

    func read(_ name: String, context: AppViewContext = AppViewContext()) {
        guard approval.canRun, views.sources[name] != nil, reads[name] == nil else { return }
        sources[name, default: SourceState()].loading = true
        reads[name] = Task { [weak self, runner, app] in
            let result = await AppViewsRunner.attempt { try await runner.data(app, name, context) }
            guard let self, !Task.isCancelled else { return }
            self.reads[name] = nil
            var state = self.state(of: name)
            state.loading = false
            state.loaded = true
            switch result {
            case let .success(data) where data.ok:
                state.items = data.items
                state.failure = nil
            case let .success(data):
                state.failure = data.message ?? "The source did not answer."
            case let .failure(error):
                state.failure = error.localizedDescription
            }
            self.sources[name] = state
        }
    }

    /// A read that replaces what the source held, for a source whose
    /// command takes a field: what it prints depends on who asks.
    private func reads_(_ name: String, context: AppViewContext) {
        reads[name]?.cancel()
        reads[name] = nil
        sources[name] = SourceState()
        read(name, context: context)
    }

    func refresh(_ names: [String]?) {
        let all = names == nil || names?.contains("*") == true
        for name in all ? Array(visibleSources) : names ?? [] {
            reads[name]?.cancel()
            reads[name] = nil
            read(name)
        }
        if let detail, let source = detail.detail.source, all || names?.contains(source) == true {
            loadDetail(detail.name, item: detail.item)
        }
    }

    func rows(of tab: AppViews.Tab) -> [AppViewRow] {
        AppViewList.narrowed(
            AppViewList.rows(tab, items: state(of: tab.source).items), search: search[tab.id] ?? "",
            filters: filters[tab.id] ?? [:], definitions: tab.filters ?? [])
    }

    func count(for tab: AppViews.Tab) -> Int {
        guard let badge = tab.badge else { return 0 }
        return AppViewList.count(badge, items: state(of: badge.source).items)
    }

    // MARK: Actions

    func perform(_ action: AppViews.Action, path: String, item: AppJSON, confirmed: Bool = false) {
        let context = AppViewContext(item: item)
        if let confirm = action.confirm, !confirmed {
            pending = AppViewPending(
                action: action, path: path, item: item,
                title: context.fill(confirm.title ?? "\(action.title)?"), detail: context.fill(confirm.detail ?? ""),
                destructive: confirm.destructive ?? action.isDestructive)
            return
        }
        if let name = action.open {
            openTarget(name, item: item)
        } else if let url = action.url {
            if let address = URL(string: context.fill(url)), ["http", "https"].contains(address.scheme?.lowercased() ?? "") {
                open(address)
            } else {
                notice = "\(action.title) has no web address to open."
            }
        } else if let text = action.copy {
            copy(context.fill(text))
            notice = "Copied"
        } else if let names = action.refresh {
            refresh(names)
        } else if action.run != nil {
            run(action, path: path, item: item)
        }
    }

    func confirmPending() {
        guard let pending else { return }
        self.pending = nil
        perform(pending.action, path: pending.path, item: pending.item, confirmed: true)
    }

    private func openTarget(_ name: String, item: AppJSON) {
        if let form = views.forms?[name] {
            openForm(name, form, item: item)
        } else if views.details?[name] != nil {
            loadDetail(name, item: item)
        }
    }

    func openRow(_ row: AppViewRow, in tab: AppViews.Tab) {
        if let name = tab.open { loadDetail(name, item: row.item) }
    }

    private func loadDetail(_ name: String, item: AppJSON) {
        guard let panel = views.details?[name] else { return }
        let opened = AppViewOpenDetail(name: name, detail: panel, item: item, loading: panel.source != nil)
        let token = opened.token
        detail = opened
        for (index, list) in (panel.lists ?? []).enumerated() {
            Task { [weak self, runner, app] in
                let result = await AppViewsRunner.attempt { try await runner.data(app, list.source, AppViewContext(item: item)) }
                guard let self, self.detail?.token == token else { return }
                switch result {
                case let .success(data) where data.ok: self.detail?.lists[index] = data.items
                case let .success(data): self.detail?.listFailures[index] = data.message ?? "The source did not answer."
                case let .failure(error): self.detail?.listFailures[index] = error.localizedDescription
                }
            }
        }
        guard let source = panel.source else { return }
        Task { [weak self, runner, app] in
            let result = await AppViewsRunner.attempt { try await runner.data(app, source, AppViewContext(item: item)) }
            guard let self, self.detail?.token == token else { return }
            self.detail?.loading = false
            switch result {
            case let .success(data) where data.ok:
                if let first = data.items.first { self.detail?.item = first }
            case let .success(data):
                self.detail?.failure = data.message ?? "The source did not answer."
            case let .failure(error):
                self.detail?.failure = error.localizedDescription
            }
        }
    }

    /// A command run from a row or a button, with no form: the same answer,
    /// read the same way.
    private func run(_ action: AppViews.Action, path: String, item: AppJSON) {
        guard approval.canRun, !busy.contains(path) else { return }
        if action.await != nil {
            // Something to wait for is shown as a sheet with nothing to fill.
            var session = AppViewFormSession(
                name: path, form: AppViews.Form(title: action.title, steps: [], submit: action), path: path, item: item,
                steps: [], origins: [])
            session.phase = .submitting
            form = session
            submit()
            return
        }
        busy.insert(path)
        Task { [weak self, runner, app] in
            let answer = await Self.answer { try await runner.run(app, path, false, AppViewContext(item: item)) }
            guard let self else { return }
            self.busy.remove(path)
            self.finish(answer)
        }
    }

    nonisolated private static func answer(_ call: @Sendable () async throws -> Data) async -> AppViewResult {
        do {
            let data = try await call()
            return (try? JSONDecoder().decode(AppViewResult.self, from: data))
                ?? AppViewResult(ok: false, message: "The command answered something that is not JSON.")
        } catch {
            return AppViewResult(ok: false, message: error.localizedDescription)
        }
    }

    /// What every finished command does: says its line, shows what is shown
    /// once, and reads again what it changed.
    private func finish(_ answer: AppViewResult) {
        if answer.ok {
            refresh(answer.refresh)
            shown = answer.result
            if answer.result == nil { notice = answer.message }
        } else {
            notice = answer.message ?? "That did not work."
        }
    }

    // MARK: Forms

    private func openForm(_ name: String, _ definition: AppViews.Form, item: AppJSON) {
        let context = AppViewContext(item: item)
        var filled = definition
        filled.title = context.fill(definition.title)
        let applying = Array((definition.steps ?? []).enumerated()).filter {
            $0.element.pick != nil || context.holds($0.element.when ?? "")
        }
        var session = AppViewFormSession(
            name: name, form: filled, path: AppActionPath.submit(form: name), item: item,
            steps: applying.map(\.element), origins: applying.map(\.offset))
        seed(&session)
        form = session
        enterStep()
    }

    private func seed(_ session: inout AppViewFormSession) {
        for input in session.inputs(at: session.index) where session.state.values[input.id] == nil {
            session.state.values[input.id] = AppViewFormState.initial(input, context: session.context)
        }
    }

    /// Reads what the step on screen needs: the items to pick from, or the
    /// fields a command prints.
    private func enterStep() {
        guard var session = form, let step = session.step else { return }
        if let pick = step.pick {
            // A source that takes a field of the form is read for this form.
            let reads = views.sources[pick.source]?.run.contains("{") == true
            if reads {
                reads_(pick.source, context: session.context.without(session.secrets))
            } else {
                read(pick.source)
            }
        } else if let source = step.source, step.note != nil, session.noted[session.index] == nil {
            session.loadingStep = true
            form = session
            let index = session.index, id = session.id, context = session.context.without(session.secrets)
            Task { [weak self, runner, app] in
                let result = await AppViewsRunner.attempt { try await runner.data(app, source, context) }
                guard let self, var current = self.form, current.id == id else { return }
                current.loadingStep = false
                if case let .success(data) = result, data.ok, let first = data.items.first {
                    current.noted[index] = first
                } else {
                    current.unread = true
                    current.failure = (try? result.get())?.message ?? "This step could not be read."
                }
                self.form = current
            }
            return
        } else if let source = step.fieldsFrom, session.fetched[session.index] == nil {
            session.loadingStep = true
            form = session
            let index = session.index, id = session.id, context = session.context.without(session.secrets)
            Task { [weak self, runner, app] in
                let result = await AppViewsRunner.attempt { try await runner.data(app, source, context) }
                guard let self, var current = self.form, current.id == id else { return }
                current.loadingStep = false
                if case let .success(data) = result, data.ok,
                   let fields = data.data?.value(at: "fields") ?? data.data,
                   let encoded = try? JSONEncoder().encode(fields),
                   let inputs = try? JSONDecoder().decode([AppViews.Input].self, from: encoded) {
                    current.fetched[index] = inputs
                    self.seed(&current)
                } else {
                    current.unread = true
                    current.failure = (try? result.get())?.message ?? "The fields of this step could not be read."
                }
                self.form = current
            }
            return
        }
        seed(&session)
        form = session
    }

    func pick(_ item: AppJSON) {
        guard var session = form else { return }
        session.state.picked = item
        // What is picked decides which of the steps after this one apply,
        // and whatever an earlier pick put in them is gone.
        let context = AppViewContext(item: session.item, values: session.state.values, pick: item)
        let here = session.origins.indices.contains(session.index) ? session.origins[session.index] : -1
        let later = Array((session.form.steps ?? []).enumerated()).filter {
            $0.offset > here && ($0.element.pick != nil || context.holds($0.element.when ?? ""))
        }
        for index in (session.index + 1)..<max(session.index + 1, session.steps.count) {
            for input in session.inputs(at: index) { session.state.values[input.id] = nil }
            session.fetched[index] = nil
            session.noted[index] = nil
        }
        session.steps = Array(session.steps.prefix(session.index + 1)) + later.map(\.element)
        session.origins = Array(session.origins.prefix(session.index + 1)) + later.map(\.offset)
        form = session
        advance()
    }

    /// Next, or the form's own button on its last step.
    func advance() {
        guard var session = form, session.phase == .editing, !session.unread else { return }
        let missing = session.state.missing(session.visibleInputs, context: session.context)
        session.state.errors = missing
        session.failure = nil
        guard missing.isEmpty else {
            form = session
            return
        }
        if session.isLast {
            // A second try comes after the secrets were forgotten: every
            // step is checked again, and the first one with a gap is shown.
            for index in 0..<session.steps.count {
                let gaps = session.state.missing(
                    session.inputs(at: index).filter { session.context.holds($0.when ?? "") }, context: session.context)
                if !gaps.isEmpty {
                    session.index = index
                    session.state.errors = gaps
                    form = session
                    return
                }
            }
            session.phase = .submitting
            form = session
            submit()
        } else {
            session.index += 1
            form = session
            enterStep()
        }
    }

    /// Reads again a step that could not be read.
    func retryStep() {
        guard var session = form, session.unread else { return }
        session.unread = false
        session.failure = nil
        form = session
        enterStep()
    }

    func back() {
        guard var session = form, session.index > 0, session.phase == .editing else { return }
        session.index -= 1
        session.unread = false
        session.failure = nil
        form = session
    }

    func closeForm() {
        waiting?.cancel()
        waiting = nil
        form = nil
    }

    private func submit() {
        guard let session = form else { return }
        let id = session.id, path = session.path, context = session.context, action = session.form.submit
        let secrets = Set((0..<session.steps.count).flatMap { session.inputs(at: $0) }.filter(\.isSecret).map(\.id))
        waiting = Task { [weak self, runner, app, sleep] in
            let answer = await Self.answer { try await runner.run(app, path, false, context) }
            guard let self, !Task.isCancelled, var current = self.form, current.id == id else { return }
            // A secret is the command's from here on: nothing of it stays.
            for secret in secrets { current.state.values[secret] = .string("") }
            guard answer.ok else {
                current.phase = .editing
                current.state.errors = answer.errors ?? [:]
                current.failure = answer.message ?? (answer.errors == nil ? "That did not work." : nil)
                if let step = (0..<current.steps.count).first(where: { index in
                    current.inputs(at: index).contains { answer.errors?[$0.id] != nil }
                }) { current.index = step }
                self.form = current
                return
            }
            guard let wait = action.await else {
                self.form = nil
                self.finish(answer)
                return
            }
            if let url = answer.webURL { self.open(url) }
            current.phase = .waiting(message: answer.message ?? "Waiting for it to finish\u{2026}", url: answer.webURL)
            self.form = current
            let deadline = Date().addingTimeInterval(wait.limit)
            while !Task.isCancelled, Date() < deadline {
                await sleep(wait.interval)
                guard !Task.isCancelled else { return }
                let looked = try? JSONDecoder().decode(
                    AppViewAwaited.self, from: (try? await runner.run(app, path, true, context)) ?? Data())
                if looked?.done == true {
                    guard self.form?.id == id else { return }
                    self.form = nil
                    var done = answer
                    done.message = "Done."
                    self.finish(done)
                    return
                }
            }
            guard !Task.isCancelled, var late = self.form, late.id == id else { return }
            late.phase = .editing
            late.failure = "It did not finish in time. Try again when you are ready."
            self.form = late
            self.refresh(answer.refresh)
        }
    }

    /// The browser page again, for a sign-in that was closed by mistake.
    func reopenWaitingURL() {
        if case let .waiting(_, url?) = form?.phase { open(url) }
    }
}

/// One store per views app, kept while the app is listed with the same
/// screen: leaving its place and coming back finds what it had read.
@MainActor
final class AppViewsStores {
    static let shared = AppViewsStores()
    private var stores: [String: AppViewsStore] = [:]
    var runner: AppViewsRunner = .live

    func store(for app: AppEntry) -> AppViewsStore? {
        guard case let .views(views) = app.screen else { return nil }
        if let kept = stores[app.id], kept.views == views, kept.app == app { return kept }
        stores[app.id]?.disappeared()
        let store = AppViewsStore(app: app, views: views, runner: runner)
        stores[app.id] = store
        return store
    }

    func keep(only ids: Set<String>) {
        for (id, store) in stores where !ids.contains(id) {
            store.disappeared()
            store.closeForm()
            stores[id] = nil
        }
    }
}
