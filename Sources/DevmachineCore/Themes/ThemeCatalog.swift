import Foundation

/// A theme the CLI left out of its catalog, or one this app could not read.
public struct ThemeCatalogProblem: Equatable, Sendable {
    public let path: String
    public let line: Int?
    public let message: String

    public init(path: String, line: Int? = nil, message: String) {
        self.path = path
        self.line = line
        self.message = message
    }

    /// `path:line: message`, as the CLI prints it.
    public var text: String {
        if let line, line > 0 { return "\(path):\(line): \(message)" }
        return "\(path): \(message)"
    }
}

/// The themes the installed packages carry, as
/// `devmachine themes list --format json` prints them.
public struct ThemeCatalog: Equatable, Sendable {
    public let format: Int
    public let packagesRelease: String
    public let themes: [DMTheme]
    public let problems: [ThemeCatalogProblem]

    public init(
        format: Int = ThemeFormat.version, packagesRelease: String = "", themes: [DMTheme] = [],
        problems: [ThemeCatalogProblem] = []
    ) {
        self.format = format
        self.packagesRelease = packagesRelease
        self.themes = themes
        self.problems = problems
    }

    public static let empty = ThemeCatalog()

    /// The themes of the person's own packages, read straight from
    /// `<config>/packages/<package>/themes/*.yml`. Only for a CLI too old to
    /// have `themes list`: with a CLI that knows themes, its catalog is used.
    public static func ownPackages(configDirectory: String) -> ThemeCatalog {
        let packages = URL(fileURLWithPath: configDirectory).appendingPathComponent("packages")
        let manager = FileManager.default
        var themes: [DMTheme] = []
        var problems: [ThemeCatalogProblem] = []
        for package in ((try? manager.contentsOfDirectory(atPath: packages.path)) ?? []).sorted() {
            let folder = packages.appendingPathComponent(package).appendingPathComponent("themes")
            for file in ((try? manager.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
            where file.hasSuffix(".yml") && !file.hasPrefix(".") {
                let url = folder.appendingPathComponent(file)
                guard package != "app",
                      let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
                do {
                    themes.append(try ThemeReader.read(
                        yaml: source, package: package, fileName: String(file.dropLast(4)), origin: "local",
                        path: url.path))
                } catch let error as ThemeReadError {
                    problems += error.problems.map { ThemeCatalogProblem(path: url.path, message: $0) }
                } catch {
                    problems.append(ThemeCatalogProblem(path: url.path, message: error.localizedDescription))
                }
            }
        }
        return ThemeCatalog(themes: themes, problems: problems)
    }

    public enum DecodeError: Error, Equatable, LocalizedError {
        case notACatalog
        case newerFormat(Int)

        public var errorDescription: String? {
            switch self {
            case .notACatalog: "devmachine themes list printed something that is not a theme catalog"
            case let .newerFormat(format):
                "devmachine themes list uses theme format \(format); this app reads \(ThemeFormat.version)"
            }
        }
    }

    /// Reads the catalog. A theme that does not pass the app's own check is
    /// left out and listed under `problems`, so one bad theme never hides
    /// the others; one that claims the app's own package name is refused.
    public static func decode(_ data: Data) throws -> ThemeCatalog {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let format = (root["format"] as? NSNumber)?.intValue
        else { throw DecodeError.notACatalog }
        guard format <= ThemeFormat.version else { throw DecodeError.newerFormat(format) }

        var problems: [ThemeCatalogProblem] = []
        for entry in root["problems"] as? [[String: Any]] ?? [] {
            problems.append(ThemeCatalogProblem(
                path: entry["path"] as? String ?? "", line: (entry["line"] as? NSNumber)?.intValue,
                message: entry["message"] as? String ?? ""))
        }
        var themes: [DMTheme] = []
        var seen: Set<String> = []
        for entry in root["themes"] as? [[String: Any]] ?? [] {
            let path = entry["path"] as? String ?? entry["name"] as? String ?? ""
            do {
                let theme = try ThemeReader.read(catalogEntry: entry)
                if theme.isBuiltIn {
                    problems.append(ThemeCatalogProblem(
                        path: path, message: "a package cannot be named \(ThemeFormat.builtInPackage): the app's own themes use that name"))
                } else if seen.insert(theme.id).inserted {
                    themes.append(theme)
                }
            } catch let error as ThemeReadError {
                problems.append(ThemeCatalogProblem(path: path, message: error.problems.joined(separator: "; ")))
            }
        }
        return ThemeCatalog(
            format: format, packagesRelease: root["packages_release"] as? String ?? "",
            themes: themes.sorted { $0.id < $1.id }, problems: problems)
    }
}
