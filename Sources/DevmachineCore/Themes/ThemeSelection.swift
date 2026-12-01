import Foundation

/// Which theme is drawn, given the one the person picked and the ones
/// there are.
public enum ThemeSelection {
    /// The app's own themes first, then the packages', by name.
    public static func available(catalog: ThemeCatalog?) -> [DMTheme] {
        BuiltInThemes.all + (catalog?.themes ?? [])
    }

    /// The picked theme, or the default when it is not there any more: its
    /// package was removed, or its file stopped passing the check. The
    /// saved choice is left alone, so the theme comes back with its package.
    public static func resolve(selected id: String, available: [DMTheme]) -> DMTheme {
        available.first { $0.id == id } ?? available.first { $0.id == ThemeFormat.defaultThemeID }
            ?? BuiltInThemes.fallback
    }

    /// What to draw before the catalog is read. `remembered` is the package
    /// theme drawn last time, kept so the app does not open in the default
    /// look and then change.
    public static func atLaunch(selected id: String, remembered: DMTheme?) -> DMTheme {
        if let remembered, remembered.id == id, !remembered.isBuiltIn { return remembered }
        return resolve(selected: id, available: BuiltInThemes.all)
    }

    /// What to draw once the catalog was asked for. `catalog` is nil when
    /// the CLI could not list themes (not installed, too old, failed): the
    /// remembered theme stays then, since nothing says it is gone.
    public static func afterCatalog(selected id: String, catalog: ThemeCatalog?, remembered: DMTheme?) -> DMTheme {
        guard let catalog else { return atLaunch(selected: id, remembered: remembered) }
        return resolve(selected: id, available: available(catalog: catalog))
    }
}

extension DMTheme {
    /// The theme as one entry of the CLI's catalog, which `ThemeReader`
    /// reads back: how the last package theme is remembered between runs.
    public var catalogEntry: [String: Any] {
        var entry: [String: Any] = [
            "name": id, "package": package, "theme": name, "title": title, "summary": summary,
            "origin": origin, "trust": trust, "path": path, "appearance": appearance.rawValue,
            "colors": Dictionary(uniqueKeysWithValues: colors.map { ($0.key.rawValue, $0.value.hex) }),
            "radii": Dictionary(uniqueKeysWithValues: radii.map { ($0.key.rawValue, $0.value) })
        ]
        if let terminal {
            entry["terminal"] = [
                "foreground": terminal.foreground.hex, "background": terminal.background.hex,
                "cursor": terminal.cursor.hex, "selection": terminal.selection.hex,
                "ansi": terminal.ansi.map(\.hex)
            ] as [String: Any]
        }
        if let syntax {
            entry["syntax"] = Dictionary(uniqueKeysWithValues: syntax.map { ($0.key.rawValue, $0.value.hex) })
        }
        return entry
    }

    public func remembered() -> Data? {
        try? JSONSerialization.data(withJSONObject: catalogEntry, options: [.sortedKeys])
    }

    public static func remembered(from data: Data?) -> DMTheme? {
        guard let data, let entry = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return try? ThemeReader.read(catalogEntry: entry)
    }
}
