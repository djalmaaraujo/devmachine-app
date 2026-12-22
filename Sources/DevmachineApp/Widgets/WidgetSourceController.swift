import Combine
import DevmachineCore
import Foundation

struct SourceRunners: Sendable {
    var command: any SourceRunner
    var url: any SourceRunner
    var prompt: any SourceRunner
    var session: any SourceRunner
    var launcher: any ProcessLaunching
    var environment: SourceRunEnvironment
    var packageProvider: (any SourceRunner)? = nil

    func runner(for source: WidgetSource) -> (any SourceRunner)? {
        switch source {
        case .command: return command
        case .url: return url
        case .prompt: return prompt
        case .session: return session
        case .packageProvider: return packageProvider
        case .provider, .none: return nil
        }
    }
}

struct SourceWidgetEntry: Equatable {
    let id: String
    let source: ResolvedSource
    let isVisible: Bool
}

/// What a demo shows in place of a widget's run: an answer, a past and
/// how its presses went. Invented data; nothing produced it.
struct DemoWidgetSeed: Equatable {
    var output: SourceOutput?
    var history: SparklineHistory?
    var actions: [String: ActionRunState] = [:]
    var lastSuccess: Date?
    var isRunning = false
}

/// Runs a board's command, url, prompt and session widgets. A widget poll
/// is the widget's own content, never a machine job card.
@MainActor
final class WidgetSourceController: ObservableObject {
    @Published private(set) var states: [String: SourceWidgetState] = [:]
    @Published private(set) var approvals: WidgetApprovals

    private enum Outcome {
        case result(SourceRunResult)
        case failure(SourceError)
        case cancelled
    }

    private var schedule = SourceSchedule()
    private var entries: [String: SourceWidgetEntry] = [:]
    private var hashes: [String: Result<String?, SourceError>] = [:]
    private var streams: [String: StreamSession] = [:]
    private var heldStreams: Set<String> = []
    private var histories: [String: SparklineHistory] = [:]
    private var runs: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    /// A press whose command worked and whose widget reads its state again:
    /// the press stays "running" until that read answers, so a toggle never
    /// shows its old position as the result.
    private var awaitedReads: [String: String] = [:]
    /// Demo mode only: what a widget draws instead of running, by id.
    @Published private(set) var demoSeeds: [String: DemoWidgetSeed] = [:]
    private var timer: Timer?
    private var approvalsChange: AnyCancellable?
    private var isStarted = false
    private let runners: SourceRunners
    private let approvalsFile: WidgetApprovalsFile
    private let historyStore: SparklineHistoryStore
    let surface: String
    private(set) var context: [String: String]
    private var pending: Set<String> = []
    private var heldContext: [String: String]?
    private let contextKeys: Set<String>
    private let isDemo: Bool
    private let startsTimer: Bool
    private let now: () -> Date
    private let loginHolds: LoginHoldCenter
    private nonisolated static let log = AppLogChannel(category: "widgets")
    private nonisolated static let historyQueue = DispatchQueue(label: "app.devmachine.mac.widget-history", qos: .utility)

    init(
        runners: SourceRunners, approvalsFile: WidgetApprovalsFile = WidgetApprovalsFile(),
        historyStore: SparklineHistoryStore = SparklineHistoryStore(), surface: String = DefaultBoard.surface,
        context: [String: String] = [:], isDemo: Bool = DemoMode.isActive, startsTimer: Bool = true,
        now: @escaping () -> Date = Date.init, contract: WidgetContract = .current,
        loginHolds: LoginHoldCenter = .live()
    ) {
        self.runners = runners
        self.loginHolds = loginHolds
        self.approvalsFile = approvalsFile
        self.historyStore = historyStore
        self.surface = surface
        let keys = Set(contract.surfaces[surface]?.context.keys.map { $0 } ?? [])
        contextKeys = keys
        self.context = context.filter { keys.contains($0.key) }
        self.isDemo = isDemo
        self.startsTimer = startsTimer
        self.now = now
        approvals = approvalsFile.load()
        let fileURL = approvalsFile.fileURL
        approvalsChange = NotificationCenter.default.publisher(for: WidgetApprovalsFile.didChange)
            .filter { $0.object as? URL == fileURL }
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.reloadApprovals() } }
    }

    var isDemoMode: Bool { isDemo }
    var isTicking: Bool { timer != nil }

    func state(_ id: String) -> SourceWidgetState {
        guard let seed = demoSeeds[id] else { return states[id] ?? SourceWidgetState() }
        var state = SourceWidgetState()
        state.output = seed.output
        state.lastSuccess = seed.lastSuccess
        state.isRunning = seed.isRunning
        state.actions = seed.actions
        return state
    }

    func history(_ id: String) -> [SparklinePoint] { (demoSeeds[id]?.history ?? histories[id])?.points ?? [] }

    /// A time series' layers, one list per range.
    func series(_ id: String) -> [String: [SparklinePoint]] { (demoSeeds[id]?.history ?? histories[id])?.layers ?? [:] }

    /// Demo mode draws these in place of a run, so a demo board can show a
    /// widget written in it. **Outside demo mode this does nothing**: a seed
    /// would be an answer no approved command gave. It allows nothing and
    /// runs nothing; the approvals and the schedule never read it.
    func seedDemo(_ seeds: [String: DemoWidgetSeed]) {
        guard isDemo, seeds != demoSeeds else { return }
        demoSeeds = seeds
    }

    /// True only in demo mode, for a widget the demo gave an answer to.
    func isDemoSeeded(_ id: String) -> Bool { isDemo && demoSeeds[id] != nil }

    /// Two Homes may hold a widget with the same id; each keeps its own
    /// history, under the page's name.
    private(set) lazy var historySurface: String = surface

    func keepHistory(under name: String) {
        guard name != historySurface else { return }
        historySurface = name
        histories = [:]
    }

    /// A source whose approval hash cannot be built waits with an empty hash,
    /// which no decision can allow; its state carries the refusal.
    func approvalState(_ id: String) -> ApprovalState {
        guard let entry = entries[id] else { return .notNeeded }
        guard entry.source.needsApproval else { return .notNeeded }
        guard case let .success(hash) = hashes[id] else { return .waiting(hash: "") }
        return approvals.state(needsApproval: true, hash: hash)
    }

    func update(_ next: [SourceWidgetEntry]) {
        let old = entries
        entries = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for (id, entry) in old where entries[id]?.source != entry.source {
            cancelRun(id)
            stopStream(id)
            heldStreams.remove(id)
            hashes[id] = nil
            states[id] = nil
            if entries[id] == nil { histories[id] = nil }
        }
        for entry in next where hashes[entry.id] == nil {
            hashes[entry.id] = approvalHash(entry)
        }
        for (id, entry) in entries where !entry.isVisible {
            stopStream(id)
            heldStreams.remove(id)
        }
        for entry in next where WidgetHistoryRule.keeps(entry.source.view) && histories[entry.id] == nil {
            histories[entry.id] = historyStore.load(surface: historySurface, id: entry.id)
        }
        replaceJobs()
        tick()
    }

    /// A new session (or selection) for this board's area. Only widgets that
    /// read a changed key start over; what they showed belonged to the other
    /// session, so it goes too.
    ///
    /// `pending` keys are still being read. A widget that reads one keeps
    /// the context it last had, shows what it showed and does not run, so
    /// it moves to the new session once, with every key in.
    func setContext(_ next: [String: String], pending nextPending: Set<String> = []) {
        let filtered = next.filter { contextKeys.contains($0.key) }
        let pendingKeys = nextPending.intersection(contextKeys)
        guard filtered != context || pendingKeys != pending else { return }
        objectWillChange.send()
        let before = entries.mapValues { $0.source.values(context: context(for: $0.source)) }
        if pendingKeys.isEmpty {
            heldContext = nil
        } else if heldContext == nil {
            heldContext = context
        }
        context = filtered
        pending = pendingKeys
        for (id, entry) in entries where before[id] != entry.source.values(context: context(for: entry.source)) {
            cancelRun(id)
            stopStream(id)
            heldStreams.remove(id)
            if states[id] != nil { states[id] = nil }
            hashes[id] = approvalHash(entry)
        }
        replaceJobs()
        tick()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        readApprovals()
        if startsTimer {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
                guard let self else { return timer.invalidate() }
                MainActor.assumeIsolated { self.tick() }
            }
        }
        tick()
    }

    /// Every area writes the same approvals file and announces each decision
    /// (`WidgetApprovalsFile.didChange`), so another area's answer applies here at once.
    func reloadApprovals() {
        readApprovals()
        tick()
    }

    private func readApprovals() {
        let stored = approvalsFile.load()
        guard stored != approvals else { return }
        approvals = stored
        schedule.resumeAll()
        replaceJobs()
    }

    func stop() {
        isStarted = false
        timer?.invalidate()
        timer = nil
        for id in Array(runs.keys) { cancelRun(id) }
        for id in Array(streams.keys) { stopStream(id) }
        heldStreams.removeAll()
    }

    func tick() {
        guard isStarted else { return }
        for id in schedule.due(now: now()) { run(id) }
        syncStreams()
    }

    func runNow(_ id: String) {
        guard isStarted, schedule.canRunNow(id), let entry = entries[id], entry.isVisible else { return }
        guard entry.source.every == .continuous else { return run(id) }
        heldStreams.remove(id)
        if streams[id] == nil { startStream(id) }
    }

    /// A press on a control view: runs one of the view's own commands
    /// through the command runner, which checks the widget's approval first.
    /// One run in flight per widget: a press waits for the press before it,
    /// and takes the place of a state read.
    ///
    /// `value` is the number a slider was let go at; the runner puts it on
    /// the view's range, and the approval never depends on it.
    func runAction(_ id: String, _ key: String, value: Double? = nil) {
        guard isStarted, !isDemo, let entry = entries[id], entry.isVisible, entry.source.view.action(key) != nil,
              approvalState(id).canRun, case .success = hashes[id] ?? .success(nil), !isHeld(entry.source),
              !state(id).actions.values.contains(.running)
        else { return }
        cancelRun(id)
        if let machine = actionMachine(of: entry, key), let hold = loginHolds.hold(for: machine) {
            setAction(id, key, .failed(.refused("\(hold.title) on \(machine). \(hold.message)")))
            return
        }
        schedule.begin(id, at: now())
        setAction(id, key, .running)
        let request = SourceRunRequest(
            instanceID: id, source: entry.source, context: context(for: entry.source), approvals: approvals, action: key, value: value)
        let runner = runners.command
        let token = UUID()
        let task = Task { [weak self] in
            let outcome: Outcome
            do {
                outcome = .result(try await runner.fetch(request))
            } catch is CancellationError {
                outcome = .cancelled
            } catch let error as SourceError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.cannotStart(error.localizedDescription))
            }
            self?.finishAction(id, key, token: token, outcome: Task.isCancelled ? .cancelled : outcome)
        }
        runs[id] = (token, task)
    }

    private func actionMachine(of entry: SourceWidgetEntry, _ key: String) -> String? {
        guard let target = (try? entry.source.action(key, context: context(for: entry.source)))?.command.target else { return nil }
        return loginHolds.machine(for: target)
    }

    private func setAction(_ id: String, _ key: String, _ value: ActionRunState?) {
        var state = self.state(id)
        state.actions[key] = value
        if states[id] != state { states[id] = state }
    }

    private func finishAction(_ id: String, _ key: String, token: UUID, outcome: Outcome) {
        guard runs[id]?.token == token else { return }
        runs[id] = nil
        schedule.finish(id)
        guard let entry = entries[id] else { return }
        let machine = actionMachine(of: entry, key)
        switch outcome {
        case .cancelled:
            setAction(id, key, nil)
        case .result(.output):
            if let machine { loginHolds.recordSuccess(machine: machine) }
            if runners.runner(for: entry.source.source) != nil, schedule.canRunNow(id) {
                awaitedReads[id] = key
                run(id)
            } else {
                setAction(id, key, .succeeded(now()))
            }
        case let .result(.needsApproval(approval)):
            setAction(id, key, nil)
            schedule.pause(id, for: approval)
            Self.log.info("widget \(id) waits for approval")
        case let .failure(error):
            setAction(id, key, .failed(error))
            if let machine { loginHolds.record(message: error.details, machine: machine) }
            Self.log.error("widget \(id) \(key): \(error.title): \(error.details)")
        }
    }

    /// The card reads what the hash covers: the source filled with this
    /// area's context, the same way the run fills it.
    func approvalPrompt(for source: ResolvedSource) -> ApprovalPrompt {
        ApprovalPrompt(source, context: context(for: source))
    }

    private func isHeld(_ source: ResolvedSource) -> Bool {
        heldContext != nil && pending.contains { source.reads(contextKey: $0) }
    }

    private func context(for source: ResolvedSource) -> [String: String] {
        if isHeld(source), let heldContext { return heldContext }
        return context
    }

    func webAddress(for source: ResolvedSource) -> Result<URL, SourceError> {
        Result { try URLSourceRunner.address(of: source, context: context(for: source)) }
            .mapError { $0 as? SourceError ?? .unreadable($0.localizedDescription) }
    }

    /// A decision counts only for the hash the card showed: if the context
    /// moved on since, the card redraws and asks for the new values.
    func approve(_ id: String, hash: String) { decide(.allowed, id, shown: hash) }
    func deny(_ id: String, hash: String) { decide(.denied, id, shown: hash) }

    private func decide(_ decision: ApprovalDecision, _ id: String, shown: String) {
        guard let entry = entries[id], entry.source.needsApproval,
              case let .success(hash?) = hashes[id], !hash.isEmpty, hash == shown
        else { return }
        let summary = approvalPrompt(for: entry.source).summary
        do {
            approvals = try approvalsFile.record(decision, hash: hash, summary: summary, at: now())
        } catch {
            approvals.record(decision, hash: hash, summary: summary, at: now())
            Self.log.error("saving widget approvals failed: \(error.localizedDescription)")
        }
        if decision == .denied {
            cancelRun(id)
            stopStream(id)
        }
        schedule.resumeAll()
        replaceJobs()
        tick()
    }

    private func approvalHash(_ entry: SourceWidgetEntry) -> Result<String?, SourceError> {
        guard entry.source.needsApproval else { return .success(nil) }
        do {
            return .success(try ApprovalSubject.hash(for: entry.source, context: context(for: entry.source)))
        } catch {
            let refusal = SourceError.refused(error.localizedDescription)
            var state = self.state(entry.id)
            state.error = refusal
            states[entry.id] = state
            return .failure(refusal)
        }
    }

    private func replaceJobs() {
        schedule.replaceJobs(entries.values.compactMap(job(for:)))
    }

    private func job(for entry: SourceWidgetEntry) -> SourceJob? {
        guard entry.source.view.kind != "web", runners.runner(for: entry.source.source) != nil else { return nil }
        let refused = if case .failure = hashes[entry.id] { true } else { false }
        let runnable = approvalState(entry.id).canRun && !refused && !isDemo && !isHeld(entry.source)
        return SourceJob(
            instanceID: entry.id, source: entry.source, isRunnable: runnable, isVisible: entry.isVisible,
            signature: String(describing: entry.source) + "|"
                + Self.contextSignature(entry.source.readContext(context(for: entry.source))))
    }

    private static func contextSignature(_ context: [String: String]) -> String {
        context.keys.sorted().map { "\($0)=\(context[$0] ?? "")" }.joined(separator: "\u{1F}")
    }

    private func request(_ id: String, _ entry: SourceWidgetEntry) -> SourceRunRequest {
        SourceRunRequest(instanceID: id, source: entry.source, context: context(for: entry.source), approvals: approvals)
    }

    /// The machine a source logs into, filled with this area's context.
    private func machine(of entry: SourceWidgetEntry) -> String? {
        guard let target = (try? entry.source.resolved(context: context(for: entry.source)))?.target else { return nil }
        return loginHolds.machine(for: target)
    }

    /// A source on a machine whose server refused the login does not run:
    /// each run would be one more refused login toward a ban of this Mac.
    private func holdsLogin(_ id: String, _ entry: SourceWidgetEntry) -> Bool {
        guard let machine = machine(of: entry), let hold = loginHolds.hold(for: machine) else { return false }
        var state = self.state(id)
        state.error = .refused("\(hold.title) on \(machine). \(hold.message)")
        state.isRunning = false
        if states[id] != state { states[id] = state }
        return true
    }

    private func reportLogin(_ id: String, error: SourceError?) {
        guard let entry = entries[id], let machine = machine(of: entry) else { return }
        if let error {
            loginHolds.record(message: error.details, machine: machine)
        } else {
            loginHolds.recordSuccess(machine: machine)
        }
    }

    private func run(_ id: String) {
        guard let entry = entries[id], let runner = runners.runner(for: entry.source.source) else { return }
        guard !holdsLogin(id, entry) else { return }
        schedule.begin(id, at: now())
        var state = self.state(id)
        state.isRunning = true
        states[id] = state
        let request = request(id, entry)
        let token = UUID()
        let task = Task { [weak self] in
            let outcome: Outcome
            do {
                outcome = .result(try await runner.fetch(request))
            } catch is CancellationError {
                outcome = .cancelled
            } catch let error as SourceError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.cannotStart(error.localizedDescription))
            }
            self?.finish(id, token: token, outcome: Task.isCancelled ? .cancelled : outcome)
        }
        runs[id] = (token, task)
    }

    private func cancelRun(_ id: String) {
        guard let run = runs.removeValue(forKey: id) else { return }
        run.task.cancel()
        schedule.cancel(id)
        if states[id]?.isRunning == true { states[id]?.isRunning = false }
        if let key = awaitedReads.removeValue(forKey: id) { setAction(id, key, .succeeded(now())) }
        if let running = states[id]?.actions.filter({ $0.value == .running }).keys, !running.isEmpty {
            for key in running { states[id]?.actions[key] = nil }
        }
    }

    private func finish(_ id: String, token: UUID, outcome: Outcome) {
        guard runs[id]?.token == token else { return }
        runs[id] = nil
        schedule.finish(id)
        guard let entry = entries[id] else { return }
        var state = self.state(id)
        state.isRunning = false
        if let key = awaitedReads.removeValue(forKey: id) { state.actions[key] = .succeeded(now()) }
        switch outcome {
        case .cancelled:
            break
        case let .result(.output(output)):
            state.output = output
            state.error = nil
            state.lastSuccess = now()
            record(output, id: id, view: entry.source.view)
            reportLogin(id, error: nil)
        case let .result(.needsApproval(approval)):
            schedule.pause(id, for: approval)
            Self.log.info("widget \(id) waits for approval")
        case let .failure(error):
            state.error = error
            record(nil, id: id, view: entry.source.view)
            reportLogin(id, error: error)
            Self.log.error("widget \(id): \(error.title): \(error.details)")
        }
        if states[id] != state { states[id] = state }
    }

    /// `output` is nil for a run that failed: an uptime bar counts that
    /// check as down, and the other views keep no point for it.
    private func record(_ output: SourceOutput?, id: String, view: WidgetView) {
        guard WidgetHistoryRule.keeps(view) else { return }
        var history = histories[id] ?? SparklineHistory()
        let bucket = WidgetHistoryRule.bucket(view)
        if view.family == MetricViews.uptime, let bucket {
            let level = output.map { UptimeModel.level(of: $0, view: view) } ?? .bad
            history.append(level: level, at: now(), every: bucket)
        } else {
            guard let output, let value = try? ValueExtraction.number(from: output, view: view) else { return }
            if WidgetHistoryRule.keepsLayers(view) {
                history.append(sample: value, at: now())
            } else if let bucket {
                history.append(value, at: now(), every: bucket)
            } else {
                history.append(value, at: now())
            }
        }
        histories[id] = history
        let saved = history
        let store = historyStore
        let surface = historySurface
        Self.historyQueue.async {
            do {
                try store.save(saved, surface: surface, id: id)
            } catch {
                Self.log.error("saving widget history failed: \(error.localizedDescription)")
            }
        }
    }

    private func syncStreams() {
        let wanted = isStarted ? schedule.streams.subtracting(heldStreams) : []
        for id in Array(streams.keys) where !wanted.contains(id) { stopStream(id) }
        for id in wanted.sorted() where streams[id] == nil { startStream(id) }
    }

    private func startStream(_ id: String) {
        guard let entry = entries[id], case .command = entry.source.source else { return }
        guard !holdsLogin(id, entry) else { return }
        let request = request(id, entry)
        let built: (command: CommandSource, invocation: ProcessInvocation, remote: Bool)
        do {
            if let blocked = try SourceApprovalGate.blocked(request) {
                schedule.pause(id, for: blocked)
                return
            }
            built = try CommandSourceRunner.invocation(request, environment: runners.environment)
        } catch {
            schedule.begin(id, at: now())
            streamEnded(id, error as? SourceError ?? .cannotStart(error.localizedDescription))
            return
        }
        let session = StreamSession(launcher: runners.launcher, keep: built.command.keep)
        session.onLines = { [weak self, weak session] lines in
            guard let self, let session, self.streams[id] === session else { return }
            var state = self.state(id)
            state.lines = lines
            self.states[id] = state
        }
        session.onEnd = { [weak self, weak session] error in
            guard let self, let session, self.streams[id] === session else { return }
            self.streamEnded(id, error)
        }
        streams[id] = session
        schedule.begin(id, at: now())
        var state = self.state(id)
        state.isRunning = true
        state.ended = false
        state.error = nil
        states[id] = state
        session.start(built.invocation, remote: built.remote)
    }

    private func stopStream(_ id: String) {
        guard let session = streams.removeValue(forKey: id) else { return }
        session.stop()
        schedule.finish(id)
        if states[id]?.isRunning == true { states[id]?.isRunning = false }
    }

    /// A stream that ended on its own waits for ▶ instead of restarting on
    /// the next tick, which would spin a command that exits at once.
    private func streamEnded(_ id: String, _ error: SourceError?) {
        streams[id] = nil
        schedule.finish(id)
        heldStreams.insert(id)
        var state = self.state(id)
        state.isRunning = false
        state.ended = true
        state.error = error
        states[id] = state
        if let error {
            reportLogin(id, error: error)
            Self.log.error("widget stream \(id) ended: \(error.details)")
        }
    }
}
