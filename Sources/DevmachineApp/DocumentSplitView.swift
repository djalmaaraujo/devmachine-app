import SwiftUI
import DevmachineCore

/// The pane's share of the width beside the terminal, for the one main
/// window. Saved when a drag ends, never while it runs.
@MainActor
final class DocumentSplitState: ObservableObject {
    static let shared = DocumentSplitState()
    static let key = "documentSplitFraction"

    static let besideKey = "documentSplitBeside"

    @Published private(set) var fraction: Double
    /// A preview is a tab in the session's strip and takes the terminal's
    /// place; the person can put it beside the terminal instead, and the
    /// choice is kept.
    @Published private(set) var isSplit: Bool
    var isMaximized: Bool { !isSplit }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fraction = DocumentSplit.stored(defaults.object(forKey: Self.key) as? Double)
        isSplit = defaults.bool(forKey: Self.besideKey)
    }

    func commit(_ fraction: Double) {
        let value = DocumentSplit.stored(fraction)
        guard value != self.fraction else { return }
        self.fraction = value
        defaults.set(value, forKey: Self.key)
    }

    func reset() {
        fraction = DocumentSplit.defaultFraction
        defaults.set(fraction, forKey: Self.key)
    }

    func toggleMaximized() {
        isSplit.toggle()
        defaults.set(isSplit, forKey: Self.besideKey)
    }

    /// ⇧⌘↩ belongs to the preview while its page has the keyboard or it
    /// stands in the terminal's place; otherwise it stays the terminal's.
    func handleMaximizeShortcut(previewFocused: Bool, paneVisible: Bool) -> Bool {
        guard previewFocused, paneVisible else { return false }
        toggleMaximized()
        return true
    }
}

/// Where the preview of the session on screen is drawn.
enum PreviewPlacement: Equatable {
    case none
    /// In the terminal's place, as the tab selected in the strip.
    case tab
    /// In the pane beside the terminal.
    case beside

    /// Home and a session grid have no terminal to stand in for, so a
    /// preview opened there stays beside them.
    static func resolve(hasPage: Bool, hasSession: Bool, tabs: Int, selected: Bool, split: Bool) -> PreviewPlacement {
        guard !hasPage, tabs > 0 else { return .none }
        if !hasSession || split { return .beside }
        return selected ? .tab : .none
    }

    @MainActor
    static func current(model: AppModel, previews: PreviewStore = .shared, split: DocumentSplitState = .shared) -> PreviewPlacement {
        resolve(
            hasPage: model.activePage != nil, hasSession: model.selection != nil,
            tabs: previews.tabs.count, selected: previews.selectedTab != nil, split: split.isSplit)
    }
}

/// The terminal and the pane beside it. Widths come from the space the split
/// is given and the saved fraction, so a window resize writes nothing and a
/// drag lives in this view alone until it ends.
struct DocumentSplitView<Leading: View, Trailing: View>: View {
    @ObservedObject var split: DocumentSplitState
    let showsTrailing: Bool
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing
    @State private var dragStart: Double?
    @State private var live: Double?

    private let handleWidth: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let available = Double(max(size.width - (showsTrailing ? handleWidth : 0), 0))
            let trailingWidth = showsTrailing
                ? CGFloat(DocumentSplit.trailingWidth(fraction: live ?? split.fraction, available: available))
                : 0
            let leadingWidth = CGFloat(available) - trailingWidth
            ZStack(alignment: .topLeading) {
                leading()
                    .frame(width: max(leadingWidth, 0), height: size.height)
                if showsTrailing {
                    ResizeHandle(
                        onDrag: { dx in drag(by: dx, available: available) },
                        onEnd: endDrag,
                        onDoubleClick: split.reset)
                        .frame(height: size.height)
                        .offset(x: leadingWidth)
                    trailing()
                        .frame(width: trailingWidth, height: size.height)
                        .offset(x: leadingWidth + handleWidth)
                }
            }
        }
    }

    private func drag(by translation: CGFloat, available: Double) {
        let start = dragStart ?? split.fraction
        if dragStart == nil { dragStart = start }
        live = DocumentSplit.dragged(from: start, by: Double(translation), available: available)
    }

    private func endDrag() {
        if let live { split.commit(live) }
        dragStart = nil
        live = nil
    }
}
