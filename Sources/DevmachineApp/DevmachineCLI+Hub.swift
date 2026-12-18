import Foundation
import DevmachineCore

/// The CLI's hub, device and sentinel commands, for Settings → Hub.
extension DevmachineCLI {
    /// `hub --help`: whether this CLI has `hub deploy`.
    func hubHelp() -> String {
        let result = try? runner.runCapturing(executable: executable, args: ["hub", "--help"], environment: environment())
        return (result?.stdout ?? "") + (result?.stderr ?? "")
    }

    func hubStatus() throws -> [HubListing] {
        let result = try runner.runCapturing(
            executable: executable, args: ["hub", "status", "--format", "json"], environment: environment())
        try requireSuccess(result)
        return try HubListing.parse(Data(result.stdout.utf8))
    }

    func hubIdentity() throws -> HubIdentity {
        let device = try runner.runCapturing(
            executable: executable, args: ["device", "show", "--format", "json"], environment: environment())
        try requireSuccess(device)
        let auth = try runner.runCapturing(
            executable: executable, args: ["auth", "list", "--format", "json"], environment: environment())
        try requireSuccess(auth)
        return try HubIdentity.parse(device: Data(device.stdout.utf8), auth: Data(auth.stdout.utf8))
    }

    /// Runs one hub command and returns everything it printed, for the log.
    /// A failure throws with that output.
    func hubCommand(_ arguments: [String]) throws -> String {
        let result = try runner.runCapturing(executable: executable, args: arguments, environment: environment())
        try requireSuccess(result)
        return [result.stderr, result.stdout].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// The exact commands each step of Settings → Hub runs.
enum HubCommands {
    static func trustMac(name: String) -> [[String]] {
        [["device", "name", name], ["auth", "join"]]
    }

    static func deployHub(machine: String) -> [String] { ["hub", "deploy", machine] }
    static func deploySentinel(machine: String) -> [String] { ["sentinel", "deploy", machine] }
    static func removeHub(machine: String) -> [String] { ["hub", "undeploy", machine] }
}
