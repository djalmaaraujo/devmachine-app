import AppKit
import DevmachineCore
import SwiftUI

/// The resize bands of every widget on a Home canvas, handled in AppKit.
///
/// SwiftUI bands on each card did not hold: a band outside its card was
/// covered by the neighbour, a web or terminal widget under a band took the
/// press first, and the pointer's shape was pushed and popped by every view
/// it crossed, so it flickered. Here one monitor sees the mouse before any
/// view does, decides from the widgets' frames alone, and keeps the event
/// when it is a resize, so nothing under the band can answer it.
struct CanvasResizeLayer: NSViewRepresentable {
    let cards: [CanvasResizeCard]
    let onChanged: (String, CGSize, CanvasEdges) -> Void
    let onEnded: (String) -> Void
    let onReset: (String) -> Void

    func makeNSView(context: Context) -> CanvasResizeView { CanvasResizeView() }

    func updateNSView(_ view: CanvasResizeView, context: Context) {
        view.cards = cards
        view.onChanged = onChanged
        view.onEnded = onEnded
        view.onReset = onReset
    }

    static func dismantleNSView(_ view: CanvasResizeView, coordinator: ()) {
        view.stop()
    }
}

final class CanvasResizeView: NSView {
    var cards: [CanvasResizeCard] = []
    var onChanged: (String, CGSize, CanvasEdges) -> Void = { _, _, _ in }
    var onEnded: (String) -> Void = { _ in }
    var onReset: (String) -> Void = { _ in }

    private var monitor: Any?
    private var held: (id: String, edges: CanvasEdges, start: CGPoint)?
    private var showsCursor = false

    override var isFlipped: Bool { true }

    /// Never the target of a click itself: the monitor does the work.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved]
        ) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let held { onEnded(held.id) }
        held = nil
        resetCursor()
    }

    /// True when the event was a resize and nothing else may see it.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, window.attachedSheet == nil, !isHiddenOrHasHiddenAncestor
        else { return false }
        let point = convert(event.locationInWindow, from: nil)
        switch event.type {
        case .leftMouseDown:
            guard visibleRect.contains(point), let target = CanvasResizeZones.target(at: point, cards: cards)
            else { return false }
            if event.clickCount == 2 {
                onReset(target.id)
            } else {
                held = (target.id, target.edges, point)
                Self.cursor(target.edges).set()
            }
            return true
        case .leftMouseDragged:
            guard let held else { return false }
            Self.cursor(held.edges).set()
            onChanged(held.id, CGSize(width: point.x - held.start.x, height: point.y - held.start.y), held.edges)
            return true
        case .leftMouseUp:
            guard let held else { return false }
            self.held = nil
            onEnded(held.id)
            resetCursor()
            return true
        case .mouseMoved:
            guard visibleRect.contains(point), let target = CanvasResizeZones.target(at: point, cards: cards) else {
                resetCursor()
                return false
            }
            Self.cursor(target.edges).set()
            showsCursor = true
            // Kept, so no view under the band puts its own pointer back.
            return true
        default:
            return false
        }
    }

    private func resetCursor() {
        guard showsCursor else { return }
        showsCursor = false
        NSCursor.arrow.set()
    }

    static func cursor(_ edges: CanvasEdges) -> NSCursor {
        if edges == [.left] || edges == [.right] { return .resizeLeftRight }
        if edges == [.bottom] || edges == [.top] { return .resizeUpDown }
        guard #available(macOS 15.0, *) else { return .crosshair }
        let left = edges.contains(.left), top = edges.contains(.top)
        return .frameResize(
            position: top ? (left ? .topLeft : .topRight) : (left ? .bottomLeft : .bottomRight), directions: .all)
    }
}
