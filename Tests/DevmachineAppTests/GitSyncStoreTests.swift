import XCTest
import DevmachineCore
@testable import DevmachineApp

private final class SyncRunner: CommandRunner, @unchecked Sendable {
    typealias Reply = (stdout: String, stderr: String, exitCode: Int32)

    private let lock = NSLock()
    private var sent: [String] = []
    private let snapshot: String
    private let reply: Reply

    init(snapshot: String, reply: Reply = ("", "", 0)) {
        self.snapshot = snapshot
        self.reply = reply
    }

    func run(executable: String, args: [String], environment: [String: String]?) throws -> String {
        try runCapturing(executable: executable, args: args, environment: environment).stdout
    }

    func runCapturing(executable: String, args: [String], environment: [String: String]?) throws -> Reply {
        let command = args.last ?? ""
        lock.lock()
        sent.append(command)
        lock.unlock()
        if command.contains("rev-parse --show-toplevel") { return (snapshot, "", 0) }
        return reply
    }

    /// What was sent besides the reads.
    var writes: [String] {
        lock.lock()
        defer { lock.unlock() }
        return sent.filter { !$0.contains("rev-parse --show-toplevel") }
    }

    var reads: Int {
        lock.lock()
        defer { lock.unlock() }
        return sent.filter { $0.contains("rev-parse --show-toplevel") }.count
    }
}

@MainActor
private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            XCTFail("condition never became true")
            return
        }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
}

@MainActor
final class GitSyncStoreTests: XCTestCase {
    private let target = CommandTarget.remote(alias: "acme-devmachine", session: "dash")

    private func output(upstream: Bool = true, ahead: Int = 1, dirty: Bool = true) -> String {
        var status = [
            "/home/alice/dev/dash",
            "# branch.oid 1a2b3c4d5e6f7a8b",
            "# branch.head main",
        ]
        if upstream {
            status += ["# branch.upstream origin/main", "# branch.ab +\(ahead) -0"]
        }
        if dirty {
            status.append("1 .M N... 100644 100644 100644 aaa bbb Sources/App.swift")
        }
        return status.joined(separator: "\n") + """

        \u{1e}
        worktree /home/alice/dev/dash
        HEAD 1a2b3c4d5e6f7a8b
        branch refs/heads/main
        \u{1e}
        1a2b3c4\u{1f}Add the git tab\u{1f}alice\u{1f}2 hours ago\u{1f}HEAD -> main
        """
    }

    private func started(_ runner: SyncRunner, demo: Bool = false) async throws -> GitStore {
        let store = GitStore(host: HostRunner(remote: RemoteService(runner: runner)), demo: demo)
        store.start(target)
        try await waitUntil { store.snapshot != nil }
        return store
    }

    func testPullFastForwardsTheRepositoryOnScreenAndReadsAgain() async throws {
        let runner = SyncRunner(snapshot: output())
        let store = try await started(runner)
        defer { store.stop() }

        store.pull()
        XCTAssertEqual(store.syncing, .pull)
        try await waitUntil { store.syncing == nil && runner.reads == 2 }

        XCTAssertEqual(runner.writes, ["GIT_TERMINAL_PROMPT=0 git -C '/home/alice/dev/dash' pull --ff-only"])
        XCTAssertNil(store.syncFailure)
    }

    func testPushSendsAPlainPush() async throws {
        let runner = SyncRunner(snapshot: output())
        let store = try await started(runner)
        defer { store.stop() }

        store.push()
        try await waitUntil { store.syncing == nil && !runner.writes.isEmpty }

        XCTAssertEqual(runner.writes, ["GIT_TERMINAL_PROMPT=0 git -C '/home/alice/dev/dash' push"])
    }

    func testCommitStagesEverythingWithTheQuotedMessage() async throws {
        let runner = SyncRunner(snapshot: output())
        let store = try await started(runner)
        defer { store.stop() }

        store.commit(message: "Fix alice's login")
        try await waitUntil { store.syncing == nil && !runner.writes.isEmpty }

        XCTAssertEqual(runner.writes, [
            "git -C '/home/alice/dev/dash' add -A"
                + " && git -C '/home/alice/dev/dash' commit -m 'Fix alice'\\''s login'",
        ])
    }

    func testNothingRunsThatTheSnapshotDoesNotAllow() async throws {
        let runner = SyncRunner(snapshot: output(upstream: false, dirty: false))
        let store = try await started(runner)
        defer { store.stop() }

        store.pull()
        store.push()
        store.commit(message: "Nothing changed")
        store.commit(message: "  ")

        XCTAssertNil(store.syncing)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(runner.writes, [])
    }

    func testASecondActionWaitsForTheFirst() async throws {
        let runner = SyncRunner(snapshot: output())
        let store = try await started(runner)
        defer { store.stop() }

        store.pull()
        store.push()
        try await waitUntil { store.syncing == nil && !runner.writes.isEmpty }
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(runner.writes.count, 1)
        XCTAssertTrue(runner.writes[0].hasSuffix("pull --ff-only"))
    }

    func testAFailureKeepsWhatGitSaid() async throws {
        let runner = SyncRunner(
            snapshot: output(), reply: ("", "! [rejected] main -> main (fetch first)", 1))
        let store = try await started(runner)
        defer { store.stop() }

        store.push()
        try await waitUntil { store.syncFailure != nil }

        XCTAssertNil(store.syncing)
        XCTAssertEqual(store.syncFailure?.title, "Push failed")
        XCTAssertEqual(store.syncFailure?.details, "! [rejected] main -> main (fetch first)")
    }

    func testDemoModeRunsNothing() async throws {
        let runner = SyncRunner(snapshot: output())
        let store = GitStore(host: HostRunner(remote: RemoteService(runner: runner)), demo: true)
        defer { store.stop() }
        store.seedDemo(GitSnapshot(root: "/home/alice/dev/dash", upstream: "origin/main", ahead: 1, dirtyFiles: 1))
        store.start(target)

        store.pull()
        store.push()
        store.commit(message: "Demo")

        XCTAssertEqual(store.snapshot?.root, "/home/alice/dev/dash")
        XCTAssertNil(store.syncing)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(runner.writes, [])
        XCTAssertEqual(runner.reads, 0)
    }

    func testLeavingTheSessionForgetsTheActionOnItsWay() async throws {
        let runner = SyncRunner(snapshot: output())
        let store = try await started(runner)

        store.pull()
        store.stop()

        XCTAssertNil(store.syncing)
        XCTAssertNil(store.syncFailure)
    }
}
