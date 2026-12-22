import SwiftUI
import DevmachineCore
import PainelKit

enum WidgetLevelColor {
    static func color(_ level: WidgetLevel) -> Color {
        switch level {
        case .ok: return Color.dmSuccess
        case .warn: return Color.dmWarning
        case .bad: return Color.dmDanger
        case .neutral: return Color.dmMuted
        }
    }
}

struct ValueErrorText: View {
    let error: any Error
    let density: WidgetDensity

    var body: some View {
        SourceErrorView(state: SourceErrorPresentation.state(title: "This value cannot be shown", error: error), density: density)
    }
}

struct NumberWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    var hugs = false

    var body: some View {
        switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
        case let .success(number) where view.hideZero && number == 0:
            Color.clear.frame(maxWidth: .infinity, maxHeight: hugs ? 0 : .infinity)
        case let .success(number):
            Text(verbatim: NumberText.format(number, format: view.format, unit: view.unit))
                .font(.dm(density == .full ? 44 : 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: hugs ? nil : .infinity)
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }
}

struct GaugeWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
        case let .success(number):
            let model = GaugeModel(value: number, view: view)
            let color = WidgetLevelColor.color(model.level)
            if density == .full {
                GaugeRing(model: model, color: color)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .painelHosted(m)
            } else {
                VStack(alignment: .leading, spacing: m.space.sm) {
                    Text(verbatim: model.label)
                        .font(.dm(20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    PainelMeter(value: model.fraction * 100, height: m.pt(6), color: color)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .painelHosted(m)
            }
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }
}

/// Sized from the space it gets, so the ring never draws past a large card.
private struct GaugeRing: View {
    let model: GaugeModel
    let color: Color
    @Environment(\.dmMetrics) private var m

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = max(m.pt(6), side * 0.08)
            PainelProgressRing(progress: model.fraction, color: color, width: line / m.pt(PainelBridge.unit)) {
                Text(verbatim: model.label)
                    .font(.dm(28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .padding(.horizontal, line * 1.5)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}

struct StatusWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    var hugs = false
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try StatusModel.make(output: output, view: view) }) {
        case let .success(model):
            HStack(spacing: m.space.sm) {
                PainelIcon(
                    PainelBridge.status(model.level).icon, size: PainelBridge.size(density == .full ? 18 : 13),
                    color: WidgetLevelColor.color(model.level))
                    .accessibilityHidden(true)
                Text(verbatim: model.label)
                    .font(.dm(density == .full ? 22 : 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity, maxHeight: hugs ? nil : .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .painelHosted(m)
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }
}

struct SparklineWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let history: [SparklinePoint]
    let density: WidgetDensity
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            if let latest = Self.latest(history: history, output: output, view: view) {
                Text(verbatim: NumberText.format(latest, format: view.format, unit: view.unit))
                    .font(.dm(density == .full ? 22 : 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            PainelSparkline(history.map(\.value), max: view.max)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        }
        .painelHosted(m)
    }
}

extension SparklineWidgetView {
    static func latest(history: [SparklinePoint], output: SourceOutput, view: WidgetView) -> Double? {
        history.last?.value ?? (try? ValueExtraction.number(from: output, view: view))
    }
}
