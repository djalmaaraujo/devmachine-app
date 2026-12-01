import Foundation

/// The themes the app ships. Each one is a real theme file in the format
/// packages use (`Themes/BuiltIn/<name>.yml`), read through the same
/// `ThemeReader`: there is no second copy of their colours in code.
public enum BuiltInThemes {
    /// In the order Settings lists them; the first is the default.
    public static let names = ["obsidian", "daylight", "campfire"]

    public static let all: [DMTheme] = names.map(load)

    /// The default look, and what the app falls back to.
    public static var fallback: DMTheme { all[0] }

    static let bundleName = "DevmachineApp_DevmachineCore.bundle"

    /// Where the resource bundle may be: the app's Resources folder, beside
    /// the executable (`swift run`), or beside the test bundle.
    ///
    /// Not `Bundle.module`: SwiftPM's generated accessor looks at the .app
    /// root, where codesign forbids files, then at the build machine's path,
    /// and calls `fatalError` when neither is there, so a shipped app would
    /// crash at launch.
    static var candidateDirectories: [URL] {
        var directories = [Bundle.main.resourceURL, Bundle.main.bundleURL].compactMap { $0 }
        for bundle in [Bundle.main, Bundle(for: Anchor.self)] where bundle.bundleURL.pathExtension == "xctest" {
            directories.append(bundle.bundleURL.deletingLastPathComponent())
        }
        return directories
    }

    private final class Anchor {}

    public static func source(named name: String) -> String? {
        source(named: name, in: candidateDirectories)
    }

    static func source(named name: String, in directories: [URL]) -> String? {
        for directory in directories {
            let url = directory.appendingPathComponent(bundleName)
                .appendingPathComponent("BuiltIn/\(name).yml")
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        }
        return nil
    }

    private static func load(_ name: String) -> DMTheme {
        guard let text = source(named: name) else {
            preconditionFailure("the built-in theme \(name).yml is missing from the app's resources")
        }
        do {
            return try ThemeReader.read(
                yaml: text, package: ThemeFormat.builtInPackage, fileName: name, origin: ThemeFormat.builtInPackage,
                trust: "official")
        } catch {
            preconditionFailure("the built-in theme \(name).yml does not read: \(error.localizedDescription)")
        }
    }
}
