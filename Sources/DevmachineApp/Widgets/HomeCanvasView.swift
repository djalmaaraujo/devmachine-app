import SwiftUI
import AppKit
import DevmachineCore
import HarnessUsageKit

enum HomeCanvasMetrics {
    static let padding: CGFloat = 24
}

/// The whole catalog, not just its release: a local package edit can change
/// a widget's source within one release, and the old command must not keep running.
struct HomeJobsTrigger: Equatable {
    let board: Board?
    let catalog: WidgetCatalog?
    let visible: CGSize
    var isCurrent = true
}

struct HomeCanvasView: View {
    @ObservedObject var controller: HomeBoardController
    @ObservedObject private var catalog: WidgetCatalogStore
    @EnvironmentObject private var usage: HarnessUsageStore
    @EnvironmentObject private var stats: StatsStore
    @EnvironmentObject private var prStore: PRStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m
    @Environment(\.collapsedSidebarButtonFrame) private var sidebarButton
    @Environment(\.isDetachedWindow) private var detachedWindow
    @State private var showsGallery = false
    @State private var addButtonInWindow: CGRect?
    @State private var canvasSize: CGSize = .zero
    @State private var inWindow: CGRect = .zero
    @State private var clockRect: CGRect?
    @State private var editing: WidgetEditRequest?
    @State private var newWidget = NewWidgetHandoff()
    @State private var widgetDragging = false
    @State private var swipeSpoiled = false

    init(controller: HomeBoardController) {
        self.controller = controller
        _catalog = ObservedObject(wrappedValue: controller.catalog)
    }

    var body: some View {
        let windowSpace = ContentView.windowSpace
        return GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: max(0, proxy.size.height - topInset))
            ZStack(alignment: .topLeading) {
                ForEach(controller.openPages) { page in
                    if let store = controller.store(for: page) {
                        let isCurrent = page == controller.current
                        BoardCanvasLayer(
                            controller: controller, store: store, sources: controller.sources(for: page),
                            isCurrent: isCurrent, catalog: catalog, canvasSize: size,
                            referenceWidth: referenceWidth(size.width), clockRect: $clockRect, editing: $editing,
                            dragging: $widgetDragging)
                            .environment(\.homePageIsCurrent, isCurrent)
                            .offset(x: pageOffset(page, width: proxy.size.width), y: topInset)
                            .allowsHitTesting(isCurrent)
                            .accessibilityHidden(!isCurrent)
                            .transition(.move(edge: controller.pageDirection > 0 ? .trailing : .leading))
                    }
                }
                catalogNotice
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .onChange(of: proxy.size, initial: true) { _, next in
                canvasSize = next
                startOnceSized(next)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(windowSpace)) } action: {
                inWindow = $0
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ScrollSwipeReader(onSwipe: turnPage))
        .background(WallpaperBackground(mapPlacement: mapPlacement))
        .clipped()
        .simultaneousGesture(pageSwipe)
        .overlay(alignment: .topTrailing) { addButton }
        .overlay(alignment: .bottomLeading) { HubOfferCard() }
        .overlay(alignment: .bottom) {
            HomePageDots(controller: controller)
                .padding(.bottom, m.space.md)
        }
        .sheet(item: $editing) { request in
            WidgetEditorSheet(request: request, target: controller, onDone: { editing = nil })
        }
        .onChange(of: showsGallery) { _, open in if open { catalog.reloadSoon() } }
        .onChange(of: model.pendingWidgetGallery, initial: true) { _, pending in
            guard pending else { return }
            model.pendingWidgetGallery = false
            showsGallery = true
        }
        .onAppear {
            stats.start()
            controller.canvasAppeared(providers: AppWidgetProviders(usage: usage, stats: stats, prs: prStore))
        }
        .onDisappear { controller.canvasDisappeared() }
    }

    /// A sideways drag turns the page, unless it moved or resized a widget.
    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 40)
            .onChanged { _ in if widgetDragging { swipeSpoiled = true } }
            .onEnded { value in
                defer { swipeSpoiled = false }
                guard !swipeSpoiled, !widgetDragging,
                      let step = HomeSwipe.step(dx: value.translation.width, dy: value.translation.height)
                else { return }
                turnPage(step)
            }
    }

    /// Every open page stays drawn, each a canvas width from the next, so
    /// turning the page slides to one that is already there.
    private func pageOffset(_ page: HomePage, width: CGFloat) -> CGFloat {
        let index = { (page: HomePage) in controller.pages.firstIndex(of: page) ?? 0 }
        return (CGFloat(index(page) - index(controller.current)) + CGFloat(controller.pageSlide)) * width
    }

    private func turnPage(_ step: Int) {
        guard controller.canStep(step) else { return }
        withAnimation(HomePageDots.animation) { controller.step(step) }
    }

    /// A missing `home.yml` is written when the board opens, so the board
    /// opens only once the canvas has a width to lay the default out for.
    private func startOnceSized(_ size: CGSize) {
        guard size.width > 0 else { return }
        controller.canvasWidth = Int(referenceWidth(size.width))
        controller.start()
    }

    private var addButton: some View {
        let windowSpace = ContentView.windowSpace
        return HStack(spacing: m.space.sm) {
            DetachButton(place: .home)
                .dmGlass(radius: DMRadius.pill)
            DMButton(icon: "plus", label: "Add a widget") { showsGallery = true }
                .dmGlass(radius: DMRadius.pill)
                .demoClickTarget("home:add")
        }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(windowSpace)) } action: {
                addButtonInWindow = $0
            }
            .padding(.top, m.space.md)
            .padding(.trailing, m.pt(HomeCanvasMetrics.padding))
            .popover(isPresented: $showsGallery, arrowEdge: .bottom) {
                WidgetGalleryPopover(
                    controller: controller, catalog: catalog,
                    canvasWidth: Int(referenceWidth(canvasSize.width)),
                    onAdded: { showsGallery = false },
                    onNewWidget: NewWidgetHandoff.chooser($newWidget, closing: $showsGallery),
                    onNewDrawing: NewWidgetHandoff.drawnChooser($newWidget, closing: $showsGallery))
                .opensNewWidget($newWidget, into: $editing)
            }
    }

    /// The stored frames are places on the canvas as wide as it is with the
    /// sidebar open, so hiding the sidebar spreads the widgets out instead of
    /// leaving them where they were.
    private func referenceWidth(_ visible: CGFloat) -> Double {
        let scale = m.pt(1)
        let board = Double(visible / scale)
        guard model.sidebarCollapsed, !detachedWindow else { return board }
        return board - Double(m.pt(model.sidebarWidth) / scale) - Double(ResizeHandle.width / scale)
    }

    /// Moves the canvas down so neither floating button (the one that
    /// reopens the sidebar, and "+") covers a widget; the stored frames
    /// stay as they are, and every free spot lands below them.
    private var topInset: CGFloat {
        let local = { (rect: CGRect?) in rect?.offsetBy(dx: -inWindow.minX, dy: -inWindow.minY) }
        return [sidebarButton, addButtonInWindow].map {
            FloatingButtonClearance.topInset(button: local($0), contentMinX: 0, contentMinY: 0, gap: m.space.md)
        }.max() ?? 0
    }

    @ViewBuilder
    private var catalogNotice: some View {
        switch HomeCatalogNotice.of(
            catalog: catalog.catalog, state: catalog.state, configurationUnknown: controller.configurationUnknown) {
        case .none:
            EmptyView()
        case .loading:
            DMStatusView(kind: .loading(HomeCatalogNotice.loadingText), fillsHeight: false)
                .frame(width: m.card.sheet)
                .dmGlass(radius: DMRadius.card)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .failed(message):
            DMErrorStateView(
                state: DMErrorState(title: "Could not fetch packages", message: message),
                retry: { catalog.reloadSoon() })
                .frame(width: m.card.sheet)
                .padding(m.space.lg)
                .dmGlass(radius: DMRadius.card)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .needsSetup(cause, details):
            DMErrorStateView(
                state: HomeCatalogNotice.setupErrorState(cause: cause, details: details),
                retry: { model.openOnboarding() }, retryTitle: HomeCatalogNotice.finishSetupTitle,
                retrySystemImage: "play.fill", retryVariant: .primary)
                .frame(width: m.card.sheet)
                .padding(m.space.lg)
                .dmGlass(radius: DMRadius.card)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func mapPlacement(_ size: NetworkMapSize) -> NetworkMapPlacement {
        guard canvasSize.width > 0 else { return .none }
        let padding = m.pt(HomeCanvasMetrics.padding)
        let clock = clockRect?.offsetBy(dx: 0, dy: topInset)
        switch size {
        case .large:
            return .filling(
                HomeMapArea.large(size: canvasSize, padding: padding, gap: padding, pillMinY: nil), keepClear: clock)
        case .compact:
            return .area(
                CGRect(origin: .zero, size: canvasSize).insetBy(dx: padding, dy: padding),
                centreX: clock.map { Double($0.midX) })
        }
    }
}

/// What Home says about its catalog while it has none: it is being
/// fetched (never a blank Home), or it could not be, with Retry. A Mac
/// without the CLI, or a CLI that names no configuration, gets "Finish
/// setup" instead of the raw error.
enum HomeCatalogNotice: Equatable {
    case none
    case loading
    case failed(String)
    case needsSetup(cause: String, details: String)

    static let loadingText = "Fetching the packages release…"
    static let setupTitle = "Devmachine is not set up on this Mac"
    static let missingCLICause = "The devmachine command line tool is missing."
    static let noConfigurationCause = "The devmachine command line tool has no configuration yet."
    static let finishSetupTitle = "Finish setup"

    static func of(
        catalog: WidgetCatalog?, state: WidgetCatalogStore.State, configurationUnknown: Bool = false
    ) -> HomeCatalogNotice {
        if case let .cliMissing(details) = state, catalog == nil || configurationUnknown {
            return .needsSetup(cause: missingCLICause, details: details)
        }
        if catalog == nil, state == .loading { return .loading }
        if configurationUnknown {
            return .needsSetup(
                cause: noConfigurationCause, details: HomeBoardError.noConfiguration.localizedDescription)
        }
        guard catalog == nil, case let .failed(message) = state else { return .none }
        return .failed(message)
    }

    static func setupErrorState(cause: String, details: String) -> DMErrorState {
        DMErrorState(systemImage: "wrench.and.screwdriver", title: setupTitle, cause: cause, details: details)
    }
}

/// The gallery redraws when the board's state changes, so Add is
/// disabled (with the reason) while the board cannot be edited.
struct WidgetGalleryPopover: View {
    @ObservedObject var controller: HomeBoardController
    @ObservedObject var catalog: WidgetCatalogStore
    let canvasWidth: Int
    let onAdded: () -> Void
    let onNewWidget: (InlineWidgetTemplate) -> Void
    var onNewDrawing: ((InlineWidgetTemplate, String) -> Void)?

    var body: some View {
        if let store = controller.store {
            BoardStoreReader(store: store) { gallery }
        } else {
            gallery
        }
    }

    private var gallery: some View {
        WidgetGalleryView(
            surface: DefaultBoard.surface,
            catalog: catalog.catalog,
            entries: HomeCatalog.galleryEntries(catalog.catalog),
            failure: catalog.failureMessage,
            blockedReason: { _ in controller.addBlockedReason },
            onAdd: { widget in if controller.add(widget, canvasWidth: canvasWidth) { onAdded() } },
            onRetry: { catalog.reloadSoon() },
            templates: WidgetGalleryNewWidgets.homeTemplates,
            canMakeWidgets: controller.canEdit,
            onNewWidget: onNewWidget,
            onNewDrawing: onNewDrawing)
    }
}

private struct BoardStoreReader<Content: View>: View {
    @ObservedObject var store: BoardStore
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}

private struct BoardCanvasLayer: View {
    @ObservedObject var controller: HomeBoardController
    @ObservedObject var store: BoardStore
    let sources: WidgetSourceController
    let isCurrent: Bool
    @ObservedObject var catalog: WidgetCatalogStore
    let canvasSize: CGSize
    let referenceWidth: Double
    @Binding var clockRect: CGRect?
    @Binding var editing: WidgetEditRequest?
    @Binding var dragging: Bool
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var usage: HarnessUsageStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.harnessSettingsFacade) private var facade
    @Environment(\.dmMetrics) private var m
    @State private var drag: CanvasDrag?
    @State private var pillSizes: [String: CGSize] = [:]
    @State private var contentHeights: [String: Int] = [:]
    @State private var choosing: WidgetChoiceRequest?

    /// Before a pill has been drawn and measured, in points at 100%.
    private static let pillFallback = CGSize(width: 120, height: 28)

    struct CanvasDrag: Equatable {
        let id: String
        let start: BoardFrame
        var frame: BoardFrame
        var guides: [CanvasGuide]
        var auto = false
    }

    private struct PlacesTrigger: Equatable {
        let release: String?
        let status: BoardStore.Status
        let harnesses: [String]
    }

    private var scale: Double { Double(m.pt(1)) }
    private var boardVisible: CGSize {
        CGSize(width: canvasSize.width / scale, height: canvasSize.height / scale)
    }
    private var enabledHarnesses: [String] {
        (settingsStore.settings ?? .empty).enabledHarnesses.map(\.rawValue).sorted()
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let board = store.board {
                let frames = layoutFrames(board)
                ForEach(board.widgets) { widget in
                    widgetView(widget, board: board, frame: frames[widget.id])
                        .zIndex(CanvasLayout.stackLevel(of: widget, in: board, lifting: drag?.id))
                }
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .overlay {
            CanvasResizeLayer(
                cards: resizeCards,
                onChanged: { id, translation, edges in
                    guard let board = store.board, let widget = board.widgets.first(where: { $0.id == id }) else { return }
                    resizeChanged(
                        widget, translation: translation, edges: edges, board: board,
                        resolution: controller.resolution(of: widget))
                },
                onEnded: { id in
                    guard let widget = store.board?.widgets.first(where: { $0.id == id }) else { return }
                    resizeEnded(widget, resolution: controller.resolution(of: widget))
                },
                onReset: { controller.resetSize($0) })
                .allowsHitTesting(false)
        }
        .sheet(item: $choosing) { request in
            WidgetChoiceSheet(request: request, target: controller, onDone: { choosing = nil })
        }
        .overlay(alignment: .topLeading) { guides }
        .overlay(alignment: .top) { problemBanner }
        .onChange(
            of: PlacesTrigger(release: catalog.catalog?.packagesRelease, status: store.status, harnesses: enabledHarnesses),
            initial: true
        ) { _, _ in
            controller.applyPlaces(canvasWidth: Int(referenceWidth), enabledHarnesses: Set(enabledHarnesses))
        }
        .onChange(
            of: HomeJobsTrigger(
                board: store.board, catalog: catalog.catalog, visible: boardVisible, isCurrent: isCurrent),
            initial: true
        ) { _, _ in
            if let board = store.board {
                sources.update(HomeBoardController.sourceEntries(
                    board: board, resolve: controller.resolution(of:), isOnScreen: isOnScreen))
            }
            guard isCurrent else { return }
            controller.runtime.setJobs(controller.runtimeJobs(isOnScreen: isOnScreen))
            controller.syncCatalogWaits()
        }
        .onChange(of: clockDisplayRect, initial: true) { _, rect in if isCurrent { clockRect = rect } }
        .onChange(of: isCurrent) { _, shown in if shown { clockRect = clockDisplayRect } }
        .onChange(of: store.board) { _, _ in drag = nil }
        .onChange(of: drag != nil) { _, held in dragging = held }
        .onDisappear {
            drag = nil
            dragging = false
        }
    }

    /// Clamping pulls every widget back inside the canvas, so while the
    /// canvas has a size every widget is on screen; minimized ones are
    /// paused by their job instead.
    private func isOnScreen(_ widget: BoardWidget) -> Bool {
        isCurrent && boardVisible.width > 0 && boardVisible.height > 0
    }

    /// The widgets a resize can hold, where they are drawn: none while the
    /// page is off screen or cannot be edited, and never a minimized one.
    private var resizeCards: [CanvasResizeCard] {
        guard isCurrent, store.canEdit, let board = store.board else { return [] }
        let frames = layoutFrames(board)
        return board.widgets.filter { !$0.minimized }.map { widget in
            let frame = frames[widget.id]
                ?? displayFrame(widget, resolution: controller.resolution(of: widget), x: Double(widget.frame.x))
            return CanvasResizeCard(
                id: widget.id, rect: CanvasLayout.toDisplay(frame.rect, scale: scale),
                z: widget.id == drag?.id ? board.topZ + 1 : widget.z)
        }
    }

    private func widgetView(_ widget: BoardWidget, board: Board, frame: BoardFrame?) -> some View {
        let resolution = controller.resolution(of: widget)
        let display = CanvasLayout.toDisplay(
            (frame ?? displayFrame(widget, resolution: resolution, x: Double(widget.frame.x))).rect, scale: scale)
        return WidgetChromeView(
            widget: widget, resolution: resolution, release: catalog.catalog?.packagesRelease ?? "",
            title: title(widget, resolution), size: display.size, editable: store.canEdit,
            onMoveChanged: { moveChanged(widget, translation: $0, board: board) },
            onMoveEnded: { moveEnded(widget) },
            onFront: { controller.bringToFront(widget.id) },
            onPreset: { controller.setPreset(widget.id, preset: $0) },
            onReset: { controller.resetSize(widget.id) },
            onMinimize: { controller.setMinimized(widget.id, $0) },
            onRefresh: { refresh(widget, resolution) },
            onRemove: { controller.remove(widget.id) },
            onPillSize: { pillSizes[widget.id] = $0 },
            sources: sources,
            onOpenSession: openSession,
            onLaunch: { model.openLauncher($0) },
            choices: controller.choices(for: widget.id),
            onChoose: { choice in
                choosing = WidgetChoiceRequest(entryID: widget.id, input: choice, title: title(widget, resolution))
            },
            onEdit: controller.offersEdit(widget.id) ? { editing = .edit(widget.id) } : nil,
            onContentHeight: { contentHeightChanged(widget.id, $0) })
        .demoClickTarget("widget:\(widget.id)")
        .offset(x: display.minX, y: display.minY)
    }

    private func grows(_ resolution: WidgetResolution?) -> Bool {
        guard case let .ready(resolved)? = resolution else { return false }
        return resolved.grows
    }

    private func contentHeightChanged(_ id: String, _ points: CGFloat) {
        let height = Int((Double(points) / scale).rounded(.up))
        if contentHeights[id] != height { contentHeights[id] = height }
    }

    private func minimum(_ resolution: WidgetResolution?) -> CanvasSize {
        guard case let .ready(resolved)? = resolution else { return CanvasBounds.minimum(declared: nil, grows: false) }
        return CanvasBounds.minimum(declared: resolved.minimum, grows: resolved.grows)
    }

    private func sizes(_ resolution: WidgetResolution?) -> [String] {
        guard case let .ready(resolved)? = resolution else { return [] }
        return resolved.widget.sizes
    }

    /// Where a widget is drawn, in board points: at `x`, grown to its minimum,
    /// or the pill's measured size when minimized, then pulled inside the canvas.
    /// Drags, guides and resizes start from this, never from the stored size.
    private func displayFrame(_ widget: BoardWidget, resolution: WidgetResolution?, x: Double) -> BoardFrame {
        let size = drawnSize(widget, resolution: resolution)
        let rect = CanvasLayout.clamped(
            BoardFrame(x: Int(x.rounded()), y: widget.frame.y, w: size.w, h: size.h), in: boardVisible)
        return BoardFrame(x: Int(rect.minX.rounded()), y: Int(rect.minY.rounded()), w: size.w, h: size.h)
    }

    private func drawnSize(_ widget: BoardWidget, resolution: WidgetResolution?) -> CanvasSize {
        if widget.minimized {
            let pill = pillSizes[widget.id].map { CanvasLayout.toBoard($0, scale: scale) } ?? Self.pillFallback
            return CanvasSize(w: Int(pill.width.rounded(.up)), h: Int(pill.height.rounded(.up)))
        }
        let least = minimum(resolution)
        return CanvasSize(
            w: max(widget.frame.w, least.w), h: max(drawnHeight(widget, resolution: resolution, least: least), least.h))
    }

    /// Each widget's x on the canvas as wide as it is now, from its stored
    /// place on the canvas `referenceWidth` wide.
    private func shownXs(_ board: Board) -> [String: Double] {
        CanvasLayout.aligned(storedRects(board), from: referenceWidth, to: boardVisible.width)
    }

    private func storedRects(_ board: Board) -> [String: CGRect] {
        Dictionary(uniqueKeysWithValues: board.widgets.map { widget in
            let size = drawnSize(widget, resolution: controller.resolution(of: widget))
            return (widget.id, BoardFrame(x: widget.frame.x, y: widget.frame.y, w: size.w, h: size.h).rect)
        })
    }

    /// The x to store for each widget once `id` is dropped at `frame`. The
    /// groups are taken where `shownXs` puts the widgets (before clamping and
    /// push-down), so aligning back is exact; a widget dropped beside a group
    /// joins it, and the whole group is stored again to keep it where it is drawn.
    private func storedXs(dropping id: String, at frame: BoardFrame, board: Board) -> [String: Int] {
        var rects = storedRects(board)
        for (other, x) in shownXs(board) { rects[other]?.origin.x = x }
        rects[id] = frame.rect
        let back = CanvasLayout.aligned(rects, from: boardVisible.width, to: referenceWidth)
        let stored = Dictionary(uniqueKeysWithValues: board.widgets.map { ($0.id, $0.frame.x) })
        var xs: [String: Int] = [:]
        for (other, x) in back {
            let next = max(0, Int(x.rounded()))
            if other == id || next != stored[other] { xs[other] = next }
        }
        return xs
    }

    private func drawnHeight(_ widget: BoardWidget, resolution: WidgetResolution?, least: CanvasSize) -> Int {
        if grows(resolution) {
            return CanvasLayout.drawnHeight(of: widget, content: contentHeights[widget.id], grows: true)
        }
        return widget.isAuto ? StackLayout.placeholderHeight() : max(widget.frame.h, least.h)
    }

    private func layoutFrames(_ board: Board) -> [String: BoardFrame] {
        var frames: [String: BoardFrame] = [:]
        let xs = shownXs(board)
        for widget in board.widgets {
            if let drag, drag.id == widget.id {
                frames[widget.id] = drag.frame
            } else {
                frames[widget.id] = displayFrame(
                    widget, resolution: controller.resolution(of: widget), x: xs[widget.id] ?? Double(widget.frame.x))
            }
        }
        return CanvasBounds.settled(frames, order: board.widgets.map(\.id), in: boardVisible, holding: drag?.id)
    }

    private func dragStart(_ widget: BoardWidget, board: Board) -> BoardFrame {
        if let drag, drag.id == widget.id { return drag.start }
        return layoutFrames(board)[widget.id]
            ?? displayFrame(widget, resolution: controller.resolution(of: widget), x: Double(widget.frame.x))
    }

    private func moveChanged(_ widget: BoardWidget, translation: CGSize, board: Board) {
        guard store.canEdit else { return }
        let start = dragStart(widget, board: board)
        let delta = CanvasLayout.toBoard(translation, scale: scale)
        let frames = layoutFrames(board)
        let others = CanvasLayout.snapTargets(board.widgets, moving: widget.id) {
            controller.resolution(of: $0) != nil
        }.compactMap { frames[$0.id] }
        let move = CanvasLayout.moved(
            start, to: CGPoint(x: Double(start.x) + delta.width, y: Double(start.y) + delta.height), among: others)
        drag = CanvasDrag(
            id: widget.id, start: start, frame: CanvasBounds.onCanvas(move.frame, in: boardVisible), guides: move.guides)
    }

    /// A move keeps the stored size; only the place and the stacking change.
    private func moveEnded(_ widget: BoardWidget) {
        guard let drag, drag.id == widget.id, let board = store.board else { return }
        var xs = storedXs(dropping: widget.id, at: drag.frame, board: board)
        let x = xs.removeValue(forKey: widget.id) ?? drag.frame.x
        self.drag = nil
        controller.move(widget.id, to: BoardFrame(x: x, y: drag.frame.y, w: widget.frame.w, h: widget.frame.h))
        controller.placeX(xs)
        controller.bringToFront(widget.id)
    }

    private func resizeChanged(
        _ widget: BoardWidget, translation: CGSize, edges: CanvasEdges, board: Board, resolution: WidgetResolution?
    ) {
        guard store.canEdit else { return }
        let start = dragStart(widget, board: board)
        let asked = CanvasLayout.dragged(start, by: CanvasLayout.toBoard(translation, scale: scale), edges: edges)
        let width = asked.width, height = asked.height
        if grows(resolution) {
            let content = contentHeights[widget.id] ?? start.h
            let result = CanvasLayout.resizedGrowing(
                start, width: width, height: height, content: content, minimum: minimum(resolution))
            let frame = CanvasBounds.fitted(
                CanvasLayout.anchored(result.frame, to: start, edges: edges),
                minimum: minimum(resolution), in: boardVisible, capsHeight: false)
            drag = CanvasDrag(id: widget.id, start: start, frame: frame, guides: [], auto: result.auto)
        } else {
            let frame = CanvasLayout.anchored(
                CanvasLayout.resized(start, width: width, height: height, minimum: minimum(resolution)), to: start, edges: edges)
            drag = CanvasDrag(
                id: widget.id, start: start, frame: CanvasBounds.fitted(frame, minimum: minimum(resolution), in: boardVisible),
                guides: [])
        }
    }

    private func resizeEnded(_ widget: BoardWidget, resolution: WidgetResolution?) {
        guard let drag, drag.id == widget.id, let board = store.board else { return }
        var xs = storedXs(dropping: widget.id, at: drag.frame, board: board)
        var frame = drag.frame
        frame.x = xs.removeValue(forKey: widget.id) ?? drag.frame.x
        self.drag = nil
        controller.resize(widget.id, to: frame, auto: drag.auto, sizes: sizes(resolution))
        controller.placeX(xs)
        controller.bringToFront(widget.id)
    }

    private func refresh(_ widget: BoardWidget, _ resolution: WidgetResolution?) {
        guard case let .ready(resolved)? = resolution else { return }
        if resolved.source != nil { return sources.runNow(widget.id) }
        controller.runtime.refreshNow(WidgetRefreshKey(provider: resolved.provider, args: resolved.arguments))
    }

    private func openSession(_ target: WidgetTarget, _ session: String) {
        guard let item = SessionOpening.item(
            target: target, session: session, workspaces: model.visibleWorkspaces, localSessions: model.localSessions)
        else { return }
        switch item {
        case let .session(alias, name): model.clickSession(SessionRef(alias: alias, name: name))
        case .localSession: model.clickLocalSession(item)
        }
    }

    private func title(_ widget: BoardWidget, _ resolution: WidgetResolution?) -> String {
        if let title = widget.titleOverride { return title }
        if let inline = widget.inline { return inline.title }
        if case let .ready(resolved)? = resolution, let title = AppMenubarWidgets.boardTitles[resolved.viewKind] { return title }
        if case let .ready(resolved)? = resolution, resolved.viewKind == "app.harness-usage",
           let descriptor = facade.descriptor(for: HarnessID(rawValue: UsageHarnessChoice.harness(resolved.arguments["harness"] ?? "", states: usage.states))) {
            return "\(descriptor.shortTitle) usage"
        }
        return WidgetTitle.make(type: widget.type, in: catalog.catalog)
    }

    private var clockDisplayRect: CGRect? {
        guard let board = store.board else { return nil }
        let clock = board.widgets.first { widget in
            guard !widget.minimized, case let .ready(resolved)? = controller.resolution(of: widget) else { return false }
            return resolved.viewKind == "app.clock"
        }
        let frames = layoutFrames(board)
        return clock.flatMap { frames[$0.id] }.map { CanvasLayout.toDisplay($0.rect, scale: scale) }
    }

    /// One stack pinned to the canvas's top-left corner: every guide is
    /// offset from that corner, and a stack left to centre its children
    /// draws them half a canvas away from the widget.
    @ViewBuilder
    private var guides: some View {
        if let drag {
            ZStack(alignment: .topLeading) { guideMarks(drag) }
                .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func guideMarks(_ drag: CanvasDrag) -> some View {
        Group {
            let held = CanvasLayout.toDisplay(drag.frame.rect, scale: scale)
            RoundedRectangle(cornerRadius: m.radius.card)
                .strokeBorder(Color.dmAccent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .background(RoundedRectangle(cornerRadius: m.radius.card).fill(Color.dmAccent.opacity(0.04)))
                .frame(width: canvasSize.width, height: canvasSize.height)
                .allowsHitTesting(false)
            RoundedRectangle(cornerRadius: m.radius.card)
                .strokeBorder(Color.dmAccent, lineWidth: 2)
                .frame(width: held.width, height: held.height)
                .offset(x: held.minX, y: held.minY)
                .allowsHitTesting(false)
            ForEach(Array(drag.guides.enumerated()), id: \.offset) { _, guide in
                switch guide.axis {
                case .vertical:
                    GuideLine(axis: guide.axis, kind: guide.kind)
                        .frame(width: 1, height: (guide.end - guide.start) * scale)
                        .offset(x: guide.position * scale, y: guide.start * scale)
                case .horizontal:
                    GuideLine(axis: guide.axis, kind: guide.kind)
                        .frame(width: (guide.end - guide.start) * scale, height: 1)
                        .offset(x: guide.start * scale, y: guide.position * scale)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var problemBanner: some View {
        VStack(spacing: m.space.sm) {
            boardProblem
            placementsWarning
        }
        .padding(.top, m.space.xl)
    }

    @ViewBuilder
    private var placementsWarning: some View {
        if let error = controller.placementsError {
            HStack(alignment: .top, spacing: m.space.sm) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                Text(verbatim: HomeBoardCopy.placementsSaveFailed(error))
                    .font(.dm(11))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: m.space.sm)
                DMIconButton(systemImage: "xmark", size: 9, hitSize: DMHitSize.compact) {
                    controller.dismissPlacementsError()
                }
                .accessibilityLabel("Dismiss")
            }
            .frame(width: m.card.sheet, alignment: .leading)
            .padding(.horizontal, m.space.lg)
            .padding(.vertical, m.space.md)
            .dmGlass(radius: DMRadius.toast)
        }
    }

    @ViewBuilder
    private var boardProblem: some View {
        if case let .invalid(problem) = store.status {
            VStack(alignment: .leading, spacing: m.space.sm) {
                DMErrorStateView(
                    state: DMErrorState(
                        title: HomeBoardCopy.invalidTitle, cause: HomeBoardCopy.invalidCause(problem),
                        details: store.fileURL.path),
                    retry: { store.load() }, retryTitle: "Read again")
                Text(verbatim: HomeBoardCopy.invalidNote)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
            .frame(width: m.card.sheet, alignment: .leading)
            .padding(m.space.lg)
            .dmGlass(radius: DMRadius.toast)
        } else if let error = store.writeError {
            DMErrorStateView(state: DMErrorState(title: "Could not save home.yml", message: error))
                .frame(width: m.card.sheet, alignment: .leading)
                .padding(m.space.lg)
                .dmGlass(radius: DMRadius.toast)
        }
    }
}

/// A centre guide is dashed, so it never reads as an edge that is not there.
private struct GuideLine: View {
    let axis: CanvasGuide.Axis
    let kind: CanvasGuide.Kind
    @Environment(\.dmMetrics) private var m

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                switch axis {
                case .vertical:
                    path.move(to: CGPoint(x: 0.5, y: 0))
                    path.addLine(to: CGPoint(x: 0.5, y: proxy.size.height))
                case .horizontal:
                    path.move(to: CGPoint(x: 0, y: 0.5))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: 0.5))
                }
            }
            .stroke(
                Color.dmAccent.opacity(0.8),
                style: StrokeStyle(lineWidth: 1, dash: kind == .centre ? [m.space.xs, m.space.xs] : []))
        }
    }
}
