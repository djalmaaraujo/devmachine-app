import Foundation

/// One hub as `devmachine hub status --format json` lists it.
public struct HubListing: Decodable, Equatable, Sendable, Identifiable {
    public let name: String
    public let address: String
    public let answers: Bool
    public let error: String?

    public var id: String { name }

    public init(name: String, address: String, answers: Bool, error: String? = nil) {
        self.name = name
        self.address = address
        self.answers = answers
        self.error = error
    }

    private struct Status: Decodable { let hubs: [HubListing]? }

    /// The hubs in `hub status --format json`; an empty list when none.
    public static func parse(_ data: Data) throws -> [HubListing] {
        try JSONDecoder().decode(Status.self, from: data).hubs ?? []
    }
}

/// This Mac as the network knows it: `device show` and `auth list`.
public struct HubIdentity: Equatable, Sendable {
    /// The device's name, nil until `device name` gave it one.
    public let name: String?
    public let fingerprint: String
    /// Whether `auth.yml` trusts this device as a principal.
    public let trusted: Bool

    public init(name: String?, fingerprint: String, trusted: Bool) {
        self.name = name
        self.fingerprint = fingerprint
        self.trusted = trusted
    }

    private struct Device: Decodable {
        let name: String?
        let fingerprint: String
    }

    private struct Devices: Decodable {
        struct Entry: Decodable {
            let name: String
            let role: String
            let fingerprint: String
        }
        let devices: [Entry]?
    }

    /// Reads `device show --format json` and `auth list --format json`.
    public static func parse(device: Data, auth: Data) throws -> HubIdentity {
        let me = try JSONDecoder().decode(Device.self, from: device)
        let trusted = (try JSONDecoder().decode(Devices.self, from: auth).devices ?? [])
            .contains { $0.fingerprint == me.fingerprint && $0.role == "principal" }
        let name = me.name.flatMap { $0.isEmpty ? nil : $0 }
        return HubIdentity(name: name, fingerprint: me.fingerprint, trusted: trusted)
    }
}

/// Where the network stands on the way to hubs, step by step, so Settings can
/// say what is done and offer the next step.
public struct HubSetupProgress: Equatable, Sendable {
    public enum Step: Int, CaseIterable, Sendable {
        case trustMac, runHub, sentinels, done
    }

    public let identity: HubIdentity?
    public let hubs: [HubListing]
    /// Every machine but this Mac, by name.
    public let machines: [String]
    /// What the hub says of each machine's sentinel; missing means none.
    public let sentinels: [String: Bool]

    public init(identity: HubIdentity?, hubs: [HubListing], machines: [String], sentinels: [String: Bool]) {
        self.identity = identity
        self.hubs = hubs
        self.machines = machines
        self.sentinels = sentinels
    }

    public var macTrusted: Bool { identity?.trusted == true && identity?.name != nil }
    public var answeringHubs: Int { hubs.filter(\.answers).count }
    /// Machines that have no sentinel the hub knows of.
    public var machinesWithoutSentinel: [String] { machines.filter { sentinels[$0] == nil } }

    /// The first step that is not done.
    public var next: Step {
        if !macTrusted { return .trustMac }
        if hubs.isEmpty { return .runHub }
        if !machinesWithoutSentinel.isEmpty { return .sentinels }
        return .done
    }
}

/// Whether to offer hubs to somebody who used the app before they existed:
/// once, on Home, until set up or dismissed, and only with a CLI that has
/// `hub deploy`.
public enum HubOffer {
    public static let dismissedKey = "hubOfferDismissed"

    public static func shouldOffer(hubConfigured: Bool, dismissed: Bool, cliHasHubs: Bool, demo: Bool) -> Bool {
        !demo && cliHasHubs && !hubConfigured && !dismissed
    }

    /// `devmachine hub --help` lists `deploy` from the CLI that has hubs.
    public static func cliHasHubs(helpOutput: String) -> Bool {
        helpOutput.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("deploy ") }
    }
}
