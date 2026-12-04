import XCTest
@testable import DevmachineCore

final class GitSyncTests: XCTestCase {
    private func snapshot(
        branch: String? = "main", upstream: String? = "origin/main", ahead: Int = 0, dirtyFiles: Int = 0
    ) -> GitSnapshot {
        GitSnapshot(
            root: "/home/alice/dev/dash", branch: branch, upstream: upstream, ahead: ahead, dirtyFiles: dirtyFiles)
    }

    func testPullOnlyFastForwardsAndNeverAsksForAPassword() {
        XCTAssertEqual(
            GitSync.pullCommand(root: "/home/alice/dev/dash"),
            "GIT_TERMINAL_PROMPT=0 git -C '/home/alice/dev/dash' pull --ff-only")
    }

    func testPushIsNeverForced() {
        let command = GitSync.pushCommand(root: "/home/alice/dev/dash")

        XCTAssertEqual(command, "GIT_TERMINAL_PROMPT=0 git -C '/home/alice/dev/dash' push")
        XCTAssertFalse(command.contains("force"))
    }

    func testCommitStagesEverythingAndQuotesTheMessage() {
        XCTAssertEqual(
            GitSync.commitCommand(root: "/home/alice/my repo", message: "  Fix alice's login; rm -rf $HOME\n"),
            "git -C '/home/alice/my repo' add -A"
                + " && git -C '/home/alice/my repo' commit -m 'Fix alice'\\''s login; rm -rf $HOME'")
    }

    func testCommitNeedsAMessage() {
        XCTAssertNil(GitSync.commitCommand(root: "/home/alice/dev/dash", message: " \n "))
    }

    func testCommitNeedsChanges() {
        XCTAssertNotNil(GitSync.block(.commit, in: snapshot()))
        XCTAssertNil(GitSync.block(.commit, in: snapshot(dirtyFiles: 2)))
    }

    func testPullNeedsAnUpstream() {
        XCTAssertNotNil(GitSync.block(.pull, in: snapshot(upstream: nil)))
        XCTAssertNil(GitSync.block(.pull, in: snapshot()))
    }

    func testPushNeedsABranchAnUpstreamAndCommitsAhead() {
        XCTAssertNotNil(GitSync.block(.push, in: snapshot(branch: nil, ahead: 1)))
        XCTAssertNotNil(GitSync.block(.push, in: snapshot(upstream: nil, ahead: 1)))
        XCTAssertNotNil(GitSync.block(.push, in: snapshot()))
        XCTAssertNil(GitSync.block(.push, in: snapshot(ahead: 1)))
    }
}
