import XCTest
import SwiftUI
import PainelKit
import DevmachineCore
@testable import DevmachineApp

/// PainelKit draws with the theme being drawn, never with its own colours.
@MainActor
final class PainelBridgeTests: XCTestCase {
    func testEveryBuiltInThemeLendsItsColoursToPainelKit() {
        for theme in BuiltInThemes.all {
            let painel = PainelBridge.theme(theme)
            func color(_ token: ThemeColorToken) -> Color { Color(theme.color(token)) }
            XCTAssertEqual(painel.colors.accent, color(.accent), theme.name)
            XCTAssertEqual(painel.colors.strong, color(.ink), theme.name)
            XCTAssertEqual(painel.colors.text, color(.text), theme.name)
            XCTAssertEqual(painel.colors.muted, color(.muted), theme.name)
            XCTAssertEqual(painel.colors.card, color(.surface), theme.name)
            XCTAssertEqual(painel.colors.track, color(.divider), theme.name)
            XCTAssertEqual(painel.colors.ok, color(.success), theme.name)
            XCTAssertEqual(painel.colors.warn, color(.warning), theme.name)
            XCTAssertEqual(painel.colors.crit, color(.danger), theme.name)
            XCTAssertEqual(painel.colors.palette.first, color(.accent), theme.name)
            XCTAssertEqual(painel.cardShadow, theme.appearance == .light, theme.name)
        }
    }

    func testALevelBecomesTheStatusWithTheSameMeaning() {
        XCTAssertEqual(PainelBridge.status(.ok), .ok)
        XCTAssertEqual(PainelBridge.status(.warn), .warn)
        XCTAssertEqual(PainelBridge.status(.bad), .crit)
        XCTAssertEqual(PainelBridge.status(.neutral), .unknown)
        XCTAssertFalse(PainelBridge.status(.neutral).isProblem)
    }

    func testASizeInPointsIsCountedInPainelUnits() {
        XCTAssertEqual(PainelBridge.size(Double(PainelBridge.unit)), 1)
        XCTAssertEqual(PainelBridge.size(Double(PainelBridge.unit) * 2.5), 2.5)
    }

    func testEachRangeLabelsItsTimeAxisAtItsOwnStep() {
        XCTAssertEqual(TimeSeriesWidgetView.axis(.hour).unit, .minute)
        XCTAssertEqual(TimeSeriesWidgetView.axis(.hour).every, 15)
        XCTAssertEqual(TimeSeriesWidgetView.axis(.day).unit, .hour)
        XCTAssertEqual(TimeSeriesWidgetView.axis(.day).every, 6)
        XCTAssertEqual(TimeSeriesWidgetView.axis(.week).unit, .day)
        XCTAssertEqual(TimeSeriesWidgetView.axis(.week).every, 1)
    }
}
