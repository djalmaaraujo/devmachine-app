import XCTest
@testable import DevmachineCore

/// Every built-in theme keeps body text at WCAG AA or better.
final class ThemeContrastTests: XCTestCase {
    func testEveryBuiltInPassesEveryRule() {
        for theme in BuiltInThemes.all {
            let measures = ThemeContrast.measures(of: theme)
            XCTAssertEqual(measures.count, ThemeContrast.rules.count, theme.id)
            for measure in measures {
                XCTAssertGreaterThanOrEqual(
                    measure.ratio, measure.rule.minimum,
                    "\(theme.id): \(measure.rule.foreground) on \(measure.rule.background)")
            }
        }
    }

    func testBodyTextMeetsAAOnEverySurfaceOfEveryBuiltIn() {
        let surfaces: [ThemeColorToken] = [.content, .sidebar, .surface, .inset]
        for theme in BuiltInThemes.all {
            for surface in surfaces {
                for text in [ThemeColorToken.ink, .text, .muted] {
                    XCTAssertGreaterThanOrEqual(
                        theme.color(text).contrast(on: theme.color(surface)), 4.5,
                        "\(theme.id): \(text.rawValue) on \(surface.rawValue)")
                }
            }
            XCTAssertGreaterThanOrEqual(theme.color(.onAccent).contrast(on: theme.color(.accent)), 4.5, theme.id)
            XCTAssertGreaterThanOrEqual(theme.color(.onDanger).contrast(on: theme.color(.dangerFill)), 4.5, theme.id)
            XCTAssertGreaterThanOrEqual(
                theme.color(.onWallpaper).contrast(on: theme.color(.wallpaperTop)), 4.5, theme.id)
        }
    }

    func testTextStaysReadableOnAHoveredOrSelectedRow() {
        for theme in BuiltInThemes.all {
            for tint in [ThemeColorToken.hover, .selection, .active] {
                for surface in [ThemeColorToken.content, .sidebar] {
                    let row = theme.color(tint).composited(over: theme.color(surface))
                    XCTAssertGreaterThanOrEqual(
                        theme.color(.text).contrast(on: row), 4.5, "\(theme.id): \(tint.rawValue) on \(surface.rawValue)")
                    XCTAssertGreaterThanOrEqual(
                        theme.color(.muted).contrast(on: row), 4.5, "\(theme.id): muted, \(tint.rawValue)")
                }
            }
        }
    }

    func testTheTerminalAndCodeAreReadable() throws {
        for theme in BuiltInThemes.all {
            let terminal = try XCTUnwrap(theme.terminal)
            XCTAssertGreaterThanOrEqual(terminal.foreground.contrast(on: terminal.background), 4.5, theme.id)
            // Every ANSI colour but black-on-black and its bright twin.
            for (index, color) in terminal.ansi.enumerated() where index != 0 && index != 8 {
                XCTAssertGreaterThanOrEqual(color.contrast(on: terminal.background), 3, "\(theme.id) ansi \(index)")
            }
            for (token, color) in try XCTUnwrap(theme.syntax) {
                XCTAssertGreaterThanOrEqual(
                    color.contrast(on: theme.color(.inset)), 3, "\(theme.id) syntax \(token.rawValue)")
            }
        }
    }

    func testTheRulesNameOnlyKnownColours() {
        let known = Set(ThemeColorToken.allCases.map(\.rawValue))
            .union([ThemeContrast.terminalForeground, ThemeContrast.terminalBackground])
        for rule in ThemeContrast.rules {
            XCTAssertTrue(known.contains(rule.foreground), rule.foreground)
            XCTAssertTrue(known.contains(rule.background), rule.background)
        }
    }
}
