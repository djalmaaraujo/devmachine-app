import Foundation
import XCTest
@testable import DevmachineCore

enum ThemeFixtures {
    static func data(_ name: String, file: StaticString = #filePath) throws -> Data {
        let url = URL(fileURLWithPath: "\(file)")
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    /// The default theme's own file, to change one thing in.
    static func obsidian() throws -> String {
        try XCTUnwrap(BuiltInThemes.source(named: "obsidian"))
    }

    static func problems(_ yaml: String, fileName: String? = "obsidian") -> [String] {
        do {
            _ = try ThemeReader.read(yaml: yaml, package: "acme-look", fileName: fileName)
            return []
        } catch let error as ThemeReadError {
            return error.problems
        } catch {
            return ["\(error)"]
        }
    }
}
