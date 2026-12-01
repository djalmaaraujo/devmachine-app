import XCTest
@testable import DevmachineCore

final class ThemeColorTests: XCTestCase {
    func testReadsSixAndEightDigitsInEitherCase() throws {
        let opaque = try XCTUnwrap(ThemeColor(hex: "#0e0F11"))
        XCTAssertEqual(opaque.red, 14.0 / 255, accuracy: 0.0001)
        XCTAssertEqual(opaque.blue, 17.0 / 255, accuracy: 0.0001)
        XCTAssertTrue(opaque.isOpaque)
        let clear = try XCTUnwrap(ThemeColor(hex: "#FFFFFF80"))
        XCTAssertEqual(clear.alpha, 128.0 / 255, accuracy: 0.0001)
        XCTAssertFalse(clear.isOpaque)
    }

    func testRefusesAnythingElse() {
        for text in ["", "0E0F11", "#FFF", "#0E0F1", "#0E0F11F", "#GG0000", "red", "#0E0F11FF00", "# 0E0F1"] {
            XCTAssertNil(ThemeColor(hex: text), text)
        }
    }

    func testPrintsUpperCaseAndLeavesAnOpaqueAlphaOut() {
        XCTAssertEqual(ThemeColor(hex: "#0e0f11")?.hex, "#0E0F11")
        XCTAssertEqual(ThemeColor(hex: "#0e0f11ff")?.hex, "#0E0F11")
        XCTAssertEqual(ThemeColor(hex: "#ffffff14")?.hex, "#FFFFFF14")
    }

    func testContrastIsTheWCAGRatio() throws {
        let black = try XCTUnwrap(ThemeColor(hex: "#000000")), white = try XCTUnwrap(ThemeColor(hex: "#FFFFFF"))
        XCTAssertEqual(white.contrast(on: black), 21, accuracy: 0.01)
        XCTAssertEqual(black.contrast(on: white), 21, accuracy: 0.01)
        XCTAssertEqual(white.contrast(on: white), 1, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(ThemeColor(hex: "#767676")).contrast(on: white), 4.54, accuracy: 0.01)
    }

    func testASeeThroughColourIsLaidOverTheBackgroundFirst() throws {
        let black = try XCTUnwrap(ThemeColor(hex: "#000000"))
        let half = try XCTUnwrap(ThemeColor(hex: "#FFFFFF80"))
        XCTAssertEqual(half.composited(over: black).hex, "#808080")
        XCTAssertEqual(
            half.contrast(on: black), try XCTUnwrap(ThemeColor(hex: "#808080")).contrast(on: black), accuracy: 0.001)
    }
}
