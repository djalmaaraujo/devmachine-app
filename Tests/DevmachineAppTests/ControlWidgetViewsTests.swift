import XCTest
import SwiftUI
@testable import DevmachineApp
@testable import DevmachineCore

@MainActor
final class ControlWidgetViewsTests: XCTestCase {
    private let frames = [CGSize(width: 160, height: 80), CGSize(width: 160, height: 160), CGSize(width: 640, height: 400)]

    private func source(_ view: WidgetView) -> ResolvedSource {
        let command = CommandSource(
            run: "say", script: nil, args: ["hello"], shell: false, target: .local, every: .manual, timeout: 30,
            mode: .poll, keep: 200, parse: .text)
        return ResolvedSource(
            source: .command(command), view: view, every: .manual, needsApproval: true, package: nil, packagePath: nil)
    }

    /// Draws the view at each frame and text size and fails when anything
    /// lands outside the frame it was given.
    private func assertFits(
        _ name: String, file: StaticString = #filePath, line: UInt = #line, _ view: (CGSize) -> some View
    ) {
        for frame in frames {
            for scale in DMFitCheck.scales {
                let size = CGSize(width: frame.width * scale, height: frame.height * scale)
                let result = DMFitCheck.render(scale: scale) { view(size) }
                XCTAssertEqual(result.spilledPixels, 0, "\(name) spills at \(frame) x\(scale)", file: file, line: line)
                XCTAssertEqual(result.size.width, size.width, accuracy: 1, "\(name) width at \(frame) x\(scale)", file: file, line: line)
                XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(name) height at \(frame) x\(scale)", file: file, line: line)
            }
        }
    }

    func testAButtonFitsFromTheSmallestWidgetToALargeOne() {
        var view = WidgetView(kind: "button")
        view.icon = "speaker.wave.2.fill"
        view.label = "Say hello to everyone in the room"
        var state = SourceWidgetState()
        state.output = .text("Tue Dec 1 14:43:13 2026")
        assertFits("button") { size in
            ControlWidgetView(title: "Say", source: source(view), state: state, size: size, onRun: {})
        }
    }

    func testAButtonToHoldFitsWithItsHint() {
        var view = WidgetView(kind: "button")
        view.hold = true
        view.label = "Empty the trash right now"
        assertFits("held button") { size in
            ControlWidgetView(title: "Trash", source: source(view), state: SourceWidgetState(), size: size, onRun: {})
        }
    }

    private func toggle(_ label: String = "Desk lamp") -> ResolvedSource {
        var view = WidgetView(kind: "toggle")
        view.icon = "lightbulb.fill"
        view.label = label
        view.turnOn = CommandSource(
            run: "lamp", script: nil, args: ["on"], shell: false, target: .local, every: .manual, timeout: 30, mode: .poll,
            keep: 200, parse: .text)
        view.turnOff = view.turnOn
        return source(view)
    }

    func testAToggleFitsOnOffAndBeforeItKnows() {
        for output in [SourceOutput.text("on"), .text("off"), nil] {
            var state = SourceWidgetState()
            state.output = output
            assertFits("toggle \(String(describing: output))") { size in
                ControlWidgetView(title: "Lamp", source: toggle("The lamp over the desk"), state: state, size: size, onRun: {})
            }
        }
    }

    private func gridButtons(_ count: Int) -> [ViewAction] {
        let icons = ["hand.wave", "plus.forwardslash.minus", "trash.fill", "bell.fill", "clock", "moon.fill"]
        return (0..<count).map { index in
            ViewAction(
                key: String(index), label: "Button \(index + 1)", icon: icons[index % icons.count], hold: index == 2,
                command: CommandSource(
                    run: "say", script: nil, args: [], shell: false, target: .local, every: .manual, timeout: 30,
                    mode: .poll, keep: 200, parse: .text))
        }
    }

    func testAGridOfButtonsFitsWhenItDoesNotHaveToScroll() {
        var state = SourceWidgetState()
        state.actions["1"] = .failed(.timedOut(30))
        for count in [1, 2, 6] {
            for frame in [CGSize(width: 320, height: 160), CGSize(width: 640, height: 400)] {
                for scale in DMFitCheck.scales {
                    let size = CGSize(width: frame.width * scale, height: frame.height * scale)
                    let result = DMFitCheck.render(scale: scale) {
                        ButtonGridView(buttons: gridButtons(count), columns: nil, state: state, size: size, onAction: { _ in })
                    }
                    XCTAssertEqual(result.spilledPixels, 0, "\(count) buttons spill at \(frame) x\(scale)")
                    XCTAssertEqual(result.size.height, size.height, accuracy: 1, "\(count) buttons at \(frame) x\(scale)")
                }
            }
        }
    }

    private func launcher(_ target: LauncherTarget) -> ResolvedSource {
        var view = WidgetView(kind: "launcher")
        view.launch = target
        return ResolvedSource(source: .none, view: view, every: .manual, needsApproval: false, package: nil, packagePath: nil)
    }

    func testALauncherFitsAndShowsWithoutAnyApproval() throws {
        let page = launcher(.url(try XCTUnwrap(URL(string: "https://status.example.com/long/path"))))
        assertFits("launcher") { size in
            ControlWidgetView(title: "Status page of everything", source: page, state: SourceWidgetState(), size: size, onRun: {})
        }
        XCTAssertEqual(
            SourceWidgetCardMode.of(approval: .notNeeded, needsApproval: false, isDemo: true, viewKind: "launcher"), .content,
            "nothing runs, so demo mode draws it too")
        XCTAssertEqual(
            SourceWidgetCardMode.of(approval: .notNeeded, needsApproval: false, isDemo: true, viewKind: "button"), .demo)
    }

    func testAFailedButtonStillFits() {
        var state = SourceWidgetState()
        state.error = .exited(status: 1, stderr: "no such voice")
        assertFits("failed button") { size in
            ControlWidgetView(title: "Say", source: source(WidgetView(kind: "button")), state: state, size: size, onRun: {})
        }
    }

    func testAButtonDrawsAsATileNotAsACardWithATitleRow() {
        let size = CGSize(width: 160, height: 80)
        let result = DMFitCheck.render(scale: 1) {
            SourceWidgetContent(
                title: "Say", source: source(WidgetView(kind: "button")), state: SourceWidgetState(), history: [],
                size: size, onRun: {})
        }
        XCTAssertEqual(result.size.height, 80, accuracy: 1)
        XCTAssertEqual(result.spilledPixels, 0)
    }

    func testAnUnknownSymbolFallsBackToTheViewsOwn() {
        XCTAssertEqual(ControlSymbol.name("not.a.real.symbol.name", fallback: "play.fill"), "play.fill")
        XCTAssertEqual(ControlSymbol.name(nil, fallback: "play.fill"), "play.fill")
        XCTAssertEqual(ControlSymbol.name("bolt.fill", fallback: "play.fill"), "bolt.fill")
    }

    /// `DEVMACHINE_RENDER=1` writes every control, small and large, to /tmp
    /// to look at side by side.
    func testTheControlGalleryRenders() throws {
        let view = VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(gallery.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 16) {
                    row(CGSize(width: 160, height: 80))
                    row(CGSize(width: 160, height: 160))
                    row(CGSize(width: 400, height: 240))
                }
            }
        }
        .padding(24)
        .background(Color.dmContentBg)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.nsImage)
        XCTAssertGreaterThan(image.size.width, 0)
        if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil,
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-controls.png"))
        }
    }

    private var gallery: [(CGSize) -> AnyView] {
        var button = WidgetView(kind: "button")
        button.icon = "speaker.wave.2.fill"
        button.label = "Say hello"
        var answered = SourceWidgetState()
        answered.output = .text("Tue Dec 1 14:43:13 2026")
        var failed = SourceWidgetState()
        failed.error = .exited(status: 1, stderr: "no such voice")
        var held = WidgetView(kind: "button")
        held.icon = "trash.fill"
        held.label = "Empty trash"
        held.hold = true
        var on = SourceWidgetState()
        on.output = .text("on")
        var off = SourceWidgetState()
        off.output = .text("off")
        return [
            { size in
                AnyView(ControlWidgetView(
                    title: "Docs", source: self.launcher(.session(workspace: "acme", name: "main")), state: SourceWidgetState(),
                    size: size, onRun: {}))
            },
            { size in
                AnyView(ButtonGridView(
                    buttons: self.gridButtons(size.width > 300 ? 6 : 2), columns: nil, state: SourceWidgetState(), size: size,
                    onAction: { _ in }))
            },
            { size in AnyView(ControlWidgetView(title: "Lamp", source: self.toggle(), state: on, size: size, onRun: {})) },
            { size in AnyView(ControlWidgetView(title: "Lamp", source: self.toggle(), state: off, size: size, onRun: {})) },
            { size in AnyView(ControlWidgetView(title: "Say", source: self.source(button), state: answered, size: size, onRun: {})) },
            { size in AnyView(ControlWidgetView(title: "Trash", source: self.source(held), state: SourceWidgetState(), size: size, onRun: {})) },
            { size in AnyView(ControlWidgetView(title: "Say", source: self.source(button), state: failed, size: size, onRun: {})) },
        ]
    }
}
