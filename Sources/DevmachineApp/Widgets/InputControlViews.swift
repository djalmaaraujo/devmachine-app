import DevmachineCore
import SwiftUI

/// A slider: the whole card is the control. The words and the value sit on
/// one line and the track under it is a full touch target, so the handle is
/// easy to catch with a finger. The command runs once, when the handle is
/// let go.
struct SliderWidgetView: View {
    let title: String
    let view: WidgetView
    let state: SourceWidgetState
    let size: CGSize
    let onRun: () -> Void
    let onSet: (Double) -> Void
    /// The value under the finger, and after letting go the value sent,
    /// kept until the state is read again.
    @State private var chosen: Double?
    @State private var isDragging = false
    @State private var sent = 0
    @State private var settled = 0
    @State private var now = Date()
    @Environment(\.dmMetrics) private var m

    private var range: SliderModel.Range { SliderModel.Range(view) }
    private var status: TileStatus { SliderModel.status(state, now: now) }
    private var label: String { view.label ?? title }

    private var read: Result<Double, any Error>? {
        state.output.map { output in Result { try SliderModel.current(output: output, view: view) } }
    }

    private var shown: Double? {
        if let chosen { return chosen }
        if case let .success(value)? = read { return value }
        return nil
    }

    private var lastPress: Date? {
        if case let .succeeded(date)? = state.actions[SliderModel.set] { return date }
        return nil
    }

    var body: some View {
        let layout = SliderLayout.of(width: Double(m.base(size.width)), height: Double(m.base(size.height)))
        VStack(alignment: .leading, spacing: 0) {
            heading(layout)
            Spacer(minLength: 0)
            track
            if layout.showsEnds { ends }
        }
        .padding(m.pt(layout.padding))
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if status != .idle {
                ControlStatusBadge(status: status, label: label, onRetry: onRun)
            }
        }
        .dmGlass(radius: DMRadius.card)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: shown.map { SliderModel.label($0, view: view) } ?? "Unknown"))
        .accessibilityAdjustableAction { direction in
            guard status != .running, let shown else { return }
            send(range.stepped(shown, by: direction == .increment ? 1 : -1))
        }
        .onChange(of: state.actions[SliderModel.set]) { _, press in
            if press != .running, !isDragging { chosen = nil }
        }
        // A press the board did not take (no approval yet, another run in
        // flight) never turns into a run: the handle goes back by itself.
        .task(id: sent) {
            guard sent > 0 else { return }
            try? await Task.sleep(for: .milliseconds(600))
            settled = sent
        }
        .onChange(of: settled) { _, _ in
            if state.actions[SliderModel.set] != .running, !isDragging { chosen = nil }
        }
        .task(id: lastPress) {
            now = Date()
            try? await Task.sleep(for: .seconds(TileStatus.successShownFor))
            now = Date()
        }
    }

    private func heading(_ layout: SliderLayout) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
            Image(systemName: ControlSymbol.name(view.icon, fallback: ControlViews.defaultIcon(view.kind)))
                .font(.dm(layout.labelSize, weight: .medium))
                .foregroundStyle(Color.dmMuted)
                .accessibilityHidden(true)
            Text(verbatim: label)
                .font(.dm(layout.labelSize, weight: .semibold))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: m.space.xs)
            Text(verbatim: valueText)
                .font(.dm(layout.valueSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(shown == nil ? Color.dmMuted : Color.dmInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // The corner holds the last run's badge; the value moves out of its way.
                .padding(.trailing, status == .idle ? 0 : m.pt(DMIconSize.lg))
        }
    }

    private var valueText: String {
        if let shown { return SliderModel.label(shown, view: view) }
        if case .failure? = read { return "?" }
        return "–"
    }

    private var ends: some View {
        HStack {
            Text(verbatim: SliderModel.label(range.min, view: view))
            Spacer(minLength: m.space.xs)
            Text(verbatim: SliderModel.label(range.max, view: view))
        }
        .font(.dm(10))
        .monospacedDigit()
        .foregroundStyle(Color.dmMuted)
        .lineLimit(1)
    }

    /// The whole strip takes the touch, not only the handle: a press
    /// anywhere on it moves the handle there.
    private var track: some View {
        let knob = m.pt(SliderLayout.knob)
        return GeometryReader { proxy in
            let travel = max(1, proxy.size.width - knob)
            let fraction = shown.map(range.fraction(of:)) ?? 0
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.dmStroke)
                    .frame(height: m.pt(SliderLayout.rail))
                Capsule()
                    .fill(Color.dmAccent)
                    .frame(width: knob / 2 + travel * fraction, height: m.pt(SliderLayout.rail))
                    .opacity(shown == nil ? 0 : 1)
                Circle()
                    .fill(shown == nil ? Color.dmMuted : Color.dmRowText)
                    .overlay(Circle().strokeBorder(Color.dmShade.opacity(0.25), lineWidth: 1))
                    .frame(width: knob, height: knob)
                    .scaleEffect(isDragging ? 1.15 : 1)
                    .offset(x: travel * fraction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        chosen = range.value(atFraction: Double((drag.location.x - knob / 2) / travel))
                    }
                    .onEnded { drag in
                        isDragging = false
                        send(range.value(atFraction: Double((drag.location.x - knob / 2) / travel)))
                    })
            .allowsHitTesting(status != .running)
            .opacity(status == .running ? 0.6 : 1)
        }
        .frame(height: m.pt(ControlTileLayout.touchTarget))
    }

    private func send(_ value: Double) {
        chosen = value
        sent += 1
        onSet(value)
    }
}
