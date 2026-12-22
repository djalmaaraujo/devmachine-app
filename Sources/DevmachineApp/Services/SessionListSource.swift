import Foundation
import DevmachineCore

struct LocalSessionSnapshot: Equatable, Sendable {
    let sessions: [ZmxSession]
    let harnesses: [String: Set<HarnessID>]
    var indicators: [String: SessionIndicators] = [:]
}

protocol SessionListSource: Sendable {
    /// True when `sessions(for: [Workspace])` asks every workspace in one
    /// call. False means it logs into each one in turn, so the app keeps its
    /// slower sweep that stops at a paused workspace.
    var asksAllAtOnce: Bool { get }
    func sessions(for workspace: Workspace, settings: AppSettings) throws -> [TmuxSession]
    func sessions(
        for workspaces: [Workspace], settings: AppSettings
    ) -> [String: Result<[TmuxSession], any Error>]
    func localSessions(settings: AppSettings) throws -> LocalSessionSnapshot
}

extension SessionListSource {
    var asksAllAtOnce: Bool { false }

    /// Keyed by workspace alias. A source that can ask every workspace in one
    /// call overrides this.
    func sessions(
        for workspaces: [Workspace], settings: AppSettings
    ) -> [String: Result<[TmuxSession], any Error>] {
        var results: [String: Result<[TmuxSession], any Error>] = [:]
        for workspace in workspaces {
            results[workspace.alias] = Result { try sessions(for: workspace, settings: settings) }
        }
        return results
    }
}

/// Keeps today's SSH and local multiplexer transport behind domain snapshots.
struct CommandSessionSource: SessionListSource {
    let store: SessionStore
    let localRunner: any CommandRunner
    let zmx: ZmxBinaries?
    let facade: SessionHarnessFacade

    init(
        store: SessionStore = SessionStore(runner: ProcessRunner()),
        localRunner: any CommandRunner = ProcessRunner(),
        zmx: ZmxBinaries? = LocalTools.zmx(),
        facade: SessionHarnessFacade = SessionHarnessFacade()
    ) {
        self.store = store
        self.localRunner = localRunner
        self.zmx = zmx
        self.facade = facade
    }

    func sessions(for workspace: Workspace, settings: AppSettings) throws -> [TmuxSession] {
        try store.sessions(for: workspace, processNames: facade.processNames)
    }

    func localSessions(settings: AppSettings) throws -> LocalSessionSnapshot {
        guard let zmx else { return LocalSessionSnapshot(sessions: [], harnesses: [:]) }
        let runner = localRunner
        let listing = zmx.listing { LocalTools.zmxList($0, runner: runner) } ?? ""
        let sessions = ZmxListParser.parse(listing)
        var entries: [ProcessTree.Entry] = []
        if !sessions.isEmpty,
           let processes = try? localRunner.run(
            executable: "/bin/ps", args: ProcessTree.listArguments, environment: nil) {
            entries = ProcessTree.parse(processes)
        }
        let ages = sessions.isEmpty ? [:] : ElapsedTime.parse(
            (try? localRunner.run(
                executable: "/bin/ps", args: ElapsedTime.psArguments(sessions.map(\.pid)),
                environment: nil)) ?? "")
        var branches: [String: String?] = [:]
        for directory in Set(sessions.compactMap(\.directory)) {
            branches[directory] = branch(in: directory)
        }
        let indicators = Dictionary(
            sessions.map { session in
                (session.name, SessionIndicators(
                    path: session.directory,
                    branch: session.directory.flatMap { branches[$0] ?? nil },
                    ageSeconds: ages[session.pid]))
            },
            uniquingKeysWith: { first, _ in first })
        return LocalSessionSnapshot(
            sessions: sessions,
            harnesses: facade.detect(sessions: sessions, entries: entries),
            indicators: indicators)
    }

    private func branch(in directory: String) -> String? {
        guard let name = GitHead.branch(fromAbbrevRef: (try? localRunner.run(
            executable: "/usr/bin/git", args: GitHead.abbrevRefArguments(directory),
            environment: nil)) ?? "")
        else { return nil }
        guard name == "HEAD" else { return name }
        return GitHead.branch(fromAbbrevRef: (try? localRunner.run(
            executable: "/usr/bin/git", args: GitHead.shortSHAArguments(directory),
            environment: nil)) ?? "")
    }
}
