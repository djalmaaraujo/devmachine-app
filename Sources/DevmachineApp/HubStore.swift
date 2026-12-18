import Combine
import Foundation
import DevmachineCore

/// Follows the network's hub, when the configuration names one (`hub.yml`),
/// by keeping `devmachine hub events` running: the CLI signs with this
/// device's key, reconnects on its own and prints one event per line. The
/// app learns which machines have a sentinel online without asking any of
/// them over SSH.
@MainActor
final class HubStore: ObservableObject {
    static let shared = HubStore()

    @Published private(set) var presence = HubPresence()

    /// Called with each machine whose sentinel just came online.
    var onSentinelOnline: ((String) -> Void)?

    private let cli: @Sendable () throws -> DevmachineCLI
    private let fileExists: @Sendable (String) -> Bool
    private var process: Process?
    private var buffer = Data()
    private var started = false
    private var restartTask: Task<Void, Never>?
    /// True while launch() reads hub.yml, before any process exists.
    private var isLaunching = false

    /// How long to wait before starting the CLI again after it stopped: it
    /// reconnects by itself, so it stops only when the hub refuses this
    /// device's key, and asking again at once would be refused again.
    static let restartDelay: TimeInterval = 300

    init(
        cli: @escaping @Sendable () throws -> DevmachineCLI = { try DevmachineCLI.resolve() },
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.cli = cli
        self.fileExists = fileExists
    }

    /// Idempotent. Does nothing in the demo, or when no hub is configured.
    /// Called again while not following (no hub when it first looked), it
    /// looks again: Settings → Hub calls it after a hub is added.
    func start() {
        guard !DemoMode.isActive else { return }
        if started {
            // Not following: no hub when it last looked. Looking now, or a
            // restart already waiting, is left alone, so two `hub events`
            // never run at once.
            if process == nil, !isLaunching {
                restartTask?.cancel()
                restartTask = nil
                launch()
            }
            return
        }
        started = true
        launch()
    }

    func stop() {
        restartTask?.cancel()
        process?.terminate()
        process = nil
        started = false
    }

    private func launch() {
        guard !isLaunching, process == nil else { return }
        isLaunching = true
        let cli = self.cli
        let fileExists = self.fileExists
        Task {
            defer { self.isLaunching = false }
            let command = await Task.detached { () -> (DevmachineCLI, String)? in
                guard let cli = try? cli(), let directory = try? cli.configPath().path,
                      HubConfig.isConfigured(configDirectory: directory, fileExists: fileExists)
                else { return nil }
                return (cli, directory)
            }.value
            guard let (cli, _) = command, self.started else { return }
            self.spawn(cli)
        }
    }

    private func spawn(_ cli: DevmachineCLI) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli.executable)
        process.arguments = ["hub", "events"]
        process.environment = cli.environment()
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            Task { @MainActor in self?.receive(chunk) }
        }
        process.terminationHandler = { [weak self] ended in
            let status = ended.terminationStatus
            Task { @MainActor in self?.ended(status: status) }
        }
        do {
            try process.run()
            self.process = process
            AppLog.shared.info("hub", "following the hub's events")
        } catch {
            AppLog.shared.warning("hub", "could not start hub events: \(error.localizedDescription)")
        }
    }

    private func receive(_ chunk: Data) {
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let event = HubEvent.parse(line) else { continue }
            apply(event)
        }
    }

    func apply(_ event: HubEvent) {
        var next = presence
        let cameOnline = next.apply(event)
        if next != presence { presence = next }
        for machine in cameOnline { onSentinelOnline?(machine) }
    }

    private func ended(status: Int32) {
        process = nil
        buffer.removeAll()
        apply(.hub(connected: false, error: "hub events stopped (exit \(status))"))
        AppLog.shared.warning("hub", "hub events stopped with exit \(status); trying again in \(Int(Self.restartDelay))s")
        guard started else { return }
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.restartDelay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.started else { return }
            self.launch()
        }
    }
}
