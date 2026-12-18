import Foundation
import DevmachineCore

/// Settings → Hub: where the network stands (this Mac trusted, the hubs,
/// each machine's sentinel) and the steps that move it on. Every step is one
/// or two CLI commands, run in the background with their output in a log.
@MainActor
final class HubSetupStore: ObservableObject {
    static let shared = HubSetupStore()

    @Published private(set) var identity: HubIdentity?
    @Published private(set) var hubs: [HubListing] = []
    @Published private(set) var machines: [CLIConfigMachine] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?
    /// The CLI has `hub deploy`. Nil until asked.
    @Published private(set) var cliHasHubs: Bool?
    /// What is running now, such as "Running a hub on main".
    @Published private(set) var running: String?
    @Published private(set) var log: [String] = []
    @Published private(set) var lastFailed = false

    private let cli: @Sendable () throws -> DevmachineCLI
    /// Runs after each step: the app starts following the hub once there is
    /// one. Tests replace it, so they never start the real CLI.
    var afterRun: @MainActor () -> Void = { HubStore.shared.start() }

    init(cli: @escaping @Sendable () throws -> DevmachineCLI = { try DevmachineCLI.resolve() }) {
        self.cli = cli
    }

    func progress(sentinels: [String: Bool]) -> HubSetupProgress {
        HubSetupProgress(
            identity: identity, hubs: hubs, machines: machines.filter { !$0.isSelf }.map(\.name), sentinels: sentinels)
    }

    /// A load asked for while one runs: it runs again when that one ends, so
    /// the state after a step is never the state from before it.
    private var reloadPending = false

    func load() {
        guard !DemoMode.isActive else { return }
        if isLoading {
            reloadPending = true
            return
        }
        isLoading = true
        let cli = self.cli
        Task {
            let result = await Task.detached { () -> Result<(Bool, HubIdentity?, [HubListing], [CLIConfigMachine]), Error> in
                do {
                    let c = try cli()
                    let has = HubOffer.cliHasHubs(helpOutput: c.hubHelp())
                    let machines = try c.listConfigMachines()
                    guard has else { return .success((false, nil, [], machines)) }
                    return .success((true, try? c.hubIdentity(), try c.hubStatus(), machines))
                } catch {
                    return .failure(error)
                }
            }.value
            switch result {
            case let .success((has, identity, hubs, machines)):
                cliHasHubs = has
                self.identity = identity
                self.hubs = hubs
                self.machines = machines
                loadError = nil
            case let .failure(error):
                loadError = PackageGateMessage.friendly(for: error)
            }
            isLoading = false
            if reloadPending {
                reloadPending = false
                load()
            }
        }
    }

    func trustMac(name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        run("Trusting this Mac as \(name)", HubCommands.trustMac(name: name))
    }

    func deployHub(on machine: String) {
        run("Running a hub on \(machine)", [HubCommands.deployHub(machine: machine)])
    }

    func removeHub(on machine: String) {
        run("Removing the hub on \(machine)", [HubCommands.removeHub(machine: machine)])
    }

    func deploySentinels(on machines: [String]) {
        guard !machines.isEmpty else { return }
        let title = machines.count == 1 ? "Installing the sentinel on \(machines[0])" : "Installing \(machines.count) sentinels"
        run(title, machines.map(HubCommands.deploySentinel(machine:)), keepGoing: true)
    }

    /// Runs the commands in order, each line of output into the log. With
    /// keepGoing, a failed command (a machine that is off) does not stop the
    /// rest. Reloads at the end, and starts following the hub once there is one.
    private func run(_ title: String, _ commands: [[String]], keepGoing: Bool = false) {
        guard running == nil, !DemoMode.isActive else { return }
        running = title
        lastFailed = false
        log = []
        let cli = self.cli
        Task {
            var failed = false
            for arguments in commands {
                log.append("$ devmachine " + arguments.joined(separator: " "))
                let outcome = await Task.detached { () -> Result<String, Error> in
                    Result { try cli().hubCommand(arguments) }
                }.value
                switch outcome {
                case let .success(output):
                    log.append(contentsOf: output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
                case let .failure(error):
                    failed = true
                    log.append(PackageGateMessage.friendly(for: error))
                    AppLog.shared.warning("hub", "\(title): \(error.localizedDescription)")
                }
                if failed && !keepGoing { break }
            }
            lastFailed = failed
            running = nil
            load()
            afterRun()
        }
    }

    /// Takes another store's state, for a render of Settings → Hub.
    func adopt(_ other: HubSetupStore) {
        identity = other.identity
        hubs = other.hubs
        machines = other.machines
        cliHasHubs = other.cliHasHubs
        loadError = other.loadError
        log = other.log
        running = other.running
    }
}
