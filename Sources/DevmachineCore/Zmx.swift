import Foundation

/// The multiplexer the app carries for local sessions. It holds the shell in a
/// process of its own, so a session outlives the app the way a remote tmux
/// session outlives the connection.
public enum Zmx {
    /// Where the session sockets live. Set explicitly, never left to `TMPDIR`:
    /// the value differs between a launchd-started app and a shell, which would
    /// split one set of sessions into two invisible namespaces. It is also kept
    /// short, because a unix socket path cannot exceed 103 bytes.
    public static func socketDirectory(uid: uid_t = getuid()) -> String {
        "/tmp/zmx-\(uid)"
    }

    public static let socketPathLimit = 103

    /// Room left for a session name inside the socket path, with a little
    /// slack: the path is the directory, a separator, and the name.
    public static func nameLimit(socketDirectory: String) -> Int {
        max(1, socketPathLimit - socketDirectory.utf8.count - 1 - 2)
    }

    /// A name the multiplexer accepts: no separator, no empty, no dot entries,
    /// and short enough for the socket path.
    public static func sessionName(from raw: String, socketDirectory: String) -> String {
        var cleaned = raw.map { ch -> Character in
            ch == "/" || ch == "\0" || ch == "\t" || ch == "\n" ? "-" : ch
        }
        while cleaned.first == "." { cleaned.removeFirst() }
        var name = String(cleaned).trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = "shell" }
        let limit = nameLimit(socketDirectory: socketDirectory)
        while name.utf8.count > limit { name.removeLast() }
        return name.isEmpty ? "s" : name
    }

    /// The command runs only when the session is created; attaching to one
    /// that exists reaches the shell already in it.
    public static func attachArguments(name: String, command: [String] = []) -> [String] {
        ["attach", name] + command
    }
    public static let listArguments = ["ls"]
    public static func killArguments(name: String) -> [String] { ["kill", name] }

    /// Raw input for a session, as if it were typed. There is no trailing
    /// newline, so text lands in a prompt without running it.
    public static func sendArguments(name: String, text: String) -> [String] {
        ["send", name, text]
    }

    /// The carriage return a terminal sends for Return; `\n` reaches some
    /// programs as a line feed instead, which is not the same key.
    public static let enterText = "\r"

    /// The session's shell, from a listing, so the program running in it can be
    /// asked to repaint.
    public static func pid(of session: String, in listing: String) -> Int? {
        ZmxListParser.parse(listing).first { $0.name == session }?.pid
    }

    /// `HOME` because a shell other than zsh does not look it up when it is
    /// missing, and then never finds the user's startup files. `SHELL` comes
    /// from the shell's own launch. The detach key is off because the app's
    /// own UI decides when a pane detaches, and the default binding would
    /// swallow the quit signal instead.
    public static func environment(
        socketDirectory: String = Zmx.socketDirectory(), home: String = NSHomeDirectory(),
        term: String = "xterm-256color"
    ) -> [String] {
        ["TERM=\(term)", "HOME=\(home)", "ZMX_DIR=\(socketDirectory)", "ZMX_NO_DETACH_KEY=1",
         "LANG=en_US.UTF-8", "COLORTERM=truecolor"]
    }
}

/// The multiplexers the app carries: the one every new session starts in,
/// and the previous version, kept only to reach the sessions it started before
/// an update. A client of one version cannot reach the other's sessions (each
/// lists the other's as unreachable, without a pid), so every session is
/// reached through the binary that lists it.
public struct ZmxBinaries: Equatable, Sendable {
    public let current: String
    public let legacy: String?

    public init(current: String, legacy: String?) {
        self.current = current
        self.legacy = legacy
    }

    /// Every session either binary holds, as one listing. `list` runs a
    /// binary's `ls` and returns its output, or nil when it could not.
    ///
    /// The legacy binary is asked only when the current one lists a session
    /// it cannot reach: probing the current version's sockets costs the old
    /// one about a second, and once its last session ends nothing is asked of
    /// it again. When it has to be asked and cannot answer, the listing is
    /// nil, unknown, rather than one without its sessions: a caller that read
    /// it as complete would take a live session for one that ended.
    public func listing(_ list: (String) -> String?) -> String? {
        guard let fresh = list(current) else { return nil }
        guard let legacy, !ZmxListParser.unreachable(fresh).isEmpty else { return fresh }
        guard let old = list(legacy) else { return nil }
        return fresh + "\n" + old
    }

    /// The binary that reaches `session`: the legacy one when the current one
    /// lists it as unreachable, since only another version's session is.
    /// Anything else, a session to create included, goes to the current one.
    /// One `ls` of the current binary, which is quick, so a pane can ask this
    /// as it starts; a wrong answer only fails to attach, it never takes the
    /// other version's session over.
    public func holder(of session: String, _ list: (String) -> String?) -> String {
        guard let legacy, let fresh = list(current) else { return current }
        if Self.holds(session, fresh) { return current }
        return ZmxListParser.unreachable(fresh).contains(session) ? legacy : current
    }

    static func holds(_ session: String, _ listing: String?) -> Bool {
        guard let listing else { return false }
        return ZmxListParser.parse(listing).contains { $0.name == session }
    }
}

/// One line of the multiplexer's session list.
public struct ZmxSession: Equatable, Sendable {
    public let name: String
    public let pid: Int
    public let clients: Int
    public let directory: String?

    public init(name: String, pid: Int, clients: Int, directory: String?) {
        self.name = name
        self.pid = pid
        self.clients = clients
        self.directory = directory
    }
}

public enum ZmxListParser {
    /// Tab-separated `key=value` pairs, one session per line. A line that
    /// carries an error instead of a pid is skipped: it names a session that is
    /// being cleaned up or cannot be reached, not one to show.
    public static func parse(_ output: String) -> [ZmxSession] {
        output.split(separator: "\n").compactMap { rawLine in
            var fields: [String: String] = [:]
            for field in rawLine.split(separator: "\t") {
                guard let split = field.firstIndex(of: "=") else { continue }
                // The current session is marked with an arrow before the first
                // key, so the marker has to come off the key, not the value.
                let key = field[field.startIndex..<split]
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\u{2192} "))
                fields[key] = String(field[field.index(after: split)...])
            }
            guard let name = fields["name"], !name.isEmpty,
                  let pid = fields["pid"].flatMap(Int.init)
            else { return nil }
            return ZmxSession(
                name: name,
                pid: pid,
                clients: fields["clients"].flatMap(Int.init) ?? 0,
                directory: fields["cwd"].map(directoryPath))
        }
    }

    /// The sessions a listing names without a pid: ones that version cannot
    /// reach, such as those another version of zmx started.
    public static func unreachable(_ output: String) -> [String] {
        output.split(separator: "\n").compactMap { rawLine in
            let fields = rawLine.split(separator: "\t").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\u{2192} ")) }
            guard let name = fields.first(where: { $0.hasPrefix("name=") }).map({ String($0.dropFirst(5)) }),
                  !name.isEmpty, !fields.contains(where: { $0.hasPrefix("pid=") })
            else { return nil }
            return name
        }
    }

    /// The directory arrives as a URI when the shell reports it: strip the
    /// scheme and host so the value is a path like every other one in the app.
    static func directoryPath(_ value: String) -> String {
        guard value.hasPrefix("file://") else { return value }
        let rest = value.dropFirst("file://".count)
        guard let slash = rest.firstIndex(of: "/") else { return String(rest) }
        return String(rest[slash...]).removingPercentEncoding ?? String(rest[slash...])
    }
}
