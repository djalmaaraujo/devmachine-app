import Foundation
import XCTest
@testable import DevmachineCore

/// The two multiplexers the app ships, side by side in one socket directory,
/// as they are on a Mac the day the app updates. Runs only where
/// `scripts/fetch_zmx.sh` has put both binaries in `vendor/zmx`.
final class ZmxVersionsTests: XCTestCase {
    private var directory = ""
    private var current = ""
    private var legacy = ""

    override func setUpWithError() throws {
        let vendor = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("vendor/zmx")
        current = vendor.appendingPathComponent("zmx").path
        legacy = vendor.appendingPathComponent("zmx-legacy").path
        guard FileManager.default.isExecutableFile(atPath: current),
              FileManager.default.isExecutableFile(atPath: legacy)
        else { throw XCTSkip("run scripts/fetch_zmx.sh to test the two versions") }
        // Short, because a socket path cannot exceed 103 bytes.
        directory = "/tmp/zmxv-\(UUID().uuidString.prefix(6))"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        for (binary, name) in [(current, "new"), (legacy, "old")] {
            _ = run(binary, ["kill", name, "--force"])
        }
        try? FileManager.default.removeItem(atPath: directory)
    }

    /// Starts a detached session. Its output goes nowhere: the session's
    /// daemon would hold a pipe open for as long as it lives.
    private func start(_ binary: String, _ name: String, _ script: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["run", name, "-d", "sh", "-c", script]
        process.environment = ["ZMX_DIR": directory, "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }

    @discardableResult
    private func run(_ binary: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = args
        process.environment = ["ZMX_DIR": directory, "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    private func waitFor(_ condition: () -> Bool) {
        for _ in 0..<50 {
            if condition() { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    func testSessionsOfBothVersionsAreListedAndReachedThroughTheirOwn() throws {
        let script = "printf '\\033]8;;https://example.com/x\\033\\\\Mockup\\033]8;;\\033\\\\\\n'; sleep 30"
        start(legacy, "old", script)
        start(current, "new", script)
        let both = ZmxBinaries(current: current, legacy: legacy)
        let list: (String) -> String? = { self.run($0, ["ls"]) }
        waitFor { ZmxListParser.parse(both.listing(list) ?? "").count == 2 }

        XCTAssertEqual(ZmxListParser.parse(both.listing(list) ?? "").map(\.name).sorted(), ["new", "old"])
        XCTAssertEqual(both.holder(of: "old", list), legacy)
        XCTAssertEqual(both.holder(of: "new", list), current)
        XCTAssertEqual(both.holder(of: "fresh", list), current)

        // Once the old session ends, the old binary is not asked again.
        run(legacy, ["kill", "old", "--force"])
        waitFor { ZmxListParser.unreachable(self.run(current, ["ls"]) ?? "").isEmpty }
        var asked: [String] = []
        _ = both.listing { asked.append($0); return list($0) }
        XCTAssertEqual(asked, [current])

        // What a pane gets back when it reattaches: the current version keeps
        // the hyperlink, which is why it starts every new session.
        waitFor { (self.run(current, ["history", "new", "--vt"]) ?? "").contains("Mockup") }
        XCTAssertTrue((run(current, ["history", "new", "--vt"]) ?? "").contains("\u{1b}]8;;https://example.com/x"))
    }
}
