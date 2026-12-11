import XCTest
@testable import DevmachineCore

final class AppBoardPageTests: XCTestCase {
    private var config: URL!

    override func setUpWithError() throws {
        config = FileManager.default.temporaryDirectory.appendingPathComponent("app-board-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: config)
    }

    private var page: String { config.appendingPathComponent("boards/home/acme-desk-status.yml").path }

    private func shipped(surface: String = DefaultBoard.surface) throws -> String {
        let board = Board(surface: surface, widgets: [
            BoardWidget(
                id: "clock", type: "devmachine-app/clock", frame: BoardFrame(x: 24, y: 24, w: 336, h: 168),
                size: "medium", z: 0),
        ])
        let path = config.appendingPathComponent("board.yml").path
        try board.encodeFile().write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    private func read() throws -> Board {
        try Board.decodeFile(String(contentsOfFile: page, encoding: .utf8))
    }

    func testThePageStartsAsTheBoardThePackageShips() throws {
        XCTAssertTrue(try AppBoardPage.prepare(board: page, defaultBoard: try shipped()))
        XCTAssertEqual(try read().widgets.map(\.id), ["clock"])
    }

    func testWithNoShippedBoardThePageStartsEmpty() throws {
        XCTAssertTrue(try AppBoardPage.prepare(board: page, defaultBoard: nil))
        let board = try read()
        XCTAssertEqual(board.surface, DefaultBoard.surface)
        XCTAssertTrue(board.widgets.isEmpty)
    }

    func testAShippedBoardForAnotherSurfaceIsNotCopied() throws {
        XCTAssertTrue(try AppBoardPage.prepare(board: page, defaultBoard: try shipped(surface: "sidebar")))
        XCTAssertTrue(try read().widgets.isEmpty)
    }

    func testAPageAlreadyThereIsNeverReplaced() throws {
        try AppBoardPage.prepare(board: page, defaultBoard: nil)
        XCTAssertFalse(try AppBoardPage.prepare(board: page, defaultBoard: try shipped()))
        XCTAssertTrue(try read().widgets.isEmpty)
    }

    func testNothingIsMadeWithoutAConfigurationFolder() throws {
        try FileManager.default.removeItem(at: config)
        XCTAssertThrowsError(try AppBoardPage.prepare(board: page, defaultBoard: nil)) { error in
            XCTAssertEqual(error as? AppBoardPage.Problem, .noConfigurationFolder)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: config.path))
    }
}
