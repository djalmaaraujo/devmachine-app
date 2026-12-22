import SwiftUI
import DevmachineCore

struct FocusSession: Identifiable, Equatable {
    let item: SidebarItem
    let target: CommandTarget
    let workspace: String
    let name: String
    let harnesses: Set<HarnessID>
    var state: AgentScreenState
    var transcript: [String] = []
    var lastPrompt: String?
    var footer: String?
    var id: String { target.key }

    /// Sessions that wait come first, then the ones at work.
    var rank: Int {
        switch state {
        case let .asking(ask): return ask.needsPerson ? 0 : 2
        case .working: return 1
        case .idle: return 3
        }
    }
}

struct FocusCard: Identifiable, Equatable {
    let session: FocusSession
    let ask: AgentAsk
    var id: String { session.id + "|" + ask.fingerprint }
}

protocol FocusScreenSource: Sendable {
    func localScreen(session: String) throws -> AgentCapture
    func remoteScreens(alias: String, sessions: [String]) throws -> [String: AgentCapture]
}

protocol FocusInput: Sendable {
    func type(_ text: String, into target: CommandTarget) throws
    func submit(_ text: String, into target: CommandTarget) throws
    func pressEscape(in target: CommandTarget) throws
}

extension HostRunner: FocusInput {}

protocol FocusSuggesting: Sendable {
    func suggest(for message: String) throws -> [String]
}

struct LiveFocusSuggester: FocusSuggesting {
    func suggest(for message: String) throws -> [String] {
        guard let claude = SystemExecutableLocator().executable(named: "claude") else { return [] }
        let result = try ProcessRunner().runCapturing(
            executable: claude.path, args: FocusSuggestions.arguments(message: message),
            environment: LocalContext.environment())
        return result.exitCode == 0 ? FocusSuggestions.parse(result.stdout) : []
    }
}

struct FocusReadFailure: Error {
    let exitCode: Int32
    let stderr: String
}

struct LiveFocusScreenSource: FocusScreenSource {
    private let remote = RemoteService()
    private let local: CommandRunner = ProcessRunner()

    func localScreen(session: String) throws -> AgentCapture {
        guard !session.hasPrefix("-"), let zmx = LocalTools.zmxHolding(session) else { return AgentCapture(screen: "") }
        let screen = try local.runCapturing(
            executable: zmx, args: ["history", session],
            environment: ["ZMX_DIR": Zmx.socketDirectory()]).stdout
        let hook = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(FocusHooks.stateFolder)
            .appendingPathComponent(FocusHooks.stateFileName(session: session))
        return AgentCapture(screen: screen, hook: try? String(contentsOf: hook, encoding: .utf8))
    }

    func remoteScreens(alias: String, sessions: [String]) throws -> [String: AgentCapture] {
        let result = try remote.runCapturing(alias: alias, args: [RemoteCommands.captureScreens(sessions: sessions)])
        guard result.exitCode == 0 else { throw FocusReadFailure(exitCode: result.exitCode, stderr: result.stderr) }
        return RemoteCommands.parseScreens(result.stdout)
    }
}

/// Reads the screen of every session that runs a coding agent and keeps the
/// ones that wait for the person, oldest first. With the Focus page on screen
/// it reads this Mac's sessions every tick and each remote workspace with one
/// login every other tick, one workspace at a time. With only the island
/// watching it reads every second tick, and remote every third read.
@MainActor
final class FocusStore: ObservableObject {
    static let shared = FocusStore()
    static let tick: Duration = .seconds(3)
    static let remoteEvery = 2
    static let idleEvery = 2
    static let idleRemoteEvery = 3
    static let staleAfter: TimeInterval = 45
    static let remoteRetry: TimeInterval = 60
    static let answeredHold: TimeInterval = 8
    static let menuSettle: Duration = .milliseconds(400)
    static let repliesKey = "focus.quickReplies"

    @Published private(set) var sessions: [FocusSession] = []
    @Published private(set) var dismissed: Set<String> = []
    @Published private(set) var answered: [String: Date] = [:]
    @Published private(set) var sendErrors: [String: String] = [:]
    @Published private(set) var quickReplies: [String]
    @Published private(set) var hasRead = false
    @Published private(set) var suggestions: [String: [String]] = [:]
    @Published private(set) var suggesting: Set<String> = []
    @Published private(set) var attaching: Set<String> = []
    @Published private(set) var viewedSession: String?

    private let source: any FocusScreenSource
    private let input: any FocusInput
    private let suggester: (any FocusSuggesting)?
    private let defaults: UserDefaults?
    private let now: () -> Date
    private var readings: [String: AgentScreenReading] = [:]
    private var firstSeen: [String: Date] = [:]
    private var remoteRetryAfter: [String: Date] = [:]
    private var viewers = 0
    private var watching = false
    private var readAt: [String: Date] = [:]
    private var awaitingRead: Set<String> = []
    private var readsNext = false
    private var ticks = 0
    private var loop: Task<Void, Never>?

    init(
        source: any FocusScreenSource = LiveFocusScreenSource(), input: any FocusInput = HostRunner(),
        suggester: (any FocusSuggesting)? = NSClassFromString("XCTestCase") == nil && !DemoMode.isActive
            ? LiveFocusSuggester() : nil,
        defaults: UserDefaults? = NSClassFromString("XCTestCase") == nil ? .standard : nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.source = source
        self.input = input
        self.suggester = suggester
        self.defaults = defaults
        self.now = now
        quickReplies = defaults?.stringArray(forKey: Self.repliesKey) ?? FocusQuickReplies.defaults
    }

    var cards: [FocusCard] {
        let date = now()
        return sessions
            .compactMap { session -> FocusCard? in
                guard case let .asking(ask) = session.state else { return nil }
                return FocusCard(session: session, ask: ask)
            }
            .filter { $0.ask.needsPerson && !isHidden($0, at: date) && !isAttended($0.session.id) }
            .sorted { first, second in
                if (first.ask.kind == .choice) != (second.ask.kind == .choice) { return first.ask.kind == .choice }
                return (firstSeen[first.id] ?? date) < (firstSeen[second.id] ?? date)
            }
    }

    /// Demo mode never reads a screen, so a demo names the sessions itself.
    func seedDemo(_ shown: [FocusSession]) {
        guard DemoMode.isActive else { return }
        sessions = shown
        hasRead = true
    }

    func isHidden(_ card: FocusCard, at date: Date? = nil) -> Bool {
        dismissed.contains(card.id) || (answered[card.id] ?? .distantPast) >= (date ?? now())
    }

    /// The session the person has open in the app needs no card, and what
    /// was read of it before they left may be an answer old: it stays out
    /// until its screen is read again.
    func isAttended(_ session: String) -> Bool {
        session == viewedSession || awaitingRead.contains(session)
    }

    func setViewed(_ session: String?) {
        guard session != viewedSession else { return }
        if let viewedSession { awaitingRead.insert(viewedSession) }
        readsNext = true
        ticks = 0
        viewedSession = session
    }

    /// A turn that ended without asking has no place in the queue, but the
    /// person can still open it and answer.
    func card(forSession id: String) -> FocusCard? {
        guard let session = sessions.first(where: { $0.id == id }), case let .asking(ask) = session.state else {
            return nil
        }
        let card = FocusCard(session: session, ask: ask)
        return isHidden(card) ? nil : card
    }

    /// How many views read at the page's rate right now; a widget's begin
    /// and end must leave it where they found it.
    var viewerCount: Int { viewers }

    /// When a card's question was first read off its session's screen.
    func waitingSince(_ card: FocusCard) -> Date? { firstSeen[card.id] }

    var workingCount: Int {
        sessions.filter { if case .working = $0.state { return true } else { return false } }.count
    }

    func begin(model: AppModel) {
        viewers += 1
        startLoop()
    }

    /// Takes a viewer without starting the loop, for tests of who counts.
    func beginForTests() {
        viewers += 1
    }

    func end() {
        viewers = max(0, viewers - 1)
        stopLoopIfUnused()
    }

    /// The island reads with no page on screen, so it reads less often.
    func setWatching(_ watching: Bool) {
        self.watching = watching
        if watching { startLoop() } else { stopLoopIfUnused() }
    }

    static func reads(tick: Int, viewers: Int) -> Bool {
        viewers > 0 || tick % idleEvery == 0
    }

    private func startLoop() {
        guard loop == nil, !DemoMode.isActive else { return }
        loop = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                if self.readsNext || Self.reads(tick: tick, viewers: self.viewers), let model = AppModel.shared {
                    await self.poll(model: model)
                }
                tick += 1
                try? await Task.sleep(for: Self.tick)
            }
        }
    }

    private func stopLoopIfUnused() {
        guard viewers == 0, !watching else { return }
        loop?.cancel()
        loop = nil
    }

    struct Targets {
        var local: [FocusSession] = []
        var remote: [String: [FocusSession]] = [:]
    }

    func targets(model: AppModel) -> Targets {
        var targets = Targets()
        for session in model.localSessions {
            let harnesses = model.localSessionHarnesses[LocalSessionScan.multiplexerName(of: session)] ?? []
            guard AgentScreenReaders.canRead(harnesses) else { continue }
            targets.local.append(FocusSession(
                item: .localSession(name: session.handle, path: session.path),
                target: .local(session: session.handle, path: session.path),
                workspace: Workspace.local.name, name: session.name, harnesses: harnesses, state: .idle))
        }
        for workspace in model.visibleWorkspaces where workspace.alias != Workspace.local.alias {
            let alias = workspace.alias
            guard model.pollPauses[alias] == nil, model.loginHold(alias: alias) == nil else { continue }
            let found = model.sessions(in: alias).filter { AgentScreenReaders.canRead($0.harnesses) }.map {
                FocusSession(
                    item: .session(alias: alias, name: $0.name), target: .remote(alias: alias, session: $0.name),
                    workspace: workspace.name, name: $0.name, harnesses: $0.harnesses, state: .idle)
            }
            if !found.isEmpty { targets.remote[alias] = found }
        }
        return targets
    }

    func poll(model: AppModel) async {
        readsNext = false
        let targets = targets(model: model)
        let date = now()
        let readsRemote = ticks % (viewers > 0 ? Self.remoteEvery : Self.idleRemoteEvery) == 0
        ticks += 1
        let remote = readsRemote
            ? targets.remote.filter { (remoteRetryAfter[$0.key] ?? .distantPast) < date } : [:]
        let source = source
        let local = targets.local
        let read = await Task.detached { () -> (screens: [String: AgentCapture], failures: [String: FocusReadFailure]) in
            var screens: [String: AgentCapture] = [:]
            var failures: [String: FocusReadFailure] = [:]
            for session in local {
                let name = Zmx.sessionName(from: session.target.session, socketDirectory: Zmx.socketDirectory())
                if let screen = try? source.localScreen(session: name) { screens[session.id] = screen }
            }
            for alias in remote.keys.sorted() {
                let sessions = remote[alias] ?? []
                do {
                    let found = try source.remoteScreens(alias: alias, sessions: sessions.map(\.name))
                    for session in sessions { screens[session.id] = found[session.name] }
                } catch let failure as FocusReadFailure {
                    failures[alias] = failure
                } catch {
                    failures[alias] = FocusReadFailure(exitCode: 255, stderr: "\(error)")
                }
            }
            return (screens, failures)
        }.value
        for (alias, failure) in read.failures {
            remoteRetryAfter[alias] = now().addingTimeInterval(Self.remoteRetry)
            if let known = SSHFailure.classify(exitCode: failure.exitCode, stderr: failure.stderr) {
                model.noteSSHFailure(alias: alias, known)
            }
        }
        apply(targets: targets, captures: read.screens)
    }

    func apply(targets: Targets, screens: [String: String]) {
        apply(targets: targets, captures: screens.mapValues { AgentCapture(screen: $0) })
    }

    func apply(targets: Targets, captures screens: [String: AgentCapture]) {
        let all = targets.local + targets.remote.keys.sorted().flatMap { targets.remote[$0] ?? [] }
        var next: [FocusSession] = []
        var nextReadings: [String: AgentScreenReading] = [:]
        let readDate = now()
        for var session in all {
            let fresh = screens[session.id].flatMap { AgentScreenReaders.read($0, harnesses: session.harnesses) }
            guard var reading = fresh ?? readings[session.id] else { continue }
            if fresh != nil {
                readAt[session.id] = readDate
                awaitingRead.remove(session.id)
            } else if readDate.timeIntervalSince(readAt[session.id] ?? readDate) > Self.staleAfter,
                      case .asking = reading.state {
                reading.state = .idle
            }
            session.state = reading.state
            session.transcript = reading.transcript
            session.lastPrompt = reading.lastPrompt
            session.footer = reading.footer
            nextReadings[session.id] = reading
            next.append(session)
        }
        readings = nextReadings
        readAt = readAt.filter { nextReadings[$0.key] != nil }
        awaitingRead = awaitingRead.filter { nextReadings[$0] != nil }
        let date = now()
        let live = Set(next.compactMap { session -> String? in
            guard case let .asking(ask) = session.state else { return nil }
            return FocusCard(session: session, ask: ask).id
        })
        for id in live where firstSeen[id] == nil { firstSeen[id] = date }
        firstSeen = firstSeen.filter { live.contains($0.key) }
        let keptSuggestions = suggestions.filter { live.contains($0.key) }
        if keptSuggestions != suggestions { suggestions = keptSuggestions }
        let keptDismissed = dismissed.intersection(live)
        if keptDismissed != dismissed { dismissed = keptDismissed }
        let keptAnswered = answered.filter { $0.value > date }
        if keptAnswered != answered { answered = keptAnswered }
        if next != sessions { sessions = next }
        if !hasRead { hasRead = true }
        for card in cards { suggest(for: card) }
    }

    static let suggestingAtOnce = 2

    /// Asked once per card that waits, as soon as it is read, so the answers
    /// are there when the person opens it. Each ask is a model run: a menu
    /// brings its own options and gets none, and only two run at a time.
    func suggest(for card: FocusCard) {
        guard let suggester, card.ask.kind == .finished,
              suggestions[card.id] == nil, !suggesting.contains(card.id),
              suggesting.count < Self.suggestingAtOnce
        else { return }
        suggesting.insert(card.id)
        let message = card.ask.context
        let id = card.id
        Task.detached { [weak self] in
            let found = (try? suggester.suggest(for: message)) ?? []
            await self?.suggested(found, for: id)
        }
    }

    private func suggested(_ replies: [String], for id: String) {
        suggesting.remove(id)
        suggestions[id] = replies
        for card in cards { suggest(for: card) }
    }

    typealias Uploader = @Sendable (Data, UploadName, TerminalKind, UploadStoragePolicy) throws -> String

    static let liveUploader: Uploader = { data, name, kind, policy in
        try FileUploadService(runner: ProcessRunner(), storagePolicy: policy).store(data, name: name, on: kind)
    }

    /// Each file goes to the machine that runs the session, as a pane's
    /// uploads do, and `insert` gets the quoted paths for the answer.
    func attach(
        _ attachments: [FocusAttachment], to card: FocusCard, policy: UploadStoragePolicy,
        uploader: @escaping Uploader = FocusStore.liveUploader, insert: @escaping @MainActor (String) -> Void
    ) {
        let session = card.session.id
        guard !attachments.isEmpty, !attaching.contains(session) else { return }
        attaching.insert(session)
        sendErrors[session] = nil
        let kind = card.session.item.terminalKind
        let date = now()
        let transfer = AppModel.shared?.beginTransfer(label: "Sending to \(card.session.name)", total: 0)
        Task.detached { [weak self] in
            var paths: [String] = []
            var failure: String?
            for attachment in attachments {
                do {
                    let (data, original): (Data, String)
                    switch attachment {
                    case let .file(url):
                        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else {
                            failure = "\(url.lastPathComponent) is a folder"
                            continue
                        }
                        (data, original) = (try Data(contentsOf: url, options: .alwaysMapped), url.lastPathComponent)
                    case let .image(bitmap):
                        (data, original) = (bitmap, FileUpload.pastedImageName)
                    }
                    paths.append(try uploader(data, UploadName.make(original: original, date: date), kind, policy))
                } catch {
                    failure = "\(error)"
                }
            }
            await self?.attached(paths, failure: failure, session: session, transfer: transfer, insert: insert)
        }
    }

    private func attached(
        _ paths: [String], failure: String?, session: String, transfer: UUID?, insert: @MainActor (String) -> Void
    ) {
        attaching.remove(session)
        if let transfer { AppModel.shared?.endTransfer(transfer) }
        if let failure { sendErrors[session] = failure }
        if !paths.isEmpty { insert(FileUpload.typedText(for: paths)) }
    }

    func dismiss(_ card: FocusCard) {
        dismissed.insert(card.id)
    }

    func choose(_ option: AgentAsk.Option, on card: FocusCard) {
        let input = input
        let target = card.session.target
        deliver(card) { try input.type(String(option.number), into: target) }
    }

    func reply(_ text: String, to card: FocusCard) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let input = input
        let target = card.session.target
        let kind = card.ask.kind
        let opener = card.ask.freeTextOption?.number
        deliver(card) {
            if kind == .choice {
                if let opener {
                    try input.type(String(opener), into: target)
                } else {
                    try input.pressEscape(in: target)
                }
                try await Task.sleep(for: Self.menuSettle)
            }
            try input.submit(text, into: target)
        }
    }

    private func deliver(_ card: FocusCard, _ work: @escaping @Sendable () async throws -> Void) {
        answered[card.id] = now().addingTimeInterval(Self.answeredHold)
        sendErrors[card.session.id] = nil
        Task.detached { [weak self] in
            do {
                try await work()
            } catch {
                await self?.failed(card, "\(error)")
            }
        }
    }

    private func failed(_ card: FocusCard, _ message: String) {
        answered[card.id] = nil
        sendErrors[card.session.id] = message
    }

    func addQuickReply(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !quickReplies.contains(text) else { return }
        quickReplies.append(text)
        defaults?.set(quickReplies, forKey: Self.repliesKey)
    }

    func removeQuickReply(_ text: String) {
        quickReplies.removeAll { $0 == text }
        defaults?.set(quickReplies, forKey: Self.repliesKey)
    }
}
