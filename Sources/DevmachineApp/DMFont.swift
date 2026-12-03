import AppKit
import CoreText
import SwiftUI

/// Every size in the app's own interface goes through here, so one setting
/// scales all of them. A view that asked for 11 points still asks for 11; what
/// changes is what 11 means.
enum DMFont {
    /// Read at render time. The tree is rebuilt when the setting changes, which
    /// is what makes a new value reach sizes already laid out.
    nonisolated(unsafe) static var scale: Double = 1

    /// Whether the interface is set in Geist (the floating panels look) and
    /// not in the system font. Read at render time, like `scale`.
    nonisolated(unsafe) static var usesGeist = false

    static func size(_ base: CGFloat) -> CGFloat {
        let scaled = base * CGFloat(scale)
        return max(1, (scaled * 2).rounded() / 2)
    }

    /// The family for a design, or nil when the system font draws it: Geist
    /// is off, the files are not there, or the design has no Geist cut.
    static func family(for design: Font.Design) -> String? {
        guard usesGeist, DMFontFiles.registered else { return nil }
        switch design {
        case .default: return DMFontFiles.sans
        case .monospaced: return DMFontFiles.mono
        default: return nil
        }
    }
}

/// The Geist files the app carries (SIL Open Font License, `Resources/Fonts`).
enum DMFontFiles {
    static let sans = "Geist"
    static let mono = "Geist Mono"
    static let files = ["Geist.ttf", "GeistMono.ttf"]

    static func directory(inCheckout root: URL) -> URL {
        root.appendingPathComponent("Resources/Fonts", isDirectory: true)
    }

    /// Registered once for this process; false when a file is missing, and
    /// the app then stays in the system font.
    static let registered: Bool = {
        guard let directory = bundledDirectory() else { return false }
        var found = true
        for file in files {
            let url = directory.appendingPathComponent(file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                found = false
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return found && NSFont(name: sans, size: 12) != nil
    }()

    /// The app bundle's copy, or the checkout's for a plain `swift build` binary.
    private static func bundledDirectory() -> URL? {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        return WallpaperAsset.checkoutRoot(from: Bundle.main.bundleURL).map(directory(inCheckout:))
    }
}

extension Font {
    static func dm(
        _ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default
    ) -> Font {
        if let family = DMFont.family(for: design) {
            return .custom(family, fixedSize: DMFont.size(size)).weight(weight)
        }
        return .system(size: DMFont.size(size), weight: weight, design: design)
    }
}
