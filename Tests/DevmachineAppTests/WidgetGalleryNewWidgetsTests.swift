import XCTest
import DevmachineCore
@testable import DevmachineApp

final class WidgetGalleryNewWidgetsTests: XCTestCase {
    func testHomeOffersEveryTemplateAsItsOwnRow() {
        let offer = WidgetGalleryNewWidgets.home(canEdit: true, sharedReason: nil)
        XCTAssertEqual(offer?.templates, [.command, .urlStatus, .webPage, .prompt, .session, .button, .toggle, .buttons, .launcher, .slider, .select, .stat, .progress, .uptime, .grid, .top, .timeseries, .heatmap])
        XCTAssertEqual(offer?.enabled, true)
    }

    func testHomeStillShowsTheTemplatesWhileTheBoardCannotChange() {
        let offer = WidgetGalleryNewWidgets.home(canEdit: false, sharedReason: nil)
        XCTAssertEqual(offer?.templates.count, InlineWidgetTemplate.allCases.count)
        XCTAssertEqual(offer?.enabled, false)
    }

    func testASharedReasonDisablesTheTemplates() {
        let offer = WidgetGalleryNewWidgets.of(templates: [.command], canMake: true, sharedReason: "home.yml is broken")
        XCTAssertEqual(offer?.enabled, false)
    }

    func testTheMenuBarOffersOnlyOneLineTemplates() {
        let offer = WidgetGalleryNewWidgets.of(
            templates: InlineWidgetTemplate.offered(on: "slot"), canMake: true, sharedReason: nil)
        XCTAssertEqual(offer?.templates, [.command, .urlStatus])
    }

    func testNoTemplatesMeansNoNewWidgetSection() {
        XCTAssertNil(WidgetGalleryNewWidgets.of(templates: [], canMake: true, sharedReason: nil))
    }

    func testThePainelKitSectionOffersEveryPainelViewOnce() {
        let drawn = WidgetGalleryNewWidgets.drawings(of: InlineWidgetTemplate.allCases)
        XCTAssertEqual(drawn.map(\.view.name).sorted(), PainelViews.all.map(\.name).sorted())
        XCTAssertTrue(drawn.contains { $0.template == .command && $0.view.name == PainelViews.arcGauge })
        XCTAssertTrue(drawn.contains { $0.template == .top && $0.view.name == "painel.donut" })
        XCTAssertTrue(WidgetGalleryNewWidgets.drawings(of: InlineWidgetTemplate.offered(on: "slot"))
            .allSatisfy { $0.template == .command })
    }
}
