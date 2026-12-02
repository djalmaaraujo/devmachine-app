import XCTest
import SwiftUI
@testable import DevmachineApp
@testable import DevmachineCore

/// The controls that take a value: they fit from the smallest widget up,
/// at every text size, and draw in every built-in theme.
@MainActor
final class InputControlViewsTests: XCTestCase {
    private let frames = [
        CGSize(width: 160, height: 80), CGSize(width: 160, height: 160), CGSize(width: 320, height: 160),
        CGSize(width: 640, height: 400),
    ]

    private func command(_ run: String, _ args: [String] = []) -> CommandSource {
        CommandSource(
            run: run, script: nil, args: args, shell: false, target: .local, every: .manual, timeout: 30, mode: .poll,
            keep: 200, parse: .text)
    }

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

    private var sliderView: WidgetView {
        var view = WidgetView(kind: ControlViews.slider)
        view.icon = "speaker.wave.2.fill"
        view.label = "Volume of the speakers in the room"
        view.unit = "%"
        view.step = 5
        view.setValue = command("volume", ["set"])
        return view
    }

    private func state(_ output: SourceOutput?, press: ActionRunState? = nil, key: String = SliderModel.set) -> SourceWidgetState {
        var state = SourceWidgetState()
        state.output = output
        state.actions[key] = press
        return state
    }

    private func slider(_ state: SourceWidgetState, size: CGSize) -> some View {
        SliderWidgetView(title: "Volume", view: sliderView, state: state, size: size, onRun: {}, onSet: { _ in })
    }

    func testASliderFitsWithAValueWithoutOneAndWithAnAnswerThatIsNoNumber() {
        let states = [
            state(.text("40")), state(nil), state(.text("loud")), state(.number(1e9)),
            state(.text("40"), press: .running), state(.text("40"), press: .failed(.exited(status: 1, stderr: "no such device"))),
        ]
        for (index, state) in states.enumerated() {
            assertFits("slider \(index)") { size in self.slider(state, size: size) }
        }
    }

    func testTheTrackIsAFullTouchTargetAtEverySize() {
        for (width, height) in [(160.0, 80.0), (160, 160), (320, 160), (640, 400)] {
            let layout = SliderLayout.of(width: width, height: height)
            let labelRow = max(layout.labelSize, layout.valueSize) * 1.3
            XCTAssertGreaterThanOrEqual(
                height - 2 * layout.padding - labelRow, ControlTileLayout.touchTarget, "\(width)x\(height) keeps 44 pt for the track")
        }
        XCTAssertFalse(SliderLayout.of(width: 160, height: 80).showsEnds)
        XCTAssertTrue(SliderLayout.of(width: 320, height: 160).showsEnds)
    }

    private func selectView(_ labels: [String]) -> WidgetView {
        var view = WidgetView(kind: ControlViews.select)
        view.icon = "fan"
        view.label = "Ceiling fan in the living room"
        view.options = labels.enumerated().map { index, label in
            ViewAction(key: String(index), label: label, value: String(index), command: command("fan", [String(index)]))
        }
        return view
    }

    private func select(_ labels: [String], _ state: SourceWidgetState, size: CGSize) -> some View {
        SelectWidgetView(title: "Fan", view: selectView(labels), state: state, size: size, onRun: {}, onChoose: { _ in })
    }

    func testASelectFitsAsSegmentsAndAsAMenu() {
        let few = ["Off", "Low", "High"]
        let many = (0..<12).map { "A long preset name \($0)" }
        let states = [
            state(.text("1")), state(nil), state(.text("9")), state(.text("1"), press: .running, key: "2"),
            state(.text("1"), press: .failed(.exited(status: 1, stderr: "no such fan")), key: "2"),
        ]
        for (index, state) in states.enumerated() {
            assertFits("segments \(index)") { size in self.select(few, state, size: size) }
            assertFits("menu \(index)") { size in self.select(many, state, size: size) }
        }
    }

    func testTheControlsDrawInEveryBuiltInTheme() throws {
        try AgentWidgetSamples.renderInEveryTheme("input-controls") {
          VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                slider(state(.text("40")), size: CGSize(width: 160, height: 80))
                slider(state(nil), size: CGSize(width: 320, height: 160))
                slider(state(.text("85"), press: .failed(.timedOut(30))), size: CGSize(width: 320, height: 160))
            }
            HStack(alignment: .top, spacing: 12) {
                select(["Off", "Low", "High"], state(.text("1")), size: CGSize(width: 160, height: 80))
                select(["Quiet", "Balanced", "Performance"], state(.text("2")), size: CGSize(width: 320, height: 160))
                select((0..<8).map { "A long preset name \($0)" }, state(.text("3")), size: CGSize(width: 320, height: 160))
                select(["Off", "Low", "High"], state(nil), size: CGSize(width: 320, height: 80))
            }
          }
        }
    }
}
