import XCTest
import SwiftUI
import AppKit
import DevmachineCore
@testable import DevmachineApp

final class PRStateStyleTests: XCTestCase {
    func testEachStateHasTheGitHubGlyph() {
        XCTAssertEqual(PRStateKind.open.symbol, "arrow.triangle.pull")
        XCTAssertEqual(PRStateKind.draft.symbol, "arrow.triangle.pull")
        XCTAssertEqual(PRStateKind.merged.symbol, "arrow.triangle.merge")
        XCTAssertEqual(PRStateKind.closed.symbol, "xmark.octagon")
    }

    func testEverySymbolExistsOnThisSystem() {
        for state in PRStateKind.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: state.symbol, accessibilityDescription: nil), state.symbol)
        }
    }

    /// GitHub's scheme, in the theme's own green, grey, purple and red.
    func testEachStateHasTheGitHubColour() {
        XCTAssertEqual(PRStateKind.open.colorToken, .success)
        XCTAssertEqual(PRStateKind.draft.colorToken, .muted)
        XCTAssertEqual(PRStateKind.merged.colorToken, .special)
        XCTAssertEqual(PRStateKind.closed.colorToken, .danger)
    }

    func testNoTwoStatesLookTheSameInAnyBuiltInTheme() {
        for theme in BuiltInThemes.all {
            let looks = PRStateKind.allCases.map { "\($0.symbol)|\(theme.color($0.colorToken).hex)" }
            XCTAssertEqual(Set(looks).count, PRStateKind.allCases.count, theme.id)
        }
    }
}

@MainActor
final class DMKindLabelTests: XCTestCase {
    func testTheTextReadsAtFourAndAHalfToOneOnBothPanelsInEveryBuiltInTheme() {
        for theme in BuiltInThemes.all {
            for panel in [ThemeColorToken.sidebar, .content] {
                let fill = theme.color(DMKindLabel.fill).composited(over: theme.color(panel))
                XCTAssertGreaterThanOrEqual(
                    theme.color(DMKindLabel.text).contrast(on: fill), 4.5, "\(theme.id) on \(panel.rawValue)")
            }
        }
    }

    func testEveryKindIsDrawnTheSame() throws {
        let fills = try ["ISSUE", "DOC", "PR", "LINEAR"].map { try fillPixel(DMKindLabel(text: $0)) }
        XCTAssertEqual(Set(fills).count, 1)
    }

    private func fillPixel(_ label: DMKindLabel) throws -> String {
        let renderer = ImageRenderer(content: label.background(Color.dmSidebarBg))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.nsImage)
        let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let color = try XCTUnwrap(bitmap.colorAt(x: 4, y: bitmap.pixelsHigh / 2))
        return String(format: "%.3f %.3f %.3f", color.redComponent, color.greenComponent, color.blueComponent)
    }
}
