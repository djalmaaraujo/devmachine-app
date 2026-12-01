import XCTest
@testable import DevmachineCore

/// `theme-contract-1.json` is a copy of the CLI's
/// `internal/themes/testdata/contract.json` (`devmachine themes schema
/// --json`). It keeps the app's and the CLI's reading of the format the same.
final class ThemeContractTests: XCTestCase {
    private func contract() throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: ThemeFixtures.data("theme-contract-1.json"))
        return try XCTUnwrap(object as? [String: Any])
    }

    func testTheFormatAndTheNamesAreTheOnesThisAppReads() throws {
        let contract = try contract()
        XCTAssertEqual(contract["format"] as? Int, ThemeFormat.version)
        XCTAssertEqual(contract["appearances"] as? [String], ThemeAppearance.allCases.map(\.rawValue))
        XCTAssertEqual(contract["name_pattern"] as? String, ThemeFormat.namePattern)
        XCTAssertEqual(contract["syntax"] as? [String], ThemeSyntaxToken.allCases.map(\.rawValue))
        XCTAssertEqual(
            contract["radius_range"] as? [Double],
            [ThemeFormat.radiusRange.lowerBound, ThemeFormat.radiusRange.upperBound])
        let terminal = try XCTUnwrap(contract["terminal"] as? [String: Any])
        XCTAssertEqual(terminal["colors"] as? [String], ThemeFormat.terminalColorKeys)
        XCTAssertEqual(terminal["ansi"] as? Int, ThemeFormat.ansiCount)
    }

    func testTheColoursAreTheSameInTheSameOrderWithTheSameOpaqueOnes() throws {
        let colors = try XCTUnwrap(try contract()["colors"] as? [[String: Any]])
        XCTAssertEqual(colors.map { $0["name"] as? String }, ThemeColorToken.allCases.map(\.rawValue))
        for (entry, token) in zip(colors, ThemeColorToken.allCases) {
            XCTAssertEqual(entry["opaque"] as? Bool ?? false, token.mustBeOpaque, token.rawValue)
            XCTAssertFalse((entry["summary"] as? String ?? "").isEmpty, token.rawValue)
        }
    }

    func testTheRadiiAndTheirDefaultsAreTheSame() throws {
        let radii = try XCTUnwrap(try contract()["radii"] as? [[String: Any]])
        XCTAssertEqual(radii.map { $0["name"] as? String }, ThemeRadiusToken.allCases.map(\.rawValue))
        XCTAssertEqual(radii.map { $0["default"] as? Double }, ThemeRadiusToken.allCases.map(\.defaultValue))
    }

    func testTheContrastRulesAreTheSame() throws {
        let rules = try XCTUnwrap(try contract()["contrast"] as? [[String: Any]]).map {
            ThemeContrastRule(
                foreground: $0["foreground"] as? String ?? "", background: $0["background"] as? String ?? "",
                minimum: $0["minimum"] as? Double ?? 0)
        }
        func sorted(_ rules: [ThemeContrastRule]) -> [String] {
            rules.map { "\($0.foreground)|\($0.background)|\($0.minimum)" }.sorted()
        }
        XCTAssertEqual(sorted(rules), sorted(ThemeContrast.rules))
    }
}
