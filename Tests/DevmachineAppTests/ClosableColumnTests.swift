import AppKit
import SwiftUI
import XCTest
@testable import DevmachineApp

/// The session list closed to no width used to cover the rail at its left:
/// its scroll view kept its width and took the clicks meant for the rail.
@MainActor
final class ClosableColumnTests: XCTestCase {
    private func viewHit(closed: Bool) -> NSView? {
        let root = HStack(spacing: 0) {
            Color.clear.frame(width: 64)
            ScrollView {
                Color.clear.frame(width: 150, height: 900)
            }
            .frame(minWidth: 150)
            .modifier(ClosableColumn(width: 200, closed: closed))
            Color.clear
        }
        .frame(width: 600, height: 400)
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 600, height: 400),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        defer { window.orderOut(nil) }
        // A point on the rail, left of where the column starts.
        return hosting.hitTest(NSPoint(x: 30, y: 200))
    }

    func testAClosedColumnTakesNoClickFromItsNeighbour() {
        let hit = viewHit(closed: true)
        XCTAssertFalse(
            hit?.enclosingScrollView != nil || hit is NSScrollView,
            "the closed column's scroll view lies over the rail: \(String(describing: hit))")
    }

    func testAnOpenColumnDoesNotReachItsNeighbourEither() {
        XCTAssertFalse(viewHit(closed: false)?.enclosingScrollView != nil)
    }
}
