import AppKit
import SwiftUI
import XCTest
@testable import DevmachineApp

@MainActor
final class GroupHoverTests: XCTestCase {
    private final class Seen { var hovering = false }

    private let size = NSSize(width: 300, height: 120)

    func testTheGapBeforeTheButtonsCountsAsTheHeader() {
        XCTAssertTrue(hovers(at: NSPoint(x: 20, y: 100)), "the name")
        XCTAssertTrue(hovers(at: NSPoint(x: 150, y: 100)), "the gap")
        XCTAssertTrue(hovers(at: NSPoint(x: 280, y: 100)), "the hidden button")
        XCTAssertFalse(hovers(at: NSPoint(x: 20, y: 20)), "below the header")
    }

    /// Moves the pointer onto `point` of a header in a scroll view, the way
    /// the window's tracking areas do, and reads what the header was told.
    private func hovers(at point: NSPoint) -> Bool {
        let seen = Seen()
        let host = NSHostingView(rootView: ScrollView {
            GroupHover { hovering in
                HStack {
                    Text(verbatim: "name").frame(width: 60, height: 40)
                    Spacer()
                    Button {} label: { Color.gray.frame(width: 40, height: 40) }
                        .buttonStyle(.plain)
                        .opacity(hovering ? 1 : 0)
                }
                .onChange(of: hovering) { _, now in seen.hovering = now }
            }
        })
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -4_000, y: -4_000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        settle()
        host.updateTrackingAreas()
        for area in host.trackingAreas {
            guard let event = NSEvent.enterExitEvent(
                with: .mouseEntered, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0,
                trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()), userData: nil)
            else { continue }
            (area.owner as? NSResponder)?.mouseEntered(with: event)
        }
        settle()
        return seen.hovering
    }

    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
}
