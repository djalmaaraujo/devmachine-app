import XCTest

/// Every colour the app draws comes from the theme. This fails on a colour
/// written into a view, and on a token kept in a `static let`, which would
/// hold the colour of the theme that was drawn when it was first read.
final class ThemeColorGuardTests: XCTestCase {
    /// Files that may hold a literal colour, and why.
    private static let allowed: [String: String] = [
        "Theme.swift": "defines the tokens",
        "WallpaperBackground.swift": "wallpaper artwork: named gradients and the painted landscape",
        "SnapshotChrome.swift": "demo frames: macOS's own window buttons and frame",
        "DemoPointer.swift": "demo frames: the pointer drawn over a screenshot",
        "TextWidgetViews.swift": "a colour a widget's own data carries",
        "SyntaxColors.swift": "the fallback of a colour a theme always has",
        "TerminalColors.swift": "converts a theme colour for the terminal",
        "ScreenColorPicker.swift": "reads a colour off the screen",
    ]

    private func sources() throws -> [URL] {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/DevmachineApp")
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return all.filter { $0.pathExtension == "swift" }
    }

    func testNoViewHoldsAColourOfItsOwn() throws {
        let files = try sources().filter { Self.allowed[$0.lastPathComponent] == nil }
        XCTAssertGreaterThan(files.count, 100)
        var found: [String] = []
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where !Self.literalColors(in: line).isEmpty {
                found.append("\(file.lastPathComponent):\(index + 1): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertEqual(found, [], "Use a Color.dm* token (docs/claude/ui.md, Themes); add one if none fits")
    }

    func testNoTokenIsKeptInAStaticLet() throws {
        var found: [String] = []
        for file in try sources() where file.lastPathComponent != "Theme.swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where Self.capturesAToken(line) {
                found.append("\(file.lastPathComponent):\(index + 1): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertEqual(found, [], "Write `static var name: Color { ... }` so the colour follows the theme")
    }

    func testTheScanCatchesLiteralsAndLetsTokensThrough() {
        XCTAssertEqual(Self.literalColors(in: ".foregroundStyle(Color.white.opacity(0.6))"), ["Color.white"])
        XCTAssertEqual(Self.literalColors(in: ".foregroundStyle(.white)"), [".white"])
        XCTAssertEqual(Self.literalColors(in: "tint: .orange,"), [".orange"])
        XCTAssertEqual(Self.literalColors(in: "? .red : .green"), [".red", ".green"])
        XCTAssertEqual(Self.literalColors(in: ".background(Color(hex: 0x1D232C))"), ["Color(hex:"])
        XCTAssertEqual(Self.literalColors(in: "Color(red: 0.2, green: 0.3, blue: 0.4)"), ["Color(red:"])
        XCTAssertEqual(Self.literalColors(in: "NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)"), ["NSColor(srgbRed:"])
        XCTAssertEqual(Self.literalColors(in: "NSColor.black.setFill()"), ["NSColor.black"])
        XCTAssertEqual(Self.literalColors(in: ".tint(Color.accentColor)"), ["Color.accentColor"])
        XCTAssertEqual(Self.literalColors(in: ".foregroundStyle(.secondary)"), ["(.secondary)"])
        XCTAssertEqual(Self.literalColors(in: ".environment(\\.colorScheme, .dark)"), ["colorScheme, .dark"])
        XCTAssertEqual(Self.literalColors(in: ".foregroundStyle(Color.dmInk.opacity(0.6))"), [])
        XCTAssertEqual(Self.literalColors(in: "fill = hovered ? .dmSelection : .clear"), [])
        XCTAssertEqual(Self.literalColors(in: "// was Color.white"), [])
        XCTAssertEqual(Self.literalColors(in: "case .green: return \"ok\""), [])
        XCTAssertEqual(Self.literalColors(in: "NSColor.clear.cgColor"), [])
        XCTAssertTrue(Self.capturesAToken("    static let accent = Color.dmLink"))
        XCTAssertTrue(Self.capturesAToken("    private static let fill = Color.dmInk.opacity(0.1)"))
        XCTAssertTrue(Self.capturesAToken("    static let radius = DMRadius.card"))
        XCTAssertFalse(Self.capturesAToken("    static var accent: Color { Color.dmLink }"))
        XCTAssertFalse(Self.capturesAToken("    static let padding: CGFloat = 8"))
    }

    static func literalColors(in line: String) -> [String] {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard !code.hasPrefix("//"), !code.hasPrefix("case .") else { return [] }
        let names = "white|black|orange|red|green|yellow|blue|purple|pink|mint|teal|cyan|indigo|gray|brown"
        let patterns = [
            #"(?<![\w.])Color\.("# + names + #"|accentColor|primary|secondary)\b"#,
            #"(?<![\w)\]\}"`])\.("# + names + #"|accentColor)\b(?!\()"#,
            #"(?<![\w.])Color\((hex|red|\.sRGB)[:,]"#,
            #"NSColor\((srgbRed|red|calibratedRed|white):"#,
            #"NSColor\.(white|black)\b"#,
            #"\(\.(primary|secondary|tertiary)\)"#,
            #"colorScheme, \.(dark|light)"#,
        ]
        var found: [(Int, String)] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let range = Range(match.range, in: code) else { continue }
                var text = String(code[range])
                if text.hasPrefix("Color(.sRGB") { text = "Color(.sRGB," }
                found.append((match.range.location, text))
            }
        }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }

    static func capturesAToken(_ line: String) -> Bool {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard code.range(of: #"^(private |fileprivate )?static let "#, options: .regularExpression) != nil
        else { return false }
        return code.range(of: #"Color\.dm|NSColor\.dm|DMRadius\.|= \.dm[A-Z]"#, options: .regularExpression) != nil
    }
}
