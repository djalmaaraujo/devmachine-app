import XCTest
@testable import DevmachineCore

final class AppHomeWidgetsTests: XCTestCase {
    private func entry(_ type: String, auto: Bool = true) -> BoardWidget {
        BoardWidget(
            id: "one", type: type, frame: BoardFrame(x: 0, y: 0, w: 320, h: auto ? 0 : 160),
            size: auto ? BoardWidget.autoSize : "medium", z: 1)
    }

    private func olderCatalog() -> WidgetCatalog {
        WidgetCatalog(engine: "1.8", packagesRelease: "v41", widgets: [
            CatalogWidget(
                name: "devmachine-app/clock", source: CatalogSource(name: "app/clock", every: "60s"), viewKind: "app.clock",
                sizes: ["medium"], defaultSize: "medium"),
        ])
    }

    func testEveryBuiltInHomeWidgetNamesAProviderAndAViewOfTheContract() {
        let contract = WidgetContract.current
        XCTAssertFalse(AppHomeWidgets.all.isEmpty)
        for widget in AppHomeWidgets.all {
            XCTAssertNotNil(contract.minimumInterval(for: widget.source.name), widget.name)
            XCTAssertTrue(contract.view(widget.viewKind, accepts: widget.source.name), widget.name)
            XCTAssertEqual(contract.views[widget.viewKind]?.layouts, ["canvas"], widget.name)
            XCTAssertEqual(widget.fits, ["canvas"])
            XCTAssertEqual(widget.surfaces, ["home"])
            XCTAssertEqual(widget.places, [], "nothing is placed on a board by itself")
            XCTAssertTrue(widget.sizes.contains(widget.defaultSize), widget.name)
            XCTAssertFalse(widget.summary.isEmpty, widget.name)
        }
    }

    func testABuiltInWidgetResolvesWithACatalogThatDoesNotListIt() {
        for widget in AppHomeWidgets.all {
            let grows = WidgetContract.current.viewGrows(widget.viewKind)
            guard case let .ready(resolved)? = HomeCatalog.resolve(entry(widget.name, auto: grows), catalog: olderCatalog()) else {
                return XCTFail("\(widget.name) did not resolve")
            }
            XCTAssertEqual(resolved.provider, widget.source.name)
            XCTAssertEqual(resolved.viewKind, widget.viewKind)
            XCTAssertNil(resolved.source, "the app draws it; nothing runs")
        }
    }

    func testABuiltInWidgetResolvesBeforeAnyCatalogIsRead() {
        for widget in AppHomeWidgets.all {
            let grows = WidgetContract.current.viewGrows(widget.viewKind)
            guard case .ready? = HomeCatalog.resolve(entry(widget.name, auto: grows), catalog: nil) else {
                return XCTFail("\(widget.name) waited for the catalog")
            }
        }
    }

    func testAnyOtherTypeStillWaitsForTheCatalog() {
        XCTAssertNil(HomeCatalog.resolve(entry("acme-tools/load"), catalog: nil))
        XCTAssertEqual(HomeCatalog.resolve(entry("acme-tools/load"), catalog: olderCatalog()), .notFound(type: "acme-tools/load"))
    }

    func testACatalogEntryOfTheSameNameWins() throws {
        let name = try XCTUnwrap(AppHomeWidgets.all.first).name
        var catalog = olderCatalog()
        let theirs = CatalogWidget(
            name: name, summary: "From the release.", source: CatalogSource(name: "app/clock", every: "60s"),
            viewKind: "app.clock", sizes: ["medium"], defaultSize: "medium")
        catalog = WidgetCatalog(engine: "1.8", packagesRelease: "v43", widgets: catalog.widgets + [theirs])
        XCTAssertEqual(HomeCatalog.merged(catalog).widgets.filter { $0.name == name }, [theirs])
    }

    func testTheGalleryListsTheBuiltInWidgetsWithOrWithoutACatalog() {
        let names = AppHomeWidgets.all.map(\.name)
        XCTAssertEqual(HomeCatalog.galleryEntries(nil).map(\.name), names)
        let listed = HomeCatalog.galleryEntries(olderCatalog()).map(\.name)
        XCTAssertTrue(listed.contains("devmachine-app/clock"))
        for name in names { XCTAssertTrue(listed.contains(name), name) }
    }

    func testAGrowingBuiltInWidgetIsAddedAutoAndSurvivesTheBoardFile() throws {
        let board = Board(surface: "home", widgets: [])
        for widget in AppHomeWidgets.all {
            let instance = WidgetPlacer.newInstance(of: widget, on: board, canvasWidth: 1280, catalog: nil)
            XCTAssertEqual(instance.isAuto, WidgetContract.current.viewGrows(widget.viewKind), widget.name)
            let text = BoardCodec.encode(Board(surface: "home", widgets: [instance]))
            let read = try BoardCodec.decode(text)
            XCTAssertEqual(read.widgets, [instance])
            XCTAssertTrue(text.contains("type: \(widget.name)"), "a typed entry, which every CLI leaves alone")
        }
    }

    func testAutoOnAViewThatDoesNotGrowIsRefused() {
        for widget in AppHomeWidgets.all where !WidgetContract.current.viewGrows(widget.viewKind) {
            guard case .refused? = HomeCatalog.resolve(entry(widget.name, auto: true), catalog: nil) else {
                return XCTFail("\(widget.name) took size auto")
            }
        }
    }
}
