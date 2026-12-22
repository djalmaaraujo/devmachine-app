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
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
        case let .success(number) where view.hideZero && number == 0:
            Color.clear.frame(maxWidth: .infinity, maxHeight: hugs ? 0 : .infinity)
        case let .success(number):
            PainelBigValue(
                NumberText.format(number, format: view.format, unit: view.unit),
                size: PainelBridge.size(density == .full ? 44 : 26), minimumScale: 0.4)
                .frame(maxWidth: .infinity, maxHeight: hugs ? nil : .infinity)
                .painelHosted(m)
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
                arc(model, color: color)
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

    private func arc(_ model: GaugeModel, color: Color) -> some View { Self.arc(view, model, color: color) }

    /// The scale's ends in the view's own format, the value under the needle.
    static func arc(_ view: WidgetView, _ model: GaugeModel, color: Color) -> some View {
        let low = view.min
        let scale = low...Swift.max(view.max ?? 100, low + 1e-9)
        let zones = PainelBridge.zones(view, scale: scale).map {
            PainelGaugeZone($0.range, color: WidgetLevelColor.color($0.level))
        }
        return PainelArcGauge(
            value: low + model.fraction * (scale.upperBound - low), scale: scale, zones: zones, color: color,
            status: model.label, statusColor: zones.isEmpty ? Color.dmInk : color,
            format: { NumberText.format($0, format: view.format, unit: nil) })
            .accessibilityLabel(Text(verbatim: model.label))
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
