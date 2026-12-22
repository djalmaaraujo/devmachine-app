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

    func testAGaugeScaleIsColouredByItsThresholds() {
        var view = WidgetView(kind: "gauge")
        XCTAssertTrue(PainelBridge.zones(view, scale: 0...100).isEmpty, "no threshold fills up to the value")
        view.warn = 70
        view.crit = 90
        let both = PainelBridge.zones(view, scale: 0...100)
        XCTAssertEqual(both.map(\.range), [0...70, 70...90, 90...100])
        XCTAssertEqual(both.map(\.level), [.ok, .warn, .bad])
        view.crit = nil
        XCTAssertEqual(PainelBridge.zones(view, scale: 0...100).map(\.level), [.ok, .warn])
        view.warn = 150
        XCTAssertEqual(PainelBridge.zones(view, scale: 0...100).map(\.range), [0...100], "a threshold past the end is the end")
    }

    func testPainelKitWritesNumbersTheWayTheAppDoes() {
        XCTAssertEqual(PainelFormat.compact(2048, locale: PainelBridge.locale), "2048")
        XCTAssertEqual(PainelFormat.compact(1.5, locale: PainelBridge.locale), "1.50")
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
