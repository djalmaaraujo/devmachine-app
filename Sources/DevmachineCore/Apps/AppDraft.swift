import Foundation

/// What the Add app and Edit app forms hold, and the `devmachine apps` run
/// that writes it: the app never writes an app file itself.
public struct AppDraft: Equatable, Sendable {
    public var title: String
    public var address: String
    /// An SF Symbol somebody picked; empty leaves the app to find its own.
    public var icon: String
    public var rail: Bool

    public init(title: String = "", address: String = "", icon: String = "", rail: Bool = true) {
        self.title = title
        self.address = address
        self.icon = icon
        self.rail = rail
    }

    /// The form filled from an app that exists.
    public init(_ app: AppEntry) {
        title = app.title
        icon = app.icon
        rail = app.rail
        if case let .web(url, _) = app.screen { address = url.absoluteString } else { address = "" }
    }

    public enum Problem: Error, Equatable, LocalizedError {
        case noTitle
        case noAddress
        case notAnAddress
        case notASymbol

        public var errorDescription: String? {
            switch self {
            case .noTitle: "Give it a title: it is what the sidebar calls the app."
            case .noAddress: "Type the address the app opens on."
            case .notAnAddress: "That is not a web address. Write it like https://example.com."
            case .notASymbol: "That is not an SF Symbol name. Write it like globe or chart.bar."
            }
        }
    }

    private static let symbolPattern = "^[a-z0-9]+(\\.[a-z0-9]+)*$"

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedIcon: String { icon.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The address as the CLI takes it: `https://` is assumed when no scheme
    /// is typed, and only a web address with a host passes.
    public var url: URL? {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, !typed.contains(" ") else { return nil }
        let full = typed.contains("://") ? typed : "https://" + typed
        guard let url = URL(string: full), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil
        else { return nil }
        return url
    }

    /// What keeps the form from being saved, nil when nothing does. A board
    /// app has no address to check.
    public func problem(needsAddress: Bool = true) -> Problem? {
        if trimmedTitle.isEmpty { return .noTitle }
        if needsAddress {
            if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .noAddress }
            if url == nil { return .notAnAddress }
        }
        if !trimmedIcon.isEmpty, trimmedIcon.range(of: Self.symbolPattern, options: .regularExpression) == nil {
            return .notASymbol
        }
        return nil
    }

    /// A name the CLI accepts, from the title: lower case letters, digits and
    /// dashes, starting with a letter, at most 32, and not one already taken.
    public static func name(from title: String, taken: Set<String>) -> String {
        var slug = HomePages.slug(title)
        while let first = slug.first, !first.isLetter { slug.removeFirst() }
        if slug.isEmpty { slug = "app" }
        slug = String(slug.prefix(32)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        guard taken.contains(slug) else { return slug }
        for number in 2... {
            let suffix = "-\(number)"
            let candidate = String(slug.prefix(32 - suffix.count)) + suffix
            if !taken.contains(candidate) { return candidate }
        }
        return slug
    }

    /// `devmachine apps add` for a browser app.
    public func addArguments(taken: Set<String>) -> [String]? {
        guard problem() == nil, let url else { return nil }
        var arguments = ["apps", "add", Self.name(from: trimmedTitle, taken: taken), "--title", trimmedTitle,
                         "--url", url.absoluteString]
        if !trimmedIcon.isEmpty { arguments += ["--icon", trimmedIcon] }
        if !rail { arguments.append("--sidebar=false") }
        return arguments
    }

    /// `devmachine apps edit` with only what changed, nil when nothing did
    /// or the form does not pass. Only one of the person's own apps is edited.
    public func editArguments(for app: AppEntry) -> [String]? {
        let old = AppDraft(app)
        let isWeb = app.webProfile != nil
        guard app.package.isEmpty, problem(needsAddress: isWeb) == nil else { return nil }
        var arguments: [String] = []
        if trimmedTitle != old.title { arguments += ["--title", trimmedTitle] }
        if isWeb, let url, url.absoluteString != old.address { arguments += ["--url", url.absoluteString] }
        if trimmedIcon != old.icon { arguments += ["--icon", trimmedIcon] }
        if rail != old.rail { arguments.append("--sidebar=\(rail)") }
        return arguments.isEmpty ? nil : ["apps", "edit", app.id] + arguments
    }

    public static func removeArguments(for app: AppEntry) -> [String]? {
        app.package.isEmpty ? ["apps", "remove", app.id] : nil
    }
}

/// How an app is drawn where it has no symbol: the initials of its title.
public enum AppInitials {
    /// Up to two letters: the first of each of the first two words, or the
    /// first two of a single word.
    public static func of(_ title: String) -> String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        switch words.count {
        case 0: return "?"
        case 1: return String(words[0].prefix(2)).capitalized
        default: return (String(words[0].prefix(1)) + String(words[1].prefix(1))).uppercased()
        }
    }
}

/// Where a site says its icon is. The page is read for `<link rel="icon">`
/// and its relatives; `/favicon.ico` is the last thing tried.
public enum AppFavicon {
    /// How long a fetched icon is used before the site is asked again, and
    /// how long a site with none is left alone.
    public static let freshFor: TimeInterval = 7 * 24 * 3600
    public static let retryAfter: TimeInterval = 24 * 3600

    /// The icons a page names, best first: an Apple touch icon is the one
    /// made to be shown large, then the largest declared size.
    public static func candidates(html: String, page: URL) -> [URL] {
        var found: [(url: URL, score: Int)] = []
        let pattern = "<link\\b[^>]*>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let text = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: text.length)) {
            let tag = text.substring(with: match.range)
            guard let rel = attribute("rel", in: tag)?.lowercased(), let href = attribute("href", in: tag),
                  !href.isEmpty, !href.lowercased().hasPrefix("data:"),
                  let url = URL(string: href, relativeTo: page)?.absoluteURL,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "")
            else { continue }
            let rels = rel.split(separator: " ").map(String.init)
            let touch = rels.contains { $0.hasPrefix("apple-touch-icon") }
            guard touch || rels.contains("icon") else { continue }
            let size = attribute("sizes", in: tag).flatMap { Int($0.lowercased().split(separator: "x").first ?? "") } ?? 0
            let vector = url.pathExtension.lowercased() == "svg"
            found.append((url, vector ? -1 : (touch ? 1000 : 0) + size))
        }
        let ranked = found.sorted { $0.score > $1.score }.map(\.url)
        return ranked + [fallback(for: page)].compactMap { $0 }.filter { !ranked.contains($0) }
    }

    public static func fallback(for page: URL) -> URL? {
        var parts = URLComponents()
        parts.scheme = page.scheme
        parts.host = page.host
        parts.port = page.port
        parts.path = "/favicon.ico"
        return parts.url
    }

    /// One icon per site: the scheme, host and port of the app's address.
    public static func key(for page: URL) -> String {
        let port = page.port.map { ":\($0)" } ?? ""
        return "\(page.scheme?.lowercased() ?? "https")://\(page.host?.lowercased() ?? "")\(port)"
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length))
        else { return nil }
        for group in 1...3 where match.range(at: group).location != NSNotFound {
            return (tag as NSString).substring(with: match.range(at: group))
        }
        return nil
    }
}
