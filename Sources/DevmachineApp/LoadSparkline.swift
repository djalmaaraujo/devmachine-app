import SwiftUI
import Charts

/// A machine's load as a line over a fading fill, with no axes: the shape of
/// the last readings, the newest marked with a dot.
struct LoadSparkline: View {
    let points: [Double]
    let tint: Color
    @Environment(\.dmMetrics) private var m

    var body: some View {
        // Room above the highest point and under the lowest, so a flat load
        // draws as a line across the middle and not along an edge.
        let bottom = (points.min() ?? 0) * 0.6
        let top = max((points.max() ?? 1) * 1.18, bottom + 0.01)
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { index, value in
                AreaMark(x: .value("Reading", index), yStart: .value("Base", bottom), yEnd: .value("Load", value))
                    .foregroundStyle(LinearGradient(
                        colors: [tint.opacity(0.22), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Reading", index), y: .value("Load", value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: m.pt(1.5), lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = points.last {
                PointMark(x: .value("Reading", points.count - 1), y: .value("Load", last))
                    .foregroundStyle(tint)
                    .symbolSize(m.pt(5) * m.pt(5))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: bottom...top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Load over the last readings")
        .accessibilityValue(points.last.map { String(format: "%.2f", $0) } ?? "")
    }
}
