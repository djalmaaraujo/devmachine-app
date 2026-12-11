import Foundation

/// What an app opens. A kind this build does not know keeps its name, so
/// the app is left out instead of failing the whole list.
public enum AppScreen: Equatable, Sendable {
    /// A web page whose cookies and storage live under `profile`.
    case web(url: URL, profile: UUID)
    /// A page of Home: its name, its file, and the board a package ships
    /// for it to start as.
    case board(page: String, board: String, defaultBoard: String?)
    /// A screen the app draws itself from tabs, lists and forms.
    case views(AppViews)
    case unknown(kind: String)
}

/// One entry of `devmachine apps list --format json`: a place the rail may
/// show after the built-in ones.
public struct AppEntry: Equatable, Sendable, Identifiable, Decodable {
    public let id: String
    public let package: String
    public let title: String
    public let summary: String
    public let icon: String
    public let rail: Bool
    public let order: Int
    public let origin: String
    public let trust: String
    public let screen: AppScreen
    public let available: Bool
    public let unavailableReason: String
    /// The profile a web screen names, kept even when the rest of the screen
    /// does not read: an address this build refuses must not cost a login.
    public let webProfile: UUID?
    /// Whether a web screen is drawn under an address bar. A list from a
    /// CLI that does not say keeps the bar.
    public let webChrome: Bool
    /// The machine a package's views screen runs its commands on, and every
    /// one that could; empty for one of the person's own apps.
    public let machine: String
    public let machines: [String]

    public init(
        id: String, package: String = "", title: String, summary: String = "", icon: String, rail: Bool = true,
        order: Int = 0, origin: String = "config", trust: String = "local", screen: AppScreen,
        available: Bool = true, unavailableReason: String = "", webChrome: Bool = true, machine: String = ""
    ) {
        self.id = id
        self.package = package
        self.title = title
        self.summary = summary
        self.icon = icon
        self.rail = rail
        self.order = order
        self.origin = origin
        self.trust = trust
        self.screen = screen
        self.available = available
        self.unavailableReason = unavailableReason
        if case let .web(_, profile) = screen { webProfile = profile } else { webProfile = nil }
        self.webChrome = webChrome
        self.machine = machine
        self.machines = machine.isEmpty ? [] : [machine]
    }

    private enum CodingKeys: String, CodingKey {
        case id, package, title, summary, icon, sidebar, rail, order, origin, trust, screen, available
        case unavailableReason = "unavailable_reason"
    }

    private enum ScreenKeys: String, CodingKey {
        case kind, url, profile, page, board, chrome, views, machine, machines
        case defaultBoard = "default_board"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        package = try values.decodeIfPresent(String.self, forKey: .package) ?? ""
        title = try values.decode(String.self, forKey: .title)
        summary = try values.decodeIfPresent(String.self, forKey: .summary) ?? ""
        icon = try values.decodeIfPresent(String.self, forKey: .icon) ?? ""
        // `sidebar` was `rail` in the CLI that first listed apps.
        rail = try values.decodeIfPresent(Bool.self, forKey: .sidebar)
            ?? values.decodeIfPresent(Bool.self, forKey: .rail) ?? true
        order = try values.decodeIfPresent(Int.self, forKey: .order) ?? 0
        origin = try values.decodeIfPresent(String.self, forKey: .origin) ?? ""
        trust = try values.decodeIfPresent(String.self, forKey: .trust) ?? ""
        available = try values.decodeIfPresent(Bool.self, forKey: .available) ?? true
        unavailableReason = try values.decodeIfPresent(String.self, forKey: .unavailableReason) ?? ""

        let screen = try values.nestedContainer(keyedBy: ScreenKeys.self, forKey: .screen)
        let kind = try screen.decode(String.self, forKey: .kind)
        let profile = UUID(uuidString: (try? screen.decodeIfPresent(String.self, forKey: .profile)) ?? "")
        webProfile = kind == "web" ? profile : nil
        webChrome = (try? screen.decodeIfPresent(Bool.self, forKey: .chrome)) ?? true
        machine = (try? screen.decodeIfPresent(String.self, forKey: .machine)) ?? ""
        machines = (try? screen.decodeIfPresent([String].self, forKey: .machines)) ?? []
        switch kind {
        case "views":
            if let views = try? screen.decode(AppViews.self, forKey: .views), !views.tabs.isEmpty {
                self.screen = .views(views)
            } else {
                self.screen = .unknown(kind: kind)
            }
        case "web":
            let address = try screen.decodeIfPresent(String.self, forKey: .url) ?? ""
            if let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
               let profile {
                self.screen = .web(url: url, profile: profile)
            } else {
                self.screen = .unknown(kind: kind)
            }
        case "board":
            let page = try screen.decodeIfPresent(String.self, forKey: .page) ?? ""
            let board = try screen.decodeIfPresent(String.self, forKey: .board) ?? ""
            if HomePages.slug(page) == page, !page.isEmpty, page != DefaultBoard.surface, !board.isEmpty {
                self.screen = .board(
                    page: page, board: board, defaultBoard: try screen.decodeIfPresent(String.self, forKey: .defaultBoard))
            } else {
                self.screen = .unknown(kind: kind)
            }
        default:
            self.screen = .unknown(kind: kind)
        }
    }

    /// The page of Home a board app opens, nil for any other screen.
    public var boardPage: String? {
        if case let .board(page, _, _) = screen { return page }
        return nil
    }

    /// What the rail's tooltip and ⌘K say under the title: where a package's
    /// app came from, so a place nobody remembers adding explains itself.
    public var sourceLabel: String {
        guard !package.isEmpty else { return summary }
        let from = trust == "third-party" ? "third-party package \(package)" : "package \(package)"
        return summary.isEmpty ? "from \(from)" : "\(summary) (from \(from))"
    }
}

/// `devmachine apps list --format json`.
public struct AppCatalog: Equatable, Sendable, Decodable {
    /// The app format this build reads.
    public static let format = 1

    public let format: Int
    public let apps: [AppEntry]
    public let problems: [AppProblem]

    public init(format: Int = AppCatalog.format, apps: [AppEntry] = [], problems: [AppProblem] = []) {
        self.format = format
        self.apps = apps
        self.problems = problems
    }

    private enum CodingKeys: String, CodingKey { case format, apps, problems }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(Int.self, forKey: .format)
        apps = try values.decodeIfPresent([AppEntry].self, forKey: .apps) ?? []
        problems = try values.decodeIfPresent([AppProblem].self, forKey: .problems) ?? []
    }

    public static func decode(_ data: Data) throws -> AppCatalog {
        try JSONDecoder().decode(AppCatalog.self, from: data)
    }

    /// The apps this build can open, in the CLI's order: available, and with
    /// a screen it knows.
    public var shown: [AppEntry] {
        apps.filter { app in
            if case .unknown = app.screen { return false }
            return app.available
        }
    }

    /// The apps on the rail, after the built-in places.
    public var onRail: [AppEntry] { shown.filter(\.rail) }

    /// Every web profile the list names, shown or not: a package that is not
    /// on a machine for a moment must not cost its app its login.
    public var profiles: Set<UUID> { Set(apps.compactMap(\.webProfile)) }

    /// Whether the list is whole. With a problem, an app may be missing only
    /// because its file does not read, and nothing is forgotten on that word.
    public var isComplete: Bool { problems.isEmpty }
}

public struct AppProblem: Equatable, Sendable, Decodable {
    public let path: String
    public let line: Int?
    public let message: String

    public init(path: String, line: Int? = nil, message: String) {
        self.path = path
        self.line = line
        self.message = message
    }
}

/// Which web profiles have no app any more, so their cookies and storage can
/// go. Only a whole list says so: a failed or partial read forgets nothing.
public enum AppProfiles {
    public static func orphans(known: Set<UUID>, catalog: AppCatalog) -> Set<UUID> {
        guard catalog.isComplete else { return [] }
        return known.subtracting(catalog.profiles)
    }
}
