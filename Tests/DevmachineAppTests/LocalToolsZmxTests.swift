import XCTest
@testable import DevmachineApp
@testable import DevmachineCore

final class LocalToolsZmxTests: XCTestCase {
    private func bundle(with files: [String]) throws -> Bundle {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("zmx-\(UUID().uuidString).bundle")
        let resources = root.appendingPathComponent("Contents/Resources/zmx")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        for name in files {
            FileManager.default.createFile(atPath: resources.appendingPathComponent(name).path, contents: Data())
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return try XCTUnwrap(Bundle(url: root))
    }

    func testBothBinariesAreFoundInTheBundle() throws {
        let found = try XCTUnwrap(LocalTools.zmx(bundle: try bundle(with: ["zmx", "zmx-legacy"]), exists: { _ in true }))
        XCTAssertTrue(found.current.hasSuffix("/zmx/zmx"))
        XCTAssertTrue(found.legacy?.hasSuffix("/zmx/zmx-legacy") ?? false)
    }

    func testABuildWithoutTheLegacyBinaryReachesOnlyTheCurrentOne() throws {
        let found = try XCTUnwrap(LocalTools.zmx(bundle: try bundle(with: ["zmx"]), exists: { _ in true }))
        XCTAssertNil(found.legacy)
    }

    func testWithoutTheCurrentBinaryThereIsNoMultiplexer() throws {
        XCTAssertNil(LocalTools.zmx(bundle: try bundle(with: ["zmx-legacy"]), exists: { _ in true }))
    }

    func testAKeptListingExpires() {
        let kept = KeptListing(seconds: 5)
        let now = Date()
        kept.keep("name=old\tpid=1", now: now)
        XCTAssertEqual(kept.fresh(now: now.addingTimeInterval(4)), "name=old\tpid=1")
        XCTAssertNil(kept.fresh(now: now.addingTimeInterval(6)))
    }
}
