import DevmachineCore
import PainelKit
import SwiftUI

/// A line through points placed by time, so a gap in the history is a
/// straight stretch as wide as the gap, never points drawn side by side.
struct TimeSeriesShape: Shape {
    let dots: [TimeSeriesModel.Dot]
    var closes = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard dots.count > 1 else { return path }
        for (index, dot) in dots.enumerated() {
            let point = CGPoint(x: rect.minX + rect.width * dot.x, y: rect.maxY - rect.height * dot.y)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if closes, let first = dots.first, let last = dots.last {
            path.addLine(to: CGPoint(x: rect.minX + rect.width * last.x, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * first.x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// One value's history as a chart, with a range to pick. The range picked
/// is the view's own state: it opens on the board's `range` and is never
/// written back.
struct TimeSeriesWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let series: [String: [SparklinePoint]]
    let density: WidgetDensity
    var now = Date()
    @State private var picked: TimeSeriesRange?
    @Environment(\.dmMetrics) private var m

    private var range: TimeSeriesRange { picked ?? view.range }

    var body: some View {
        switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
        case let .success(number):
            let model = TimeSeriesModel.make(
                points: series[range.rawValue] ?? [], range: range, view: view, current: number, now: now)
            GeometryReader { proxy in
                content(model, TimeSeriesLayout.of(width: m.base(proxy.size.width), height: m.base(proxy.size.height)))
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }

    static func spoken(_ model: TimeSeriesModel) -> String {
        guard !model.isCollecting else { return "\(model.lastText), collecting history" }
        return "\(model.lastText), from \(model.minText) to \(model.maxText) over the last \(model.range.rawValue)"
    }

    @ViewBuilder
    private func content(_ model: TimeSeriesModel, _ layout: TimeSeriesLayout) -> some View {
        switch layout.shape {
        case .line:
            HStack(alignment: .center, spacing: m.space.md) {
                last(model, size: layout.numberSize)
                chart(model)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: Self.spoken(model)))
        case .compact:
            VStack(alignment: .leading, spacing: m.space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: m.space.sm) {
                    last(model, size: layout.numberSize)
                    Spacer(minLength: 0)
                    note(model.isCollecting ? "Collecting history…" : "\(model.minText) – \(model.maxText) · \(model.range.rawValue)")
                }
                chart(model)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: Self.spoken(model)))
        case .full:
            VStack(alignment: .leading, spacing: m.space.sm) {
                HStack(alignment: .center, spacing: m.space.md) {
                    picker
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 0) {
                        last(model, size: layout.numberSize)
                        if let coverage = model.coverage { note(coverage) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: Self.spoken(model)))
                }
                if model.isCollecting {
                    chart(model)
                } else {
                    trend(series[range.rawValue] ?? [])
                }
            }
            .painelHosted(m)
        }
    }

    private func last(_ model: TimeSeriesModel, size: Double) -> some View {
        Text(verbatim: model.lastText)
            .font(.dm(size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.dmInk)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(10))
            .monospacedDigit()
            .foregroundStyle(Color.dmMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    @ViewBuilder
    private func chart(_ model: TimeSeriesModel) -> some View {
        if model.isCollecting {
            note("Collecting history…")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .background(Color.dmInk.opacity(0.04), in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
        } else {
            ZStack {
                // The highest and the lowest value drawn, as two faint rules.
                VStack {
                    Rectangle().fill(Color.dmDivider).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(Color.dmDivider).frame(height: 1)
                }
                TimeSeriesShape(dots: model.dots, closes: true)
                    .fill(Color.dmAccent.opacity(0.14))
                TimeSeriesShape(dots: model.dots)
                    .stroke(Color.dmAccent, style: StrokeStyle(lineWidth: m.pt(1.5), lineCap: .round, lineJoin: .round))
            }
            .padding(.vertical, m.pt(2))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
        }
    }

    /// The whole range with its axes: a hover reads a point, a click pins it.
    /// The value axis spans what was drawn, as the small chart does.
    private func trend(_ history: [SparklinePoint]) -> some View {
        let points = history.map { PainelPoint($0.at, $0.value) }
        let values = points.map(\.v)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = Swift.max((high - low) * 0.1, Swift.abs(high) * 0.01, 1e-9)
        let axis = Self.axis(range)
        return PainelAreaTrend(
            points, domain: (low - pad)...(high + pad), axisUnit: axis.unit, axisEvery: axis.every,
            format: { NumberText.format($0, format: view.format, unit: nil) })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    static func axis(_ range: TimeSeriesRange) -> (unit: Calendar.Component, every: Int) {
        switch range {
        case .hour: return (.minute, 15)
        case .day: return (.hour, 6)
        case .week: return (.day, 1)
        }
    }

    /// Three 44 pt targets: Home also lives on a touch display.
    private var picker: some View {
        HStack(spacing: m.space.xs) {
            ForEach(TimeSeriesRange.allCases, id: \.self) { option in
                let isPicked = option == range
                Button {
                    picked = option
                } label: {
                    Text(verbatim: option.rawValue)
                        .font(.dm(12, weight: isPicked ? .semibold : .regular))
                        .foregroundStyle(isPicked ? Color.dmOnAccent : Color.dmRowText)
                        .frame(width: m.pt(ControlTileLayout.touchTarget), height: m.pt(ControlTileLayout.touchTarget))
                        .background(
                            isPicked ? Color.dmAccent : Color.dmHover,
                            in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous)
                                .strokeBorder(isPicked ? Color.dmInk.opacity(0.5) : Color.clear, lineWidth: 1)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "Last \(option.rawValue)"))
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
    }
}
