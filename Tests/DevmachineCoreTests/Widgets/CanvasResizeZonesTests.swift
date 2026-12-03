import CoreGraphics
import XCTest
@testable import DevmachineCore

final class CanvasResizeZonesTests: XCTestCase {
    private let card = CanvasResizeCard(id: "a", rect: CGRect(x: 100, y: 100, width: 300, height: 200), z: 1)

    private func edges(_ x: CGFloat, _ y: CGFloat, _ cards: [CanvasResizeCard]? = nil) -> CanvasEdges? {
        CanvasResizeZones.target(at: CGPoint(x: x, y: y), cards: cards ?? [card])?.edges
    }

    func testEachSideIsHeldFromJustOutsideAndJustInsideTheCard() {
        XCTAssertEqual(edges(95, 200), [.left])
        XCTAssertEqual(edges(103, 200), [.left])
        XCTAssertEqual(edges(404, 200), [.right])
        XCTAssertEqual(edges(250, 304), [.bottom])
        XCTAssertEqual(edges(250, 297), [.bottom])
    }

    func testTheCornersHoldTwoEdges() {
        XCTAssertEqual(edges(99, 301), [.left, .bottom])
        XCTAssertEqual(edges(401, 301), [.right, .bottom])
        XCTAssertEqual(edges(99, 99), [.left, .top])
        XCTAssertEqual(edges(401, 99), [.right, .top])
        XCTAssertEqual(edges(110, 302), [.left, .bottom], "along the bottom, near the corner")
    }

    func testTheTopEdgeAloneAndTheInsideBelongToTheCard() {
        XCTAssertNil(edges(250, 97))
        XCTAssertNil(edges(250, 102))
        XCTAssertNil(edges(250, 200))
        XCTAssertNil(edges(80, 200), "too far out")
    }

    func testAWidgetStackedHigherHidesTheBandsUnderIt() {
        let over = CanvasResizeCard(id: "b", rect: CGRect(x: 380, y: 150, width: 200, height: 100), z: 2)
        XCTAssertNil(edges(402, 200, [card, over]), "inside the higher card")
        XCTAssertEqual(CanvasResizeZones.target(at: CGPoint(x: 377, y: 200), cards: [card, over])?.id, "b")
        XCTAssertEqual(CanvasResizeZones.target(at: CGPoint(x: 402, y: 120), cards: [card, over])?.id, "a")
    }
}
