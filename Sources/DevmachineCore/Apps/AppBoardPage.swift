import Foundation

/// The page of Home behind a board app. Its file is made the first time the
/// app is opened: a copy of the board the package ships, else an empty page.
/// A file already there is never touched, so the page stays the person's.
public enum AppBoardPage {
    public enum Problem: Error, Equatable, LocalizedError {
        case noConfigurationFolder

        public var errorDescription: String? {
            "The devmachine configuration folder does not exist yet, so the app's page was not made."
        }
    }

    /// The configuration folder of a page file: `<config>/boards/home/<page>.yml`.
    public static func configDirectory(ofBoard board: String) -> URL {
        URL(fileURLWithPath: board).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @discardableResult
    public static func prepare(
        board: String, defaultBoard: String?, fileManager: FileManager = .default
    ) throws -> Bool {
        guard !fileManager.fileExists(atPath: board) else { return false }
        guard fileManager.fileExists(atPath: configDirectory(ofBoard: board).path) else {
            throw Problem.noConfigurationFolder
        }
        let url = URL(fileURLWithPath: board)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let defaultBoard, let shipped = fileManager.contents(atPath: defaultBoard),
           let text = String(data: shipped, encoding: .utf8),
           (try? BoardCodec.decode(text))?.surface == DefaultBoard.surface {
            try shipped.write(to: url, options: .atomic)
        } else {
            try Data(Board(surface: DefaultBoard.surface, widgets: []).encodeFile().utf8).write(to: url, options: .atomic)
        }
        return true
    }
}
