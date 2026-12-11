import AppKit
import CryptoKit
import DevmachineCore

/// The favicons of the web apps that picked no icon. One per site, kept on
/// disk and asked for again after a week; a site that has none is left alone
/// for a day. Every read and every fetch is off the main thread: the rail
/// draws the app's initials until an icon is there, and never waits.
@MainActor
final class AppFaviconStore: ObservableObject {
    static let shared = AppFaviconStore()

    struct Fetcher: Sendable {
        /// The bytes at an address, nil when it did not answer with any.
        var data: @Sendable (URL) async -> Data?
    }

    struct Entry: Codable, Equatable {
        var checkedAt: Date
        var found: Bool
    }

    @Published private(set) var images: [String: NSImage] = [:]

    private let folder: URL?
    private let fetcher: Fetcher?
    private let now: @Sendable () -> Date
    private var index: [String: Entry] = [:]
    private var indexLoading: Task<Void, Never>?
    private var busy: Set<String> = []
    private var nextCheck: [String: Date] = [:]
    private var readFromDisk: Set<String> = []
    private static let log = AppLogChannel(category: "apps")
    nonisolated static let side = 64

    init(
        folder: URL? = AppFaviconStore.liveFolder(), fetcher: Fetcher? = AppFaviconStore.liveFetcher(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.folder = folder
        self.fetcher = fetcher
        self.now = now
    }

    /// Nothing is kept, and nothing fetched, under XCTest. A demo fetches
    /// only when it was pointed at a page of its own.
    nonisolated static var isLive: Bool {
        guard NSClassFromString("XCTestCase") == nil else { return false }
        return !DemoMode.isActive || ProcessInfo.processInfo.environment["DEVMACHINE_DEMO_APP_URL"] != nil
    }

    nonisolated static func liveFolder() -> URL? {
        guard isLive else { return nil }
        if DemoMode.isActive { return URL(fileURLWithPath: DemoMode.boardsFolder).appendingPathComponent("app-icons") }
        return WidgetPlacementsFile.defaultFileURL.deletingLastPathComponent().appendingPathComponent("app-icons")
    }

    nonisolated static func liveFetcher() -> Fetcher? {
        guard isLive else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        return Fetcher { url in
            var request = URLRequest(url: url)
            request.setValue(PreviewUserAgent.current, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
                  !data.isEmpty, data.count <= 4_000_000
            else { return nil }
            return data
        }
    }

    /// The icon of the app's site when one is at hand, nil otherwise. Asking
    /// starts whatever is missing: the file on disk first, then the site.
    func image(for page: URL) -> NSImage? {
        let key = AppFavicon.key(for: page)
        let image = images[key]
        if !busy.contains(key), nextCheck[key].map({ now() >= $0 }) ?? true {
            busy.insert(key)
            Task { await self.refresh(key: key, page: page) }
        }
        return image
    }

    func refresh(key: String, page: URL) async {
        defer {
            busy.remove(key)
            // A view asks on every redraw: nothing is looked at again until
            // the site is due.
            nextCheck[key] = index[key].map { $0.checkedAt.addingTimeInterval(AppFavicon.retryAfter) }
        }
        await loadIndex()
        if images[key] == nil, !readFromDisk.contains(key), let file = file(for: key) {
            readFromDisk.insert(key)
            let data = await Task.detached { try? Data(contentsOf: file) }.value
            if let data, let image = NSImage(data: data) { images[key] = image }
        }
        guard let fetcher, isDue(key) else { return }
        let png = await Self.fetch(page: page, fetcher: fetcher)
        index[key] = Entry(checkedAt: now(), found: png != nil)
        if let png, let image = NSImage(data: png) {
            images[key] = image
            if let file = file(for: key) {
                await Task.detached {
                    try? FileManager.default.createDirectory(
                        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? png.write(to: file, options: .atomic)
                }.value
            }
        }
        await saveIndex()
    }

    /// A site is asked again a week after it answered, a day after it did
    /// not, and at once when the icon it gave is no longer on disk.
    private func isDue(_ key: String) -> Bool {
        guard let entry = index[key] else { return true }
        if entry.found, images[key] == nil { return true }
        let wait = entry.found ? AppFavicon.freshFor : AppFavicon.retryAfter
        return now().timeIntervalSince(entry.checkedAt) >= wait
    }

    private func file(for key: String) -> URL? {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appendingPathComponent(String(digest.prefix(32)) + ".png")
    }

    private var indexFile: URL? { folder?.appendingPathComponent("index.json") }

    /// Read once, and every caller waits for that one read: a second site
    /// asked for at launch must not find the index still empty.
    private func loadIndex() async {
        if indexLoading == nil {
            indexLoading = Task { [indexFile] in
                guard let indexFile else { return }
                let stored = await Task.detached { () -> [String: Entry]? in
                    guard let data = try? Data(contentsOf: indexFile) else { return nil }
                    return try? JSONDecoder().decode([String: Entry].self, from: data)
                }.value
                if let stored { self.index = stored.merging(self.index) { _, new in new } }
            }
        }
        await indexLoading?.value
    }

    private func saveIndex() async {
        guard let indexFile, let data = try? JSONEncoder().encode(index) else { return }
        await Task.detached {
            try? FileManager.default.createDirectory(
                at: indexFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: indexFile, options: .atomic)
        }.value
    }

    /// The page says where its icon is; `/favicon.ico` is tried last. The
    /// first address that answers with a picture wins, redrawn as a PNG.
    nonisolated static func fetch(page: URL, fetcher: Fetcher) async -> Data? {
        let html = await fetcher.data(page).flatMap { String(data: $0.prefix(600_000), encoding: .utf8)
            ?? String(data: $0.prefix(600_000), encoding: .isoLatin1) } ?? ""
        for candidate in AppFavicon.candidates(html: html, page: page).prefix(4) {
            guard let data = await fetcher.data(candidate), let png = png(from: data) else { continue }
            return png
        }
        return nil
    }

    /// The largest picture in the file, drawn into a square PNG. Nil when
    /// the bytes are not a picture, which is what a site with no icon sends.
    nonisolated static func png(from data: Data) -> Data? {
        guard let source = NSBitmapImageRep.imageReps(with: data)
            .compactMap({ $0 as? NSBitmapImageRep })
            .max(by: { $0.pixelsWide < $1.pixelsWide }),
              source.pixelsWide > 0, source.pixelsHigh > 0, let cgImage = source.cgImage,
              let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let drawn = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: drawn).representation(using: .png, properties: [:])
    }
}
