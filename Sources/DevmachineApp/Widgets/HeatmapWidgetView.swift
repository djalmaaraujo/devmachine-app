import DevmachineCore
import PainelKit
import SwiftUI

/// Activity by day, or by hour in a wide frame. The legend gives the
/// scale, and a press on a cell, or a finger slid across the cells, puts
/// that cell's date and value where the legend is: nothing needs a hover.
struct HeatmapWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    var calendar = Calendar.current
    var now = Date()
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try HeatmapData.read(output: output, view: view, calendar: calendar) }) {
        case let .success(data):
            if data.items.isEmpty, data.skipped > 0 {
                SourceErrorView(
                    state: DMErrorState(
                        title: "No item could be read",
                        message: "None of the \(data.skipped) items has a date this view reads, such as 2026-03-01, and a number."),
                    density: density)
            } else {
                GeometryReader { proxy in
                    let layout = HeatmapLayout.plan(
                        width: Double(m.base(proxy.size.width)), height: Double(m.base(proxy.size.height)),
                        hasTimes: data.hasTimes)
                    content(HeatmapModel.make(data, layout: layout, calendar: calendar, now: now), layout)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                }
            }
        case let .failure(error):
            SourceErrorView(state: SourceErrorPresentation.state(title: "This heatmap cannot be shown", error: error), density: density)
        }
    }

    /// PainelKit's heatmap, its cells stretched to the frame: a row per
    /// weekday, a column per week (or per hour in a wide frame). A press on
    /// a cell outlines it; hovering names its day and value.
    private func content(_ model: HeatmapModel, _ layout: HeatmapLayout) -> some View {
        let rows = (0..<model.rows).map { row in
            PainelHeatmap.Row(
                layout.labelWidth > 0 && layout.cellHeight >= 12 ? model.rowLabel(row, calendar: calendar) : "",
                (0..<model.columns).map { column in
                    guard let cell = model.cell(column: column, row: row), !cell.isFuture else { return 0 }
                    return cell.value
                })
        }
        return PainelHeatmap(
            columns: Self.columnLabels(model), rows: rows, gap: m.pt(HeatmapLayout.gap) * 2, less: "0",
            more: NumberText.format(model.peak, format: view.format, unit: view.unit), square: false,
            legend: layout.showsLegend)
            .painelHosted(m)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: Self.spoken(model, view: view)))
    }

    /// Every sixth hour in a wide frame; the days need no column names.
    static func columnLabels(_ model: HeatmapModel) -> [String] {
        guard model.mode == .hours else { return Array(repeating: "", count: model.columns) }
        return (0..<model.columns).map { $0 % 6 == 0 ? String($0) : "" }
    }

    static func spoken(_ model: HeatmapModel, view: WidgetView) -> String {
        let what = model.mode == .hours ? "the last 7 days by hour" : "\(model.cells.filter { !$0.isFuture }.count) days"
        let active = model.cells.filter { $0.level > 0 }.count
        return "\(what), \(active) with activity, the highest \(NumberText.format(model.peak, format: view.format, unit: view.unit))"
    }
}
