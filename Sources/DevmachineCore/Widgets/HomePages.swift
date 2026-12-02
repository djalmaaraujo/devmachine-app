import Foundation

/// One Home. The first is `boards/home.yml`; every other is
/// `boards/home/<name>.yml`, and its file name is its name.
public struct HomePage: Hashable, Identifiable, Sendable {
    public static let first = HomePage(name: nil)
    public static let firstTitle = "Home"

    public let name: String?

    public init(name: String?) {
        self.name = name
    }

    /// The first page's place in the stored order: no file can have this name.
    public static let firstOrderKey = ""

    /// True for `boards/home.yml`, wherever the person put it in the order.
    public var isFirst: Bool { name == nil }
    public var orderKey: String { name ?? Self.firstOrderKey }
    public var id: String { name.map { "\(DefaultBoard.surface).\($0)" } ?? DefaultBoard.surface }
    public var title: String { name ?? Self.firstTitle }
    public var fileName: String { name.map { "\(DefaultBoard.surface)/\($0).yml" } ?? "\(DefaultBoard.surface).yml" }
}

public enum HomePageNameProblem: Error, Equatable, LocalizedError {
    case empty
    case reserved
    case taken(String)

    public var errorDescription: String? {
        switch self {
        case .empty: "A name needs a letter or a digit."
        case .reserved: "The first Home already has that name."
        case let .taken(name): "There is already a Home named \(name)."
        }
    }
}

/// What the app remembers about the pages, outside the config folder.
public struct HomePagesState: Codable, Equatable, Sendable {
    public var order: [String]
    public var current: String?

    public init(order: [String] = [], current: String? = nil) {
        self.order = order
        self.current = current
    }
}

public enum HomePages {
    public static let maxNameLength = 32

    public static func folder(configDirectory: String) -> URL {
        URL(fileURLWithPath: configDirectory).appendingPathComponent("boards")
            .appendingPathComponent(DefaultBoard.surface)
    }

    public static func url(configDirectory: String, page: HomePage) -> URL {
        guard let name = page.name else { return BoardFiles.url(configDirectory: configDirectory, surface: DefaultBoard.surface) }
        return folder(configDirectory: configDirectory).appendingPathComponent("\(name).yml")
    }

    /// Lower-case letters, digits and `-`, from what the person typed.
    public static func slug(_ typed: String) -> String {
        let folded = typed.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        var out = ""
        for character in folded {
            if character.isASCII, character.isLetter || character.isNumber {
                out.append(character)
            } else if !out.isEmpty, out.last != "-" {
                out.append("-")
            }
        }
        while out.last == "-" { out.removeLast() }
        out = String(out.prefix(maxNameLength))
        while out.last == "-" { out.removeLast() }
        return out
    }

    public static func name(from typed: String, taken: [String]) -> Result<String, HomePageNameProblem> {
        let name = slug(typed)
        if name.isEmpty { return .failure(.empty) }
        if name == DefaultBoard.surface { return .failure(.reserved) }
        if taken.contains(name) { return .failure(.taken(name)) }
        return .success(name)
    }

    /// Every `.yml` in the folder is a page, whatever its name: no file on
    /// disk is hidden.
    public static func names(inFolder folder: URL) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.compactMap { file -> String? in
            guard file.hasSuffix(".yml"), !file.hasPrefix(".") else { return nil }
            let name = String(file.dropLast(4))
            return name.isEmpty ? nil : name
        }.sorted()
    }

    /// The stored order for the pages still on disk, then the ones the
    /// order never saw, by name.
    public static func ordered(disk: [String], stored: [String]) -> [String] {
        let present = Set(disk)
        var seen = Set<String>()
        let kept = stored.filter { present.contains($0) && seen.insert($0).inserted }
        return kept + disk.sorted().filter { !seen.contains($0) }
    }

    /// `boards/home.yml` takes part in the order like any page; an order
    /// that never placed it has it first.
    public static func pages(disk: [String], stored: [String]) -> [HomePage] {
        let named = ordered(disk: disk, stored: stored.filter { $0 != HomePage.firstOrderKey })
        let before = Set(stored.prefix { $0 != HomePage.firstOrderKey })
        let placed = stored.contains(HomePage.firstOrderKey) ? named.filter(before.contains).count : 0
        var pages = named.map { HomePage(name: $0) }
        pages.insert(.first, at: placed)
        return pages
    }

    /// The page a step away, with no wrap at either end.
    public static func step(_ offset: Int, from current: HomePage, in pages: [HomePage]) -> HomePage? {
        guard let index = pages.firstIndex(of: current) else { return nil }
        let next = index + offset
        return pages.indices.contains(next) && next != index ? pages[next] : nil
    }
}

/// `home-pages.json` in Application Support. A missing or broken file is
/// the default: the first page, pages by name.
public struct HomePagesFile: Sendable {
    public let fileURL: URL?

    public init(fileURL: URL?) {
        self.fileURL = fileURL
    }

    public func load() -> HomePagesState {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(HomePagesState.self, from: data)
        else { return HomePagesState() }
        return state
    }

    public func save(_ state: HomePagesState) throws {
        guard let fileURL else { return }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: fileURL, options: .atomic)
    }
}
