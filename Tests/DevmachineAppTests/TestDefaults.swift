import Foundation

/// A defaults suite of its own for one test, kept out of ~/Library/Preferences.
/// A suite named by an absolute path is stored at that path, so each test
/// process keeps its suites in one temporary folder and removes it on exit.
/// Named suites used to leave a .plist each in Preferences, and runs piled up
/// over a hundred thousand of them.
enum TestDefaults {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var started = false

    private static let root = FileManager.default.temporaryDirectory.appendingPathComponent("devmachine-test-defaults")
    private static let folder = root.appendingPathComponent(String(ProcessInfo.processInfo.processIdentifier))

    static func make(_ kind: String? = nil) -> UserDefaults {
        UserDefaults(suiteName: name(kind))!
    }

    static func name(_ kind: String? = nil) -> String {
        start()
        let file = ["app.devmachine.mac.tests", kind, UUID().uuidString].compactMap { $0 }.joined(separator: ".")
        return folder.appendingPathComponent(file).path
    }

    private static func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !started else { return }
        started = true
        removeLeftovers()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        atexit { try? FileManager.default.removeItem(at: TestDefaults.folder) }
    }

    /// Folders of runs that crashed, an hour old at least, so a test process
    /// running beside this one keeps its own.
    private static func removeLeftovers() {
        let cutoff = Date().addingTimeInterval(-3600)
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < cutoff { try? fm.removeItem(at: url) }
        }
    }
}
