import SwiftUI
import DevmachineCore

/// The row under Home: one dot per page, the current page's name, and "+".
/// Every target is 44 pt, so a finger hits it on a touch display.
struct HomePageDots: View {
    @ObservedObject var controller: HomeBoardController
    @Environment(\.dmMetrics) private var m
    @State private var naming: Naming?
    @State private var typed = ""
    @State private var deleting: HomePage?
    @State private var dragged: HomePage?
    @State private var dragOffset: CGFloat = 0

    static let target: CGFloat = 44
    static let animation = Animation.easeInOut(duration: 0.25)

    enum Naming: Equatable {
        case new
        case rename(HomePage)
    }

    var body: some View {
        HStack(spacing: 0) {
            if controller.pages.count > 1 {
                ForEach(controller.pages) { page in dot(page) }
                Text(verbatim: controller.current.title)
                    .font(.dm(12, weight: .medium))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .padding(.horizontal, m.space.sm)
            }
            Button { ask(.new, typed: "") } label: {
                Image(systemName: "plus")
                    .font(.dm(13, weight: .semibold))
                    .foregroundStyle(Color.dmRowText)
                    .frame(width: Self.target, height: Self.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dmHelp("New Home")
            .accessibilityLabel("New Home")
        }
        .padding(.horizontal, m.space.xs)
        .dmGlass(radius: DMRadius.pill)
        .opacity(controller.pages.count > 1 ? 1 : 0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay { arrows }
        .onChange(of: controller.asksForNewPage, initial: true) { _, asks in
            guard asks else { return }
            controller.asksForNewPage = false
            ask(.new, typed: "")
        }
        .alert(naming == .new ? "New Home" : "Rename Home", isPresented: isNaming) {
            TextField("Name", text: $typed)
            Button(naming == .new ? "Create" : "Rename") { commit() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Lower-case letters, digits and dashes. It is also the file's name.")
        }
        .alert(
            "Delete \(deleting?.title ?? "")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let deleting { withAnimation(Self.animation) { _ = controller.deletePage(deleting) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Its file moves to the Trash.")
        }
        .alert(
            "Home",
            isPresented: Binding(get: { controller.pagesError != nil }, set: { if !$0 { controller.pagesError = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(verbatim: controller.pagesError ?? "")
        }
    }

    /// A big arrow on each side that has a page: a finger hits it where a
    /// dot is easy to miss, and a page full of web views leaves no room to
    /// swipe. Faint, so it does not compete with the widgets under it.
    private var arrows: some View {
        HStack {
            arrow(-1, systemImage: "chevron.left", label: "Previous Home")
            Spacer(minLength: 0)
            arrow(1, systemImage: "chevron.right", label: "Next Home")
        }
        .padding(.horizontal, m.space.xs)
    }

    static let arrowSize = CGSize(width: 56, height: 120)

    @ViewBuilder
    private func arrow(_ step: Int, systemImage: String, label: String) -> some View {
        if controller.canStep(step) {
            Button {
                withAnimation(Self.animation) { controller.step(step) }
            } label: {
                Image(systemName: systemImage)
                    .font(.dm(22, weight: .semibold))
                    .foregroundStyle(Color.dmRowText)
                    .frame(width: Self.arrowSize.width, height: Self.arrowSize.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dmGlass(radius: DMRadius.pill)
            .opacity(0.45)
            .accessibilityLabel(label)
        }
    }

    /// Dragging a dot sideways moves its page that many places. The first
    /// page stays first, so its dot does not drag.
    private func reorder(_ page: HomePage) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard !page.isFirst else { return }
                dragged = page
                dragOffset = value.translation.width
            }
            .onEnded { value in
                defer {
                    dragged = nil
                    dragOffset = 0
                }
                guard !page.isFirst else { return }
                let places = HomePageDots.places(dragged: value.translation.width, slot: Self.target)
                withAnimation(Self.animation) { controller.movePage(page, places: places) }
            }
    }

    /// How many places a drag of `dragged` points is, each dot `slot` wide.
    static func places(dragged: CGFloat, slot: CGFloat) -> Int {
        guard slot > 0 else { return 0 }
        return Int((dragged / slot).rounded())
    }

    private var isNaming: Binding<Bool> {
        Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
    }

    private func ask(_ what: Naming, typed: String) {
        self.typed = typed
        naming = what
    }

    private func commit() {
        switch naming {
        case .new: withAnimation(Self.animation) { _ = controller.addPage(named: typed) }
        case let .rename(page): controller.renamePage(page, to: typed)
        case nil: break
        }
        naming = nil
    }

    private func dot(_ page: HomePage) -> some View {
        let isCurrent = page == controller.current
        return Button {
            withAnimation(Self.animation) { controller.show(page) }
        } label: {
            Circle()
                .fill(isCurrent ? Color.dmInk : Color.dmMuted.opacity(0.6))
                .frame(width: isCurrent ? 14 : 10, height: isCurrent ? 14 : 10)
                .frame(width: Self.target, height: Self.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: dragged == page ? dragOffset : 0)
        .zIndex(dragged == page ? 1 : 0)
        .simultaneousGesture(reorder(page))
        .dmHelp(page.title)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .contextMenu {
            Button("Rename…") { ask(.rename(page), typed: page.title) }
                .disabled(page.isFirst)
            Button("Move Left") { controller.movePage(page, by: -1) }
                .disabled(!controller.canMovePage(page, by: -1))
            Button("Move Right") { controller.movePage(page, by: 1) }
                .disabled(!controller.canMovePage(page, by: 1))
            Divider()
            Button("Delete…", role: .destructive) { deleting = page }
                .disabled(page.isFirst)
        }
    }
}

private struct HomePageIsCurrentKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False for a Home page kept open off screen: it draws what it last
    /// showed and starts nothing.
    var homePageIsCurrent: Bool {
        get { self[HomePageIsCurrentKey.self] }
        set { self[HomePageIsCurrentKey.self] = newValue }
    }
}

/// Reads a two-finger sideways scroll over Home without taking the event
/// from what is under it.
struct ScrollSwipeReader: NSViewRepresentable {
    let onSwipe: (Int) -> Void

    func makeNSView(context: Context) -> Reader {
        let reader = Reader()
        reader.onSwipe = onSwipe
        return reader
    }

    func updateNSView(_ reader: Reader, context: Context) {
        reader.onSwipe = onSwipe
    }

    final class Reader: NSView {
        var onSwipe: ((Int) -> Void)?
        private var monitor: Any?
        private var sum = CGSize.zero
        private var fired = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                let scroll = Scroll(
                    window: event.windowNumber, location: event.locationInWindow,
                    dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                    began: event.phase.contains(.began),
                    ended: event.phase.contains(.ended) || event.phase.contains(.cancelled),
                    isGesture: event.hasPreciseScrollingDeltas && !event.phase.isEmpty)
                MainActor.assumeIsolated { self?.read(scroll) }
                return event
            }
        }

        private struct Scroll: Sendable {
            let window: Int
            let location: CGPoint
            let dx: CGFloat
            let dy: CGFloat
            let began: Bool
            let ended: Bool
            let isGesture: Bool
        }

        private func read(_ scroll: Scroll) {
            guard scroll.isGesture, scroll.window == window?.windowNumber,
                  bounds.contains(convert(scroll.location, from: nil))
            else { return }
            if scroll.began {
                sum = .zero
                fired = false
            }
            sum.width += scroll.dx
            sum.height += scroll.dy
            if !fired, let step = HomeSwipe.step(dx: sum.width, dy: sum.height, least: HomeSwipe.scrollDistance) {
                fired = true
                onSwipe?(step)
            }
            if scroll.ended {
                sum = .zero
                fired = false
            }
        }
    }
}
