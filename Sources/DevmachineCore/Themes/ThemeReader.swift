import Foundation
import Yams

/// Why a theme could not be read: every problem at once.
public struct ThemeReadError: Error, Equatable, LocalizedError, Sendable {
    public let problems: [String]

    public init(problems: [String]) {
        self.problems = problems
    }

    public var errorDescription: String? { problems.joined(separator: "; ") }
}

/// Reads a theme from a theme file or from one entry of the CLI's catalog,
/// with the same rules `devmachine themes validate` applies: every colour
/// named, nothing unknown, values in range, text readable.
public enum ThemeReader {
    /// A theme file (`themes/<name>.yml`). `fileName` is the file's name
    /// without its extension, which the theme's `name` must repeat.
    public static func read(
        yaml source: String, package: String, fileName: String? = nil, origin: String = "", trust: String = "",
        path: String = ""
    ) throws -> DMTheme {
        let loaded: Any?
        do {
            loaded = try Yams.load(yaml: source)
        } catch {
            throw ThemeReadError(problems: ["the theme is not valid YAML: \(error)"])
        }
        guard let fields = loaded as? [String: Any] else {
            throw ThemeReadError(problems: ["a theme is a mapping of keys"])
        }
        var problems: [String] = []
        for key in fields.keys.sorted() where !ThemeFormat.topLevelKeys.contains(key) {
            problems.append("unknown key \(key)")
        }
        switch number(fields["format"]) {
        case nil: problems.append("format is missing: write format: \(ThemeFormat.version)")
        case let format? where format != Double(ThemeFormat.version):
            problems.append("format is \(text(of: fields["format"])): this app reads \(ThemeFormat.version)")
        default: break
        }
        let name = fields["name"] as? String ?? ""
        if let fileName, !name.isEmpty, name != fileName {
            problems.append("name is \(name), but the file is \(fileName).yml: they must match")
        }
        return try build(
            fields: fields, package: package, name: name, origin: origin, trust: trust, path: path,
            problems: problems)
    }

    /// One entry of `devmachine themes list --format json`.
    public static func read(catalogEntry fields: [String: Any]) throws -> DMTheme {
        try build(
            fields: fields, package: fields["package"] as? String ?? "", name: fields["theme"] as? String ?? "",
            origin: fields["origin"] as? String ?? "", trust: fields["trust"] as? String ?? "",
            path: fields["path"] as? String ?? "", problems: [])
    }

    private static func build(
        fields: [String: Any], package: String, name: String, origin: String, trust: String, path: String,
        problems found: [String]
    ) throws -> DMTheme {
        var problems = found
        if package.isEmpty { problems.append("the theme names no package") }
        if name.range(of: ThemeFormat.namePattern, options: .regularExpression) == nil {
            problems.append("name \"\(name)\" must be lower case letters, digits and dashes, starting with a letter")
        }
        let title = (fields["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty {
            problems.append("title is missing")
        } else if title.count > ThemeFormat.titleLimit {
            problems.append("title is longer than \(ThemeFormat.titleLimit) characters")
        }
        let appearance = ThemeAppearance(rawValue: fields["appearance"] as? String ?? "")
        if appearance == nil { problems.append("appearance must be dark or light") }

        let colors = readColors(fields["colors"], problems: &problems)
        let radii = readRadii(fields["radii"], problems: &problems)
        let terminal = readTerminal(fields["terminal"], problems: &problems)
        let syntax = readSyntax(fields["syntax"], problems: &problems)

        if problems.isEmpty {
            for measure in ThemeContrast.measures(colors: colors, terminal: terminal) where !measure.passes {
                problems.append(String(
                    format: "%@ on %@ has a contrast of %.1f: it needs %.1f or more",
                    measure.rule.foreground, measure.rule.background,
                    // Rounded down, as the CLI does, so a failing ratio never prints as the minimum.
                    (measure.ratio * 10).rounded(.down) / 10, measure.rule.minimum))
            }
        }
        guard problems.isEmpty, let appearance else { throw ThemeReadError(problems: problems) }
        return DMTheme(
            package: package, name: name, title: title, summary: fields["summary"] as? String ?? "",
            appearance: appearance, colors: colors, radii: radii, terminal: terminal, syntax: syntax,
            origin: origin, trust: trust, path: path)
    }

    private static func readColors(_ value: Any?, problems: inout [String]) -> [ThemeColorToken: ThemeColor] {
        guard let map = value as? [String: Any] else {
            problems.append("colors is missing")
            return [:]
        }
        var colors: [ThemeColorToken: ThemeColor] = [:]
        for key in map.keys.sorted() where ThemeColorToken(rawValue: key) == nil {
            problems.append("colors has an unknown colour \(key)")
        }
        for token in ThemeColorToken.allCases {
            guard let raw = map[token.rawValue] else {
                problems.append("colors is missing \(token.rawValue)")
                continue
            }
            guard let color = color(raw) else {
                problems.append(badColor("colors.\(token.rawValue)", raw))
                continue
            }
            if token.mustBeOpaque, !color.isOpaque {
                problems.append("colors.\(token.rawValue) must be opaque: leave the alpha out")
            }
            colors[token] = color
        }
        return colors
    }

    private static func readRadii(_ value: Any?, problems: inout [String]) -> [ThemeRadiusToken: Double] {
        var radii: [ThemeRadiusToken: Double] = [:]
        for token in ThemeRadiusToken.allCases { radii[token] = token.defaultValue }
        guard let value, !(value is NSNull) else { return radii }
        guard let map = value as? [String: Any] else {
            problems.append("radii must be a mapping of radius names to numbers")
            return radii
        }
        for key in map.keys.sorted() {
            guard let token = ThemeRadiusToken(rawValue: key) else {
                problems.append("radii has an unknown radius \(key)")
                continue
            }
            guard let number = number(map[key]), ThemeFormat.radiusRange.contains(number) else {
                problems.append("radii.\(key) is \(text(of: map[key])): write a number from 0 to 40")
                continue
            }
            radii[token] = number
        }
        return radii
    }

    private static func readTerminal(_ value: Any?, problems: inout [String]) -> ThemeTerminal? {
        guard let value, !(value is NSNull) else { return nil }
        guard let map = value as? [String: Any] else {
            problems.append("terminal must be a mapping")
            return nil
        }
        let known = Set(ThemeFormat.terminalColorKeys + ["ansi"])
        for key in map.keys.sorted() where !known.contains(key) {
            problems.append("terminal has an unknown key \(key)")
        }
        var named: [String: ThemeColor] = [:]
        for key in ThemeFormat.terminalColorKeys {
            guard let raw = map[key] else {
                problems.append("terminal is missing \(key)")
                continue
            }
            guard let color = color(raw) else {
                problems.append(badColor("terminal.\(key)", raw))
                continue
            }
            named[key] = color
        }
        if let background = named["background"], !background.isOpaque {
            problems.append("terminal.background must be opaque: leave the alpha out")
        }
        var ansi: [ThemeColor] = []
        if let list = map["ansi"] as? [Any], list.count == ThemeFormat.ansiCount {
            for (index, raw) in list.enumerated() {
                if let color = color(raw) {
                    ansi.append(color)
                } else {
                    problems.append(badColor("terminal.ansi[\(index)]", raw))
                }
            }
        } else {
            problems.append("terminal.ansi must list \(ThemeFormat.ansiCount) colours")
        }
        guard let foreground = named["foreground"], let background = named["background"],
              let cursor = named["cursor"], let selection = named["selection"],
              ansi.count == ThemeFormat.ansiCount
        else { return nil }
        return ThemeTerminal(
            foreground: foreground, background: background, cursor: cursor, selection: selection, ansi: ansi)
    }

    private static func readSyntax(_ value: Any?, problems: inout [String]) -> [ThemeSyntaxToken: ThemeColor]? {
        guard let value, !(value is NSNull) else { return nil }
        guard let map = value as? [String: Any] else {
            problems.append("syntax must be a mapping")
            return nil
        }
        for key in map.keys.sorted() where ThemeSyntaxToken(rawValue: key) == nil {
            problems.append("syntax has an unknown key \(key)")
        }
        var syntax: [ThemeSyntaxToken: ThemeColor] = [:]
        for token in ThemeSyntaxToken.allCases {
            guard let raw = map[token.rawValue] else {
                problems.append("syntax is missing \(token.rawValue)")
                continue
            }
            guard let color = color(raw) else {
                problems.append(badColor("syntax.\(token.rawValue)", raw))
                continue
            }
            syntax[token] = color
        }
        return syntax.count == ThemeSyntaxToken.allCases.count ? syntax : nil
    }

    private static func color(_ value: Any?) -> ThemeColor? {
        (value as? String).flatMap(ThemeColor.init(hex:))
    }

    private static func badColor(_ key: String, _ value: Any?) -> String {
        "\(key) is \(text(of: value)): write it as \"#RRGGBB\" or \"#RRGGBBAA\""
    }

    /// A number as YAML or JSON gave it; a boolean is not one.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    private static func text(of value: Any?) -> String {
        switch value {
        case nil: "missing"
        case let value as String: "\"\(value)\""
        case let value?: "\(value)"
        }
    }
}
