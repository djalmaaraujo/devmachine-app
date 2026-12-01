import SwiftUI

private struct IsDetachedWindowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True in a window that holds one place alone: no sidebar beside it.
    var isDetachedWindow: Bool {
        get { self[IsDetachedWindowKey.self] }
        set { self[IsDetachedWindowKey.self] = newValue }
    }
}

/// What a detached window draws: the place under the title strip, on the
/// wallpaper that reaches the window's edges.
struct DetachedRoot: View {
    let place: DetachedPlace
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        ZStack {
            WallpaperBackground(style: .ambient)
                .ignoresSafeArea()
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .coordinateSpace(.named(ContentView.windowSpace))
        .environment(\.isDetachedWindow, true)
        .environment(\.dmMetrics, DMMetrics(scale: settingsStore.effectiveUIFontScale))
        .dmThemed()
        .id(settingsStore.effectiveUIFontScale)
        .frame(minWidth: DetachedWindows.minimumSize.width, minHeight: DetachedWindows.minimumSize.height)
    }

    @ViewBuilder
    private var page: some View {
        switch place {
        case .home: HomeView()
        case .focus: FocusPage()
        }
    }
}

/// The button a place carries to leave the main window, or to come back.
struct DetachButton: View {
    let place: DetachedPlace
    @Environment(\.isDetachedWindow) private var detachedWindow

    var body: some View {
        DMButton(
            icon: detachedWindow ? "arrow.down.right.and.arrow.up.left" : "macwindow.on.rectangle",
            label: detachedWindow ? place.bringBackTitle : place.openTitle
        ) { DetachedWindows.shared.toggle(place) }
    }
}
