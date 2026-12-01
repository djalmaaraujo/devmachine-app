import SwiftUI
import DevmachineCore

protocol FocusHookFiles: Sendable {
    /// `machine` is a workspace's alias, or nil for this Mac.
    func settings(machine: String?) throws -> Data?
    func install(script: Data, settings: Data, machine: String?) throws
}

struct LiveFocusHookFiles: FocusHookFiles {
    private var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }

    func settings(machine: String?) throws -> Data? {
        guard let machine else { return try? Data(contentsOf: home.appendingPathComponent(FocusHooks.settingsPath)) }
        let result = try RemoteService().runCapturing(alias: machine, args: [RemoteCommands.readClaudeSettings])
        guard result.exitCode == 0 else { throw FocusReadFailure(exitCode: result.exitCode, stderr: result.stderr) }
        return result.stdout.isEmpty ? nil : Data(result.stdout.utf8)
    }

    func install(script: Data, settings: Data, machine: String?) throws {
        if let machine {
            let result = try RemoteService().runCapturing(
                alias: machine, args: [RemoteCommands.installFocusHooks(script: script, settings: settings)])
            guard result.exitCode == 0 else { throw FocusReadFailure(exitCode: result.exitCode, stderr: result.stderr) }
            return
        }
        let files = FileManager.default
        let folder = home.appendingPathComponent(FocusHooks.scriptFolder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(FocusHooks.scriptName)
        try script.write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let target = home.appendingPathComponent(FocusHooks.settingsPath)
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let old = try? Data(contentsOf: target) {
            try old.write(to: target.appendingPathExtension("before-devmachine"), options: .atomic)
        }
        try settings.write(to: target, options: .atomic)
    }
}

struct FocusHookMachine: Identifiable, Hashable {
    /// A workspace's alias, or nil for this Mac.
    let alias: String?
    let name: String
    var id: String { alias ?? "" }
}

/// Whether each machine's Claude Code reports to the app, and the one write
/// that makes it: asked for by the person, never on its own.
@MainActor
final class FocusHooksInstaller: ObservableObject {
    static let shared = FocusHooksInstaller()

    enum Status: Equatable {
        case installed
        case missing
        case failed(String)
    }

    @Published private(set) var status: [String: Status] = [:]
    @Published private(set) var busy: Set<String> = []

    private let files: any FocusHookFiles

    init(files: any FocusHookFiles = LiveFocusHookFiles()) {
        self.files = files
    }

    static func machines(of sessions: [FocusSession]) -> [FocusHookMachine] {
        var seen: Set<String> = []
        return sessions.compactMap { session -> FocusHookMachine? in
            let alias: String?
            if case let .remote(found, _) = session.target { alias = found } else { alias = nil }
            let machine = FocusHookMachine(alias: alias, name: session.workspace)
            return seen.insert(machine.id).inserted ? machine : nil
        }
    }

    func lacking(_ machines: [FocusHookMachine]) -> [FocusHookMachine] {
        machines.filter { status[$0.id] != nil && status[$0.id] != .installed }
    }

    /// One read per machine and app run, one machine at a time.
    func check(_ machines: [FocusHookMachine]) async {
        for machine in machines where status[machine.id] == nil && !busy.contains(machine.id) {
            busy.insert(machine.id)
            let files = files
            let found = await Task.detached { () -> Status? in
                do {
                    return FocusHooks.isInstalled(settings: try files.settings(machine: machine.alias))
                        ? .installed : .missing
                } catch {
                    return nil
                }
            }.value
            busy.remove(machine.id)
            if let found { status[machine.id] = found }
        }
    }

    func install(on machine: FocusHookMachine) async {
        guard !busy.contains(machine.id) else { return }
        busy.insert(machine.id)
        let files = files
        let result = await Task.detached { () -> Status in
            do {
                let merged = try FocusHooks.merged(settings: try files.settings(machine: machine.alias))
                try files.install(script: Data(FocusHooks.script.utf8), settings: merged, machine: machine.alias)
                return .installed
            } catch is FocusHooks.UnreadableSettings {
                return .failed("its Claude settings file is not valid JSON")
            } catch let failure as FocusReadFailure {
                return .failed(failure.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                return .failed("\(error)")
            }
        }.value
        busy.remove(machine.id)
        status[machine.id] = result
    }
}

/// Shown only for machines whose Claude Code does not report yet.
struct FocusHooksRow: View {
    let machines: [FocusHookMachine]
    @ObservedObject var installer: FocusHooksInstaller = .shared
    @Environment(\.dmMetrics) private var m
    @State private var asking: FocusHookMachine?

    var body: some View {
        let lacking = installer.lacking(machines)
        if !lacking.isEmpty {
            FlowLayout {
                Text(verbatim: "Claude Code can report to this page itself, which is exact. Not set up on:")
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
                ForEach(lacking) { machine in
                    DMButton("Set up on \(machine.name)", variant: .outline) { asking = machine }
                        .disabled(installer.busy.contains(machine.id))
                    if case let .failed(reason) = installer.status[machine.id] {
                        Text(verbatim: "Failed: \(reason)")
                            .font(.dm(13))
                            .foregroundStyle(Color.dmDanger)
                            .textSelection(.enabled)
                    }
                }
            }
            .confirmationDialog(
                "Add the Devmachine hook to Claude Code on \(asking?.name ?? "")?",
                isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking
            ) { machine in
                Button("Set up") { Task { await installer.install(on: machine) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(verbatim: "It writes ~/\(FocusHooks.scriptFolder)/\(FocusHooks.scriptName) and adds it to "
                    + "~/\(FocusHooks.settingsPath), keeping a copy of the settings beside it. "
                    + "Sessions already running report after Claude Code restarts in them.")
            }
        }
    }
}
