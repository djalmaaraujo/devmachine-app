import Foundation
import DevmachineCore

enum HomeBoardError: LocalizedError, Equatable {
    case noConfiguration
    case noConfigurationFolder

    var errorDescription: String? {
        switch self {
        case .noConfiguration:
            "Home has no layout file yet: the devmachine CLI has not said where its configuration lives."
        case .noConfigurationFolder:
            "Home was not reset: the devmachine configuration folder does not exist yet."
        }
    }
}

/// Home's board: the file, the catalog that gives each entry its meaning,
/// the once-only placements, and the refresh schedule.
@MainActor
final class HomeBoardController: ObservableObject {
    static let shared = HomeBoardController(pagesFile: HomePagesFile(fileURL: HomeBoardController.pagesURL()))

    @Published private(set) var store: BoardStore?
    /// Every Home, the first one first; only `current` has a board open.
    @Published private(set) var pages: [HomePage] = [.first]
    @Published private(set) var current: HomePage = .first
    /// +1 when the last change of page went forward, so the canvas slides
    /// in from the right side.
    @Published private(set) var pageDirection = 1
    /// How far the pages sit from their place, in canvas widths. Always 0
    /// in the app, where SwiftUI animates the turn; a demo walk captures
    /// still frames, so it steps this from 1 to 0 to draw the slide.
    @Published var pageSlide: Double = 0
    @Published var pagesError: String?
    /// The palette asked for a new page: the dots row shows the name prompt.
    @Published var asksForNewPage = false
    @Published private(set) var placementsError: String?
    /// The CLI did not say where its configuration lives, so no board can open.
    @Published private(set) var configurationUnknown = false
    let catalog: WidgetCatalogStore
    let runtime = WidgetRuntimeDriver()
    var canvasWidth = 1280
    var defaultBoard: @MainActor (_ canvasWidth: Int) -> Board = { DefaultBoard.make(harnesses: [], canvasWidth: $0) }

    private let placementsFile: WidgetPlacementsFile
    private var placements: WidgetPlacements
    private var configObserver: NSObjectProtocol?
    private var started = false
    private var openingFromConfiguration = false
    /// The configuration folder onboarding already read, so Home opens its
    /// board at once instead of asking the CLI again.
    private var handedConfigDirectory: String?
    private let configPath: @Sendable () async -> String?
    private var injectedSources: WidgetSourceController?
    /// Every page seen since launch stays open: its board, its watcher and
    /// what its widgets last showed, so coming back to it redraws nothing.
    @Published private(set) var openPages: [HomePage] = []
    private var open: [HomePage: OpenPage] = [:]
    private let pagesFile: HomePagesFile
    private var pagesState: HomePagesState
    private(set) var configDirectory: String?
    /// The page an app asked for before any board was open.
    private var pageToOpen: String?
    private var pagesWatcher: BoardFileWatcher?
    private var mounts = MountCount()
    private static let log = AppLogChannel(category: "widgets")

    init(
        placementsFile: WidgetPlacementsFile = WidgetPlacementsFile(fileURL: HomeBoardController.placementsURL()),
        catalog: WidgetCatalogStore = .shared,
        configPath: @escaping @Sendable () async -> String? = {
            await Task.detached { try? DevmachineCLI.resolve().configPath().path }.value
        },
        sources: WidgetSourceController? = nil,
        pagesFile: HomePagesFile = HomePagesFile(fileURL: nil)
    ) {
        self.pagesFile = pagesFile
        self.pagesState = pagesFile.load()
        self.placementsFile = placementsFile
        self.placements = placementsFile.load()
        self.catalog = catalog
        self.configPath = configPath
        self.injectedSources = sources
    }

    private final class OpenPage {
        let store: BoardStore
        var watcher: BoardFileWatcher?
        var watchedFolder: UInt64?
        var sources: WidgetSourceController?

        init(store: BoardStore) {
            self.store = store
        }
    }

    /// The current page's sources.
    var sources: WidgetSourceController { sources(for: current) }

    func store(for page: HomePage) -> BoardStore? { open[page]?.store }

    /// Created on first use, so tests that never touch source widgets never
    /// read the real approvals file. Each page has its own, under its own
    /// history name: two pages may hold a widget with the same id.
    func sources(for page: HomePage) -> WidgetSourceController {
        if let injectedSources { return injectedSources }
        if let made = open[page]?.sources { return made }
        let created = WidgetSourceController(runners: WidgetSourceLive.runners())
        created.keepHistory(under: page.id)
        if mounts.isMounted { created.start() }
        open[page]?.sources = created
        if open[page] == nil { injectedSources = created }
        return created
    }

    private func close(_ page: HomePage) {
        open[page]?.sources?.stop()
        open[page] = nil
        openPages.removeAll { $0 == page }
    }

    /// Nil in demo mode and under XCTest: the pages are then kept in memory.
    static func pagesURL() -> URL? {
        guard !DemoMode.isActive, NSClassFromString("XCTestCase") == nil else { return nil }
        return WidgetPlacementsFile.defaultFileURL.deletingLastPathComponent().appendingPathComponent("home-pages.json")
    }

    static func placementsURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let path = environment["DEVMACHINE_WIDGET_PLACEMENTS"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return WidgetPlacementsFile.defaultFileURL
    }

    func start() {
        guard !started else { return }
        started = true
        if DemoMode.isActive {
            catalog.pin(DemoData.widgetCatalog)
            open(configDirectory: DemoMode.boardsFolder)
            return
        }
        catalog.reloadIfIdle()
        observeConfiguration()
        openFromConfiguration()
    }

    /// Asks the CLI where its configuration lives; a reload asks again while
    /// no board is open, so a CLI installed after launch is picked up.
    func openFromConfiguration() {
        guard store == nil, !openingFromConfiguration else { return }
        if let handed = handedConfigDirectory {
            handedConfigDirectory = nil
            return open(configDirectory: handed)
        }
        openingFromConfiguration = true
        Task {
            let path = await configPath()
            openingFromConfiguration = false
            guard store == nil else { return }
            if let path { open(configDirectory: path) } else { configurationUnknown = true }
        }
    }

    /// Onboarding's packages release step read the catalog and the
    /// configuration folder: Home starts from both, so it is drawn whole on
    /// its first frame. The board itself still opens once the canvas has a
    /// width (`HomeCanvasView`), unless Home is already on screen.
    func handOff(_ fetched: PackagesFetch) {
        catalog.seed(fetched.catalog)
        guard store == nil, let directory = fetched.configDirectory else { return }
        handedConfigDirectory = directory
        if started { openFromConfiguration() }
    }

    func open(configDirectory: String) {
        for page in openPages { close(page) }
        self.configDirectory = configDirectory
        configurationUnknown = false
        refreshPages()
        let wanted = pageToOpen ?? pagesState.current
        pageToOpen = nil
        let stored = pages.first { $0.name != nil && $0.name == wanted }
        openStore(for: stored ?? .first)
    }

    /// Turns Home to the page with this name, reading the folder first: an
    /// app's page may have been made a moment ago. Before any board is open
    /// the page is remembered and opened with it.
    func show(pageNamed name: String) {
        guard configDirectory != nil else {
            pageToOpen = name
            return
        }
        refreshPages()
        show(HomePage(name: name))
    }

    /// The first page gets the default board; any other starts empty.
    private func openStore(for page: HomePage) {
        guard let configDirectory else { return }
        if let kept = open[page] {
            current = page
            store = kept.store
            kept.store.load()
            watchIfNeeded(page)
            return
        }
        let first = page.isFirst
        let store = BoardStore(
            fileURL: HomePages.url(configDirectory: configDirectory, page: page),
            makeDefault: { [weak self] in
                guard first else { return Board(surface: DefaultBoard.surface, widgets: []) }
                guard let self else { return DefaultBoard.make(harnesses: []) }
                return self.defaultBoard(self.canvasWidth)
            })
        open[page] = OpenPage(store: store)
        openPages.append(page)
        current = page
        self.store = store
        store.load()
        watchIfNeeded(page)
    }

    /// The disk is the list of pages; the stored order only sorts it.
    func refreshPages() {
        guard let configDirectory else { return }
        let folder = HomePages.folder(configDirectory: configDirectory)
        let next = HomePages.pages(disk: HomePages.names(inFolder: folder), stored: pagesState.order)
        if next != pages { pages = next }
        if pagesWatcher == nil, FileManager.default.fileExists(atPath: folder.path) {
            pagesWatcher = BoardFileWatcher(fileURL: folder.appendingPathComponent(".pages")) { [weak self] in
                self?.pagesChangedOnDisk()
            }
        }
    }

    private func pagesChangedOnDisk() {
        refreshPages()
        leaveAMissingPage()
    }

    /// The current page's file is gone: nothing is flushed, or the pending
    /// write would bring the file back.
    @discardableResult
    private func leaveAMissingPage() -> Bool {
        for page in openPages where !pages.contains(page) && page != current { close(page) }
        guard !pages.contains(current) else { return false }
        let gone = current
        defer { close(gone) }
        pageDirection = -1
        openStore(for: .first)
        pagesState.current = nil
        savePagesState()
        return true
    }

    /// A change still waiting is written to the page being left first.
    func show(_ page: HomePage) {
        guard page != current, pages.contains(page) else { return }
        let from = pages.firstIndex(of: current) ?? 0
        let to = pages.firstIndex(of: page) ?? 0
        pageDirection = to >= from ? 1 : -1
        store?.flush()
        openStore(for: page)
        pagesState.current = page.name
        savePagesState()
    }

    func step(_ offset: Int) {
        if let next = HomePages.step(offset, from: current, in: pages) { show(next) }
    }

    func canStep(_ offset: Int) -> Bool {
        HomePages.step(offset, from: current, in: pages) != nil
    }

    private var pageNames: [String] { pages.compactMap(\.name) }
    private var orderKeys: [String] { pages.map(\.orderKey) }

    @discardableResult
    func addPage(named typed: String) -> Bool {
        guard let configDirectory else { return false }
        do {
            let name = try HomePages.name(from: typed, taken: pageNames).get()
            guard FileManager.default.fileExists(atPath: configDirectory) else { throw HomeBoardError.noConfigurationFolder }
            let url = HomePages.url(configDirectory: configDirectory, page: HomePage(name: name))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let empty = Board(surface: DefaultBoard.surface, widgets: [])
            try Data(empty.encodeFile().utf8).write(to: url, options: .atomic)
            pagesState.order = orderKeys + [name]
            refreshPages()
            show(HomePage(name: name))
            return true
        } catch {
            pagesError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func renamePage(_ page: HomePage, to typed: String) -> Bool {
        guard let configDirectory, let old = page.name else { return false }
        do {
            let name = try HomePages.name(from: typed, taken: pageNames.filter { $0 != old }).get()
            guard name != old else { return true }
            if page == current { store?.flush() }
            let wasCurrent = page == current
            close(page)
            try FileManager.default.moveItem(
                at: HomePages.url(configDirectory: configDirectory, page: page),
                to: HomePages.url(configDirectory: configDirectory, page: HomePage(name: name)))
            pagesState.order = orderKeys.map { $0 == old ? name : $0 }
            refreshPages()
            if wasCurrent {
                openStore(for: HomePage(name: name))
                pagesState.current = name
            }
            savePagesState()
            return true
        } catch {
            pagesError = error.localizedDescription
            return false
        }
    }

    /// The file goes to the Trash, so a deleted Home can be put back.
    @discardableResult
    func deletePage(_ page: HomePage, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Bool {
        guard let configDirectory, !page.isFirst else { return false }
        do {
            if page == current { show(HomePages.step(-1, from: page, in: pages) ?? .first) }
            close(page)
            try trash(HomePages.url(configDirectory: configDirectory, page: page))
            pagesState.order = orderKeys.filter { $0 != page.orderKey }
            refreshPages()
            savePagesState()
            return true
        } catch {
            pagesError = error.localizedDescription
            return false
        }
    }

    func movePage(_ page: HomePage, by offset: Int) {
        movePage(page, places: offset)
    }

    /// Moves a page several places at once, stopping at either end. Any
    /// page moves, `boards/home.yml` included.
    func movePage(_ page: HomePage, places: Int) {
        var keys = orderKeys
        guard places != 0, let index = keys.firstIndex(of: page.orderKey) else { return }
        let target = min(max(index + places, 0), keys.count - 1)
        guard target != index else { return }
        keys.insert(keys.remove(at: index), at: target)
        pagesState.order = keys
        refreshPages()
        savePagesState()
    }

    func canMovePage(_ page: HomePage, by offset: Int) -> Bool {
        guard let index = orderKeys.firstIndex(of: page.orderKey) else { return false }
        return orderKeys.indices.contains(index + offset)
    }

    private func savePagesState() {
        do {
            try pagesFile.save(pagesState)
        } catch {
            Self.log.error("saving the Home pages failed: \(error.localizedDescription)")
        }
    }

    /// After the packages change: the catalog may have new widgets, and the
    /// board file may have been rewritten.
    func reload() {
        guard started else { return }
        catalog.reloadSoon()
        reloadBoard()
    }

    private func reloadBoard() {
        guard store != nil else { return openFromConfiguration() }
        refreshPages()
        guard !leaveAMissingPage() else { return }
        for page in openPages {
            open[page]?.store.load()
            watchIfNeeded(page)
        }
    }

    /// The watcher holds the folder it opened, so once that folder is
    /// deleted it hears nothing more, even after a new one appears.
    private func watchIfNeeded(_ page: HomePage) {
        guard let kept = open[page] else { return }
        let folder = Self.fileNumber(kept.store.fileURL.deletingLastPathComponent())
        guard kept.watcher == nil || folder != kept.watchedFolder else { return }
        kept.watchedFolder = folder
        kept.watcher = folder == nil
            ? nil : BoardFileWatcher(fileURL: kept.store.fileURL) { [weak self] in self?.reloadBoard() }
    }

    private static func fileNumber(_ url: URL) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    private func observeConfiguration() {
        configObserver = NotificationCenter.default.addObserver(
            forName: ConfigDirectoryWatcher.changed, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Home moves between windows, and the window it leaves may unmount its
    /// canvas after the other one mounted: the polls follow the count.
    func canvasAppeared(providers: AppWidgetProviders) {
        runtime.providers = providers
        guard mounts.enter() else { return }
        runtime.start()
        if let injectedSources { injectedSources.start() }
        for kept in open.values { kept.sources?.start() }
    }

    func canvasDisappeared() {
        guard mounts.leave() else { return }
        runtime.stop()
        injectedSources?.stop()
        for kept in open.values { kept.sources?.stop() }
    }

    func resolution(of widget: BoardWidget) -> WidgetResolution? {
        HomeCatalog.resolve(widget, catalog: catalog.catalog)
    }

    func applyPlaces(canvasWidth: Int, enabledHarnesses: Set<String>) {
        self.canvasWidth = canvasWidth
        guard current.isFirst, let store, store.canEdit, let board = store.board, let catalog = catalog.catalog else { return }
        let firstHarness = enabledHarnesses.sorted().first
        let shown: Set<String> = Set(board.widgets.compactMap { (widget: BoardWidget) -> String? in
            guard case let .ready(resolved)? = resolution(of: widget), resolved.provider == "app/harness-usage" else { return nil }
            let harness = resolved.arguments["harness"] ?? ""
            return harness.isEmpty ? firstHarness : harness
        })
        let result = WidgetPlacer.place(
            on: board, catalog: catalog, placements: placements, canvasWidth: canvasWidth,
            options: ["harnesses": enabledHarnesses.sorted()],
            isShown: { widget in WidgetPlacer.harness(of: widget).map(shown.contains) ?? false },
            isEligible: { widget in WidgetPlacer.harness(of: widget).map(enabledHarnesses.contains) ?? true })
        if result.boardChanged { store.update { $0 = result.board } }
        if result.placementsChanged { savePlacements(result.placements) }
    }

    func move(_ id: String, to frame: BoardFrame) {
        edit(id) { $0.frame = frame }
    }

    func placeX(_ xs: [String: Int]) {
        guard !xs.isEmpty else { return }
        store?.update { board in
            for index in board.widgets.indices {
                if let x = xs[board.widgets[index].id] { board.widgets[index].frame.x = x }
            }
        }
    }

    func resize(_ id: String, to frame: BoardFrame, auto: Bool, sizes: [String]) {
        edit(id) {
            if auto {
                $0.frame = BoardFrame(x: frame.x, y: frame.y, w: frame.w, h: 0)
                $0.size = BoardWidget.autoSize
            } else {
                $0.frame = frame
                $0.size = CanvasLayout.sizeName(CanvasSize(w: frame.w, h: frame.h), sizes: sizes)
            }
        }
    }

    func setPreset(_ id: String, preset: String) {
        if preset == BoardWidget.autoSize {
            edit(id) {
                $0.frame.h = 0
                $0.size = BoardWidget.autoSize
            }
            return
        }
        guard let size = CanvasLayout.presetSize(preset) else { return }
        edit(id) {
            $0.frame.w = size.w
            $0.frame.h = size.h
            $0.size = preset
        }
    }

    func resetSize(_ id: String) {
        guard case let .ready(resolved)? = store?.board?.widgets.first(where: { $0.id == id }).flatMap(resolution(of:))
        else { return }
        let sizes = resolved.widget.sizes
        let defaultSize = resolved.widget.defaultSize.isEmpty ? sizes.first ?? "medium" : resolved.widget.defaultSize
        edit(id) { $0 = CanvasLayout.reset($0, defaultSize: defaultSize, grows: resolved.grows) }
    }

    func setMinimized(_ id: String, _ minimized: Bool) {
        edit(id) { $0.minimized = minimized }
    }

    func bringToFront(_ id: String) {
        guard let board = store?.board, let widget = board.widgets.first(where: { $0.id == id }),
              board.widgets.contains(where: { $0.id != id && $0.z >= widget.z })
        else { return }
        let top = board.topZ
        edit(id) { $0.z = top + 1 }
    }

    func remove(_ id: String) {
        store?.update { $0.widgets.removeAll { $0.id == id } }
    }

    var addBlockedReason: String? {
        HomeBoardCopy.addBlocked(isOpen: store != nil, canEdit: store?.canEdit ?? false)
    }

    @discardableResult
    func add(_ widget: CatalogWidget, canvasWidth: Int) -> Bool {
        guard let store, store.canEdit, let board = store.board else { return false }
        let instance = WidgetPlacer.newInstance(of: widget, on: board, canvasWidth: canvasWidth, catalog: catalog.catalog)
        store.update { $0.widgets.append(instance) }
        if current.isFirst {
            var next = placements
            next.insert(widget.name, on: board.surface)
            savePlacements(next)
        }
        return true
    }

    func dismissPlacementsError() {
        placementsError = nil
    }

    func resetHome() throws {
        guard let store else { throw HomeBoardError.noConfiguration }
        guard try store.reset() else { throw HomeBoardError.noConfigurationFolder }
        guard current.isFirst else { return }
        var next = placements
        next.reset(store.surface)
        placements = next
        logSetAside(try placementsFile.save(next, surface: store.surface))
        placementsError = nil
    }

    private func logSetAside(_ broken: URL?) {
        guard let broken else { return }
        Self.log.error("widget placements file did not decode; moved it to \(broken.path)")
    }

    func syncCatalogWaits() {
        let waits = store?.board?.widgets.contains { resolution(of: $0)?.waitsForCatalog == true } ?? false
        catalog.setWaitsForCatalog(waits, board: DefaultBoard.surface)
    }

    func runtimeJobs(isOnScreen: (BoardWidget) -> Bool = { _ in true }) -> [WidgetJob] {
        guard let board = store?.board else { return [] }
        return board.widgets.compactMap { widget in
            guard case let .ready(resolved)? = resolution(of: widget), resolved.source == nil else { return nil }
            return AppWidgetJobs.job(for: widget, resolved: resolved, isOnScreen: isOnScreen(widget))
        }
    }

    func sourceEntries(isOnScreen: (BoardWidget) -> Bool) -> [SourceWidgetEntry] {
        guard let board = store?.board else { return [] }
        return Self.sourceEntries(board: board, resolve: resolution(of:), isOnScreen: isOnScreen)
    }

    static func sourceEntries(
        board: Board, resolve: (BoardWidget) -> WidgetResolution?, isOnScreen: (BoardWidget) -> Bool
    ) -> [SourceWidgetEntry] {
        board.widgets.compactMap { widget in
            guard case let .ready(resolved)? = resolve(widget), let source = resolved.source else { return nil }
            return SourceWidgetEntry(id: widget.id, source: source, isVisible: isOnScreen(widget) && !widget.minimized)
        }
    }

    private func edit(_ id: String, _ change: (inout BoardWidget) -> Void) {
        store?.update { board in
            guard let index = board.widgets.firstIndex(where: { $0.id == id }) else { return }
            change(&board.widgets[index])
        }
    }

    private func savePlacements(_ next: WidgetPlacements) {
        placements = next
        do {
            logSetAside(try placementsFile.save(next, surface: DefaultBoard.surface))
            placementsError = nil
        } catch {
            Self.log.error("saving widget placements failed: \(error.localizedDescription)")
            placementsError = error.localizedDescription
        }
    }
}

extension HomeBoardController: WidgetEditTarget {
    var editSurface: String { DefaultBoard.surface }
    var editFileName: String { current.fileName }
    var canEdit: Bool { store?.canEdit ?? false }
    var editCatalog: WidgetCatalog? { catalog.catalog }

    func editableEntry(_ id: String) -> EditableEntry? {
        store?.board?.widgets.first { $0.id == id }.map(EditableEntry.init)
    }

    func problem(with edit: EntryEdit, for id: String) -> String? {
        guard let catalog = catalog.catalog, let old = store?.board?.widgets.first(where: { $0.id == id }) else { return nil }
        var widget = old
        guard edit.apply(to: &widget) else { return nil }
        let reason = { (widget: BoardWidget) -> String? in
            if case let .refused(_, reason) = WidgetResolution.resolve(widget, in: catalog) { return reason }
            return nil
        }
        let after = edit.undeclaredInput(for: widget, in: catalog) ?? reason(widget)
        return after == reason(old) ? nil : after
    }

    @discardableResult
    func apply(_ edit: EntryEdit, to id: String) -> Bool {
        guard problem(with: edit, for: id) == nil else { return false }
        guard let store, store.canEdit, let board = store.board,
              let index = board.widgets.firstIndex(where: { $0.id == id })
        else { return false }
        var widget = board.widgets[index]
        guard edit.apply(to: &widget) else { return false }
        store.update { $0.widgets[index] = widget }
        return true
    }

    func addInline(_ inline: InlineWidget, title: String, preset: String) -> String? {
        guard let store, store.canEdit, let board = store.board else { return nil }
        let id = board.uniqueID(base: title)
        let widget = InlineEntryPlacement.canvasWidget(
            id: id, inline: inline, preset: preset, on: board, canvasWidth: canvasWidth, catalog: catalog.catalog)
        store.update { $0.widgets.append(widget) }
        return id
    }
}
