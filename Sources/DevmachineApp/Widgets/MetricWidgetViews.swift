import SwiftUI
import DevmachineCore

/// The colours a dashboard view takes from a level or a tone. A level that
/// judges nothing leaves the number in the ink colour.
enum MetricColor {
    static func number(_ level: WidgetLevel) -> Color {
        switch level {
        case .warn: return Color.dmWarning
        case .bad: return Color.dmDanger
        case .ok, .neutral: return Color.dmInk
        }
    }

    static func tone(_ tone: StatModel.Tone) -> Color {
        switch tone {
        case .good: return Color.dmSuccess
        case .bad: return Color.dmDanger
        case .neutral: return Color.dmMuted
        }
    }
}

/// One big number, how it moved over its window, and its past under it.
struct StatWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let history: [SparklinePoint]
    let density: WidgetDensity
    var now = Date()
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
        case let .success(number):
            let model = StatModel.make(value: number, history: history, view: view, now: now)
            GeometryReader { proxy in
                content(model, StatLayout.of(width: proxy.size.width / m.pt(1), height: proxy.size.height / m.pt(1)))
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: Self.spoken(model)))
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }

    static func spoken(_ model: StatModel) -> String {
        let value = [model.number, model.unit].compactMap { $0 }.joined(separator: " ")
        guard let change = model.change else { return value }
        return "\(value), \(change.spoken)"
    }

    @ViewBuilder
    private func content(_ model: StatModel, _ layout: StatLayout) -> some View {
        switch layout.shape {
        case .line:
            HStack(alignment: .center, spacing: m.space.sm) {
                number(model, size: layout.numberSize)
                Spacer(minLength: 0)
                if let change = model.change { changeLine(change, short: true) }
            }
        case .stacked:
            VStack(alignment: .leading, spacing: m.space.xxs) {
                number(model, size: layout.numberSize)
                changeOrWaiting(model)
            }
        case .chart:
            VStack(alignment: .leading, spacing: m.space.xs) {
                number(model, size: layout.numberSize)
                changeOrWaiting(model)
                chart(model)
            }
        }
    }

    private func number(_ model: StatModel, size: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: m.space.xs) {
            Text(verbatim: model.number)
                .font(.dm(size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(MetricColor.number(model.level))
            if let unit = model.unit {
                Text(verbatim: unit)
                    .font(.dm(Swift.max(10, size * 0.42), weight: .medium))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
    }

    @ViewBuilder
    private func changeOrWaiting(_ model: StatModel) -> some View {
        if let change = model.change {
            changeLine(change, short: false)
        } else {
            Text(verbatim: "Collecting history…")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
        }
    }

    private func changeLine(_ change: StatModel.Change, short: Bool) -> some View {
        HStack(spacing: m.space.xxs) {
            Image(systemName: Self.arrow(change.trend))
                .font(.dm(10, weight: .bold))
            if short {
                Text(verbatim: change.percentText ?? change.amountText)
            } else {
                Text(verbatim: change.percentText.map { "\(change.amountText) (\($0))" } ?? change.amountText)
                Text(verbatim: "in \(SpanText.short(change.span))")
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .font(.dm(11, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(MetricColor.tone(change.tone))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    static func arrow(_ trend: StatModel.Trend) -> String {
        switch trend {
        case .up: return "arrow.up.right"
        case .down: return "arrow.down.right"
        case .flat: return "arrow.right"
        }
    }

    private func chart(_ model: StatModel) -> some View {
        ZStack {
            SparklineShape(values: model.series, top: nil, fromZero: false, closes: true)
                .fill(Color.dmAccent.opacity(0.14))
            SparklineShape(values: model.series, top: nil, fromZero: false)
                .stroke(Color.dmAccent, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}
