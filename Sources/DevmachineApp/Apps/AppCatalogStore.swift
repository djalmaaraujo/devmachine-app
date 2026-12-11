import Foundation
import DevmachineCore

/// The apps `devmachine apps list` names: the places the rail shows after
/// its own. The last list read is kept, so the rail is whole on the next
/// launch before the CLI has answered, and a read that fails changes nothing.
@MainActor
final class AppCatalogStore: ObservableObject {
    static let shared = AppCatalogStore()

    struct Reading: Sendable {
        var data: Data?
        var configDirectory: String?
    }

    @Published private(set) var catalog = AppCatalog()
    /// The catalog came from the CLI this run, not from the last launch.
    private(set) var isFresh = false

    var apps: [AppEntry] { catalog.shown }
    var rail: [AppEntry] { catalog.onRail }

    func app(_ id: String) -> AppEntry? { apps.first { $0.id == id } }

    private static let cacheKey = "appCatalog"
    private static let profilesKey = "appWebProfiles"

    private let read: @Sendable () throws -> Reading
    private let defaults: UserDefaults?
    private let forget: @MainActor (UUID, @escaping @MainActor (Bool) -> Void) -> Void
    private var running = false
    private var again = false
    private var pinned = false
    private var started = false
    private var configObserver: NSObjectProtocol?
    private var folderWatcher: BoardFileWatcher?
    private var watchedFolder: String?
    private static let log = AppLogChannel(category: "apps")

    init(
        read: @escaping @Sendable () throws -> Reading = { try AppCatalogStore.liveRead() },
        defaults: UserDefaults? = AppCatalogStore.liveDefaults(),
        forget: @escaping @MainActor (UUID, @escaping @MainActor (Bool) -> Void) -> Void = {
            AppWebViews.shared.forget(profile: $0, done: $1)
        }
    ) {
        self.read = read
        self.defaults = defaults
        self.forget = forget
        if let data = defaults?.data(forKey: Self.cacheKey), let cached = try? AppCatalog.decode(data) {
            catalog = cached
        }
    }

    /// Nothing is kept in demo mode or under XCTest.
    nonisolated static func liveDefaults() -> UserDefaults? {
        DemoMode.isActive || NSClassFromString("XCTestCase") != nil ? nil : .standard
    }

    nonisolated static func liveRead() throws -> Reading {
        let cli = try DevmachineCLI.resolve()
        return Reading(data: try cli.appsList(), configDirectory: try? cli.configPath().path)
    }

    func start() {
        guard !started else { return }
        started = true
        if DemoMode.isActive {
            // Only the apps walk has apps: every other demo screen keeps the
            // rail the website's captures were made with.
            let walksApps = ProcessInfo.processInfo.environment["DEVMACHINE_DEMO_WALK"] == "apps"
            pin(walksApps ? DemoData.appCatalog : AppCatalog())
            return
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: ConfigDirectoryWatcher.changed, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadSoon() }
        }
        reloadSoon()
    }

    func reloadSoon() {
        Task { await reload() }
    }

    func reload() async {
        guard !pinned else { return }
        guard !running else {
            again = true
            return
        }
        running = true
        let read = self.read
        let result = await Task.detached { Result { try read() } }.value
        running = false
        switch result {
        case let .success(reading):
            watch(reading.configDirectory)
            apply(reading.data)
        case let .failure(error):
            Self.log.error("reading the apps failed: \(error.localizedDescription)")
        }
        if again {
            again = false
            await reload()
        }
    }

    /// Demo mode and tests: the catalog stays this one, and the CLI is never
    /// asked.
    func pin(_ catalog: AppCatalog) {
        self.catalog = catalog
        isFresh = true
        pinned = true
    }

    private func apply(_ data: Data?) {
        // A CLI from before apps: no list, which is not an empty one.
        guard let data else { return }
        guard let next = try? AppCatalog.decode(data), next.format == AppCatalog.format else {
            Self.log.error("devmachine apps list printed a list this app cannot read")
            return
        }
        isFresh = true
        if next != catalog {
            catalog = next
            AppWebViews.shared.keep(only: Set(next.shown.map(\.id)))
            AppViewsStores.shared.keep(only: Set(next.shown.map(\.id)))
            AppModel.shared?.leaveMissingApp(listed: next.shown)
        }
        defaults?.set(data, forKey: Self.cacheKey)
        forgetOrphans(of: next)
    }

    /// A profile whose app is gone loses its cookies and storage: removing
    /// an app is how a person signs it out for good.
    /// A profile leaves the known ones only once its data is really gone: a
    /// removal WebKit refused is asked for again with the next list.
    private func forgetOrphans(of catalog: AppCatalog) {
        let known = knownProfiles
        let seen = known.union(catalog.profiles)
        if seen != known { knownProfiles = seen }
        for profile in AppProfiles.orphans(known: known, catalog: catalog) where !forgetting.contains(profile) {
            forgetting.insert(profile)
            forget(profile) { [weak self] removed in
                guard let self else { return }
                self.forgetting.remove(profile)
                if removed, !self.catalog.profiles.contains(profile) { self.knownProfiles.remove(profile) }
            }
        }
    }

    private var forgetting: Set<UUID> = []

    private var knownProfiles: Set<UUID> {
        get { Set((defaults?.stringArray(forKey: Self.profilesKey) ?? []).compactMap(UUID.init(uuidString:))) }
        set { defaults?.set(newValue.map(\.uuidString).sorted(), forKey: Self.profilesKey) }
    }

    /// The CLI writes an app by renaming a file inside `apps/`, which the
    /// configuration folder's own watcher does not see.
    private func watch(_ configDirectory: String?) {
        guard let configDirectory else { return }
        let folder = URL(fileURLWithPath: configDirectory).appendingPathComponent("apps")
        guard folderWatcher?.isWatching != true || watchedFolder != folder.path else { return }
        watchedFolder = folder.path
        folderWatcher = BoardFileWatcher(fileURL: folder.appendingPathComponent(".apps")) { [weak self] in
            self?.reloadSoon()
        }
    }
}
