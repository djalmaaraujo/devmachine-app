import DevmachineCore
import SwiftUI

/// Every cell of one level as one path, so a year of days is five shapes
/// to fill, not 371 views.
struct HeatmapCellsShape: Shape {
    let cells: [HeatmapModel.Cell]
    let layout: HeatmapLayout
    /// Points per board point: the text size.
    let scale: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for cell in cells {
            path.addRoundedRect(in: Self.frame(of: cell, layout: layout, scale: scale).offsetBy(dx: rect.minX, dy: rect.minY),
                                cornerSize: CGSize(width: radius, height: radius))
        }
        return path
    }

    static func frame(of cell: HeatmapModel.Cell, layout: HeatmapLayout, scale: CGFloat) -> CGRect {
        CGRect(
            x: (layout.labelWidth + Double(cell.column) * (layout.cellWidth + HeatmapLayout.gap)) * scale,
            y: Double(cell.row) * (layout.cellHeight + HeatmapLayout.gap) * scale,
            width: layout.cellWidth * scale, height: layout.cellHeight * scale)
    }
}

enum HeatmapColor {
    /// Nothing is a faint cell; the rest is the accent, stronger by level.
    static func level(_ level: Int) -> Color {
        switch level {
        case ...0: return Color.dmInk.opacity(0.08)
        case 1: return Color.dmAccent.opacity(0.3)
        case 2: return Color.dmAccent.opacity(0.52)
        case 3: return Color.dmAccent.opacity(0.76)
        default: return Color.dmAccent
        }
    }
}

/// Activity by day, or by hour in a wide frame. The legend gives the
/// scale, and a press on a cell, or a finger slid across the cells, puts
/// that cell's date and value where the legend is: nothing needs a hover.
struct HeatmapWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    var calendar = Calendar.current
    var now = Date()
    @State private var selected: Date?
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
                        width: Double(proxy.size.width / m.pt(1)), height: Double(proxy.size.height / m.pt(1)),
                        hasTimes: data.hasTimes)
                    content(HeatmapModel.make(data, layout: layout, calendar: calendar, now: now), layout)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                }
            }
        case let .failure(error):
            SourceErrorView(state: SourceErrorPresentation.state(title: "This heatmap cannot be shown", error: error), density: density)
        }
    }

    private func content(_ model: HeatmapModel, _ layout: HeatmapLayout) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            grid(model, layout)
            if layout.showsLegend {
                Spacer(minLength: 0)
                legend(model)
                    .frame(height: m.pt(HeatmapLayout.legendHeight - 4))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.spoken(model, view: view)))
    }

    static func spoken(_ model: HeatmapModel, view: WidgetView) -> String {
        let what = model.mode == .hours ? "the last 7 days by hour" : "\(model.cells.filter { !$0.isFuture }.count) days"
        let active = model.cells.filter { $0.level > 0 }.count
        return "\(what), \(active) with activity, the highest \(NumberText.format(model.peak, format: view.format, unit: view.unit))"
    }

    private func grid(_ model: HeatmapModel, _ layout: HeatmapLayout) -> some View {
        let scale = m.pt(1)
        let radius = m.pt(2)
        let picked = selected.flatMap { date in model.cells.first { $0.start == date } }
        return ZStack(alignment: .topLeading) {
            ForEach(0...HeatmapModel.levels, id: \.self) { level in
                HeatmapCellsShape(
                    cells: model.cells.filter { $0.level == level && !$0.isFuture }, layout: layout, scale: scale, radius: radius)
                    .fill(HeatmapColor.level(level))
            }
            if let picked {
                // The cell being read is outlined: a mark that is not its colour.
                HeatmapCellsShape(cells: [picked], layout: layout, scale: scale, radius: radius)
                    .stroke(Color.dmInk, lineWidth: m.pt(1.5))
            }
            if layout.labelWidth > 0 {
                VStack(alignment: .leading, spacing: m.pt(HeatmapLayout.gap)) {
                    ForEach(0..<model.rows, id: \.self) { row in
                        Text(verbatim: model.rowLabel(row, calendar: calendar))
                            .font(.dm(min(10, layout.cellHeight)))
                            .foregroundStyle(Color.dmMuted)
                            .lineLimit(1)
                            .frame(width: m.pt(layout.labelWidth - 4), height: m.pt(layout.cellHeight), alignment: .leading)
                    }
                }
            }
        }
        .frame(width: m.pt(layout.gridWidth), height: m.pt(layout.gridHeight), alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    guard let place = layout.cell(atX: Double(drag.location.x / scale), y: Double(drag.location.y / scale)),
                          let cell = model.cell(column: place.column, row: place.row)
                    else { return }
                    if selected != cell.start { selected = cell.start }
                })
    }

    private func legend(_ model: HeatmapModel) -> some View {
        let picked = selected.flatMap { date in model.cells.first { $0.start == date } }
        return HStack(spacing: m.space.sm) {
            if let picked {
                Text(verbatim: model.caption(picked, view: view, calendar: calendar))
                    .font(.dm(10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            } else {
                Text(verbatim: "0")
                HStack(spacing: m.pt(HeatmapLayout.gap)) {
                    ForEach(0...HeatmapModel.levels, id: \.self) { level in
                        RoundedRectangle(cornerRadius: m.pt(2))
                            .fill(HeatmapColor.level(level))
                            .frame(width: m.pt(HeatmapLayout.smallest), height: m.pt(HeatmapLayout.smallest))
                    }
                }
                Text(verbatim: NumberText.format(model.peak, format: view.format, unit: view.unit))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if model.skipped > 0 {
                    Text(verbatim: "\(model.skipped) not read")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .font(.dm(10))
        .monospacedDigit()
        .foregroundStyle(Color.dmMuted)
    }
}
