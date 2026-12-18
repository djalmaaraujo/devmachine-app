import Foundation

/// One line of `devmachine hub events`: the hub's event stream, which the CLI
/// signs with this device's key and prints as one JSON object per line.
public enum HubEvent: Equatable, Sendable {
    /// The CLI reached the hub, or lost it; `error` says why it cannot now.
    case hub(connected: Bool, error: String?)
    /// A machine's sentinel went online or offline.
    case machine(name: String, online: Bool)
    /// A sentinel's beat carried that machine's stats.
    case stats(name: String)

    private struct Line: Decodable {
        let type: String
        let data: Payload?
    }

    private struct Payload: Decodable {
        let connected: Bool?
        let error: String?
        let name: String?
        let online: Bool?
    }

    /// Nil for a line that is not an event this app knows: a newer CLI may
    /// send more kinds, and they are skipped rather than failing the stream.
    public static func parse(_ line: String) -> HubEvent? {
        guard let data = line.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(Line.self, from: data) else { return nil }
        let payload = decoded.data
        switch decoded.type {
        case "hub":
            guard let connected = payload?.connected else { return nil }
            return .hub(connected: connected, error: payload?.error)
        case "machine":
            guard let name = payload?.name, let online = payload?.online else { return nil }
            return .machine(name: name, online: online)
        case "stats":
            guard let name = payload?.name else { return nil }
            return .stats(name: name)
        default:
            return nil
        }
    }
}

/// What the app knows about the network from the hub: whether the hub
/// answers, and which machines have a sentinel and whether it is online.
public struct HubPresence: Equatable, Sendable {
    /// Nil until the first line: no hub is being followed, or it has not answered yet.
    public private(set) var connected: Bool?
    public private(set) var error: String?
    /// Only machines with a sentinel are here. A machine missing from it is
    /// reached over SSH, as before.
    public private(set) var sentinels: [String: Bool] = [:]

    public init() {}

    /// Applies one event. Losing the hub forgets every sentinel's state, as
    /// nothing is known about them until the hub answers again; reconnecting
    /// sends each machine's state first.
    /// Returns the machines whose sentinel just came online.
    @discardableResult
    public mutating func apply(_ event: HubEvent) -> [String] {
        switch event {
        case .hub(let isConnected, let message):
            connected = isConnected
            error = isConnected ? nil : message
            if !isConnected { sentinels = [:] }
            return []
        case .machine(let name, let online):
            let was = sentinels[name]
            sentinels[name] = online
            return online && was != true ? [name] : []
        case .stats(let name):
            let was = sentinels[name]
            sentinels[name] = true
            return was != true ? [name] : []
        }
    }

    /// True, false, or nil for a machine with no sentinel the hub knows.
    public func sentinelOnline(_ machine: String) -> Bool? { sentinels[machine] }
}

/// Where the configuration records the hub. The app follows the hub only
/// when this file exists, so a network with no hub sees no change at all.
public enum HubConfig {
    public static let fileName = "hub.yml"

    public static func isConfigured(configDirectory: String, fileExists: (String) -> Bool) -> Bool {
        fileExists((configDirectory as NSString).appendingPathComponent(fileName))
    }
}
