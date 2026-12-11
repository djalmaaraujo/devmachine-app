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

    /// What fills a ring or a bar: the accent while nothing judges it.
    static func fill(_ level: WidgetLevel) -> Color {
        level == .neutral ? Color.dmAccent : WidgetLevelColor.color(level)
    }

    /// An empty slice is the track colour: no check, so nothing to say.
    static func slice(_ slice: UptimeModel.Slice) -> Color {
        switch slice {
        case .ok: return Color.dmSuccess
        case .warn: return Color.dmWarning
        case .down: return Color.dmDanger
        case .empty: return Color.dmDivider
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
                content(model, StatLayout.of(width: m.base(proxy.size.width), height: m.base(proxy.size.height)))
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

/// A value against a goal: a ring with the percent in the middle.
struct ProgressWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try Self.model(output: output, view: view) }) {
        case let .success(model):
            GeometryReader { proxy in
                content(model, ProgressLayout.of(width: m.base(proxy.size.width), height: m.base(proxy.size.height)))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(model.percentText), \(model.caption)"))
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }

    static func model(output: SourceOutput, view: WidgetView) throws -> ProgressModel {
        ProgressModel.make(
            value: try ValueExtraction.number(from: output, view: view),
            goal: try ProgressModel.goal(from: output, view: view), view: view)
    }

    @ViewBuilder
    private func content(_ model: ProgressModel, _ layout: ProgressLayout) -> some View {
        switch layout {
        case .bar:
            HStack(spacing: m.space.sm) {
                Text(verbatim: model.percentText)
                    .font(.dm(15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                DMProgressBar(
                    done: Int((model.fraction * 100).rounded()), total: 100, fillColor: MetricColor.fill(model.level),
                    barHeight: 6, cornerRadius: 3)
            }
        case let .ring(side, captionBeside, captionInside):
            HStack(spacing: m.space.md) {
                ring(model, side: m.pt(side), caption: captionInside)
                if captionBeside {
                    Text(verbatim: model.caption)
                        .font(.dm(12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func ring(_ model: ProgressModel, side: CGFloat, caption: Bool) -> some View {
        let line = max(m.pt(5), side * 0.09)
        return ZStack {
            Circle()
                .stroke(Color.dmDivider, lineWidth: line)
            Circle()
                .trim(from: 0, to: model.fraction)
                .stroke(MetricColor.fill(model.level), style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(verbatim: model.percentText)
                    .font(.dm(Double(m.base(side)) * 0.24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmInk)
                if caption {
                    Text(verbatim: model.caption)
                        .font(.dm(11))
                        .monospacedDigit()
                        .foregroundStyle(Color.dmMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(.horizontal, line * 1.6)
        }
        .padding(line / 2)
        .frame(width: side, height: side)
    }
}

/// The share of checks that were up, over a strip of slices. It draws from
/// the history alone, so a check that failed still shows as a red slice.
struct UptimeWidgetView: View {
    let view: WidgetView
    let history: [SparklinePoint]
    var hugs = false
    var now = Date()
    @State private var selected: Int?
    @State private var stripWidth: CGFloat = 0
    @Environment(\.dmMetrics) private var m

    static let stripHeight: Double = 24
    static let rowMaximum: Double = 44

    var body: some View {
        let model = UptimeModel.make(history: history, view: view, now: now)
        Group {
            if hugs {
                stacked(model, stripHeight: m.pt(Self.stripHeight))
            } else {
                GeometryReader { proxy in
                    if m.base(proxy.size.height) < Self.rowMaximum {
                        HStack(spacing: m.space.sm) {
                            percent(model, size: 15)
                            strip(model).frame(height: min(proxy.size.height, m.pt(Self.stripHeight)))
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    } else {
                        stacked(model, stripHeight: m.pt(Self.stripHeight))
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.spoken(model)))
    }

    static func spoken(_ model: UptimeModel) -> String {
        guard model.samples > 0 else { return model.coverage }
        return "\(model.percentText) up \(model.coverage)"
    }

    private func stacked(_ model: UptimeModel, stripHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.xs) {
                percent(model, size: 22)
                if model.samples > 0 {
                    Text(verbatim: "up").font(.dm(11, weight: .medium)).foregroundStyle(Color.dmMuted)
                }
                Spacer(minLength: m.space.xs)
                Text(verbatim: selected.flatMap { model.caption(for: $0, now: now) } ?? model.coverage)
                    .font(.dm(11))
                    .monospacedDigit()
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            strip(model).frame(height: stripHeight)
        }
    }

    private func percent(_ model: UptimeModel, size: Double) -> some View {
        Text(verbatim: model.percentText)
            .font(.dm(size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.dmInk)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    /// One bar per slice. A slice that was not all up is shorter as well as
    /// another colour, and a press on one names it in the line above.
    private func strip(_ model: UptimeModel) -> some View {
        let slices = model.slices
        let revision = m.themeRevision
        return Canvas { context, size in
            _ = revision
            let width = UptimeStrip.sliceWidth(width: size.width, count: slices.count)
            let step = width + UptimeStrip.gap(width: size.width, count: slices.count)
            for (index, slice) in slices.enumerated() {
                let height = size.height * Self.share(slice)
                let rect = CGRect(x: CGFloat(index) * step, y: size.height - height, width: max(1, width), height: height)
                let color = MetricColor.slice(slice).opacity(selected == nil || selected == index ? 1 : 0.45)
                context.fill(Path(roundedRect: rect, cornerRadius: min(2, width / 2)), with: .color(color))
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stripWidth = $0 }
        .contentShape(Rectangle())
        .onTapGesture { point in
            let index = UptimeStrip.index(at: point.x, width: stripWidth, count: slices.count)
            selected = index == selected ? nil : index
        }
    }

    /// How tall a slice stands, so the strip reads without its colours.
    static func share(_ slice: UptimeModel.Slice) -> CGFloat {
        switch slice {
        case .ok: return 1
        case .warn: return 0.7
        case .down: return 0.45
        case .empty: return 0.2
        }
    }
}

/// One coloured cell per item, with how many are up, a warning or down. A
/// press on a cell names it in the line above; wide cells carry the name.
struct StatusGridWidgetView: View {
    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    @State private var selected: Int?
    @Environment(\.dmMetrics) private var m

    static let countsHeight: Double = 16
    static let rowMaximum: Double = 44

    var body: some View {
        switch Result(catching: { try StatusGridModel.make(output: output, view: view) }) {
        case let .success(model):
            GeometryReader { proxy in
                content(model, width: m.base(proxy.size.width), height: m.base(proxy.size.height))
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: model.spoken))
        case let .failure(error):
            ValueErrorText(error: error, density: density)
        }
    }

    @ViewBuilder
    private func content(_ model: StatusGridModel, width: Double, height: Double) -> some View {
        if model.cells.isEmpty {
            Text(verbatim: "No items").font(.dm(11)).foregroundStyle(Color.dmMuted)
        } else if height < Self.rowMaximum {
            HStack(spacing: m.space.sm) {
                let counts = min(model.countsWidth, width)
                summary(model).frame(width: m.pt(counts), alignment: .leading)
                cells(model, StatusGridLayout.of(
                    count: model.cells.count, width: width - counts - Double(DMSpace.sm), height: height))
            }
        } else {
            VStack(alignment: .leading, spacing: m.space.xs) {
                summary(model).frame(height: m.pt(Self.countsHeight))
                cells(model, StatusGridLayout.of(
                    count: model.cells.count, width: width, height: height - Self.countsHeight - Double(DMSpace.xs)))
            }
        }
    }

    /// The counts, or the pressed cell's name and state in their place.
    @ViewBuilder
    private func summary(_ model: StatusGridModel) -> some View {
        if let cell = model.cells.first(where: { $0.id == selected }) {
            HStack(spacing: m.space.xxs) {
                Image(systemName: Self.symbol(cell.level)).foregroundStyle(WidgetLevelColor.color(cell.level))
                Text(verbatim: cell.spoken).foregroundStyle(Color.dmRowText)
            }
            .font(.dm(11, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } else {
            HStack(spacing: m.space.sm) {
                count(model.ok, .ok)
                count(model.warn, .warn)
                count(model.down, .bad)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

    private func count(_ number: Int, _ level: WidgetLevel) -> some View {
        HStack(spacing: m.pt(2)) {
            Image(systemName: Self.symbol(level))
                .foregroundStyle(number > 0 ? WidgetLevelColor.color(level) : Color.dmMuted)
            Text(verbatim: String(number))
                .monospacedDigit()
                .foregroundStyle(number > 0 ? Color.dmInk : Color.dmMuted)
        }
        .font(.dm(11, weight: .semibold))
    }

    /// A shape per level, so the counts read without their colours.
    static func symbol(_ level: WidgetLevel) -> String {
        switch level {
        case .ok: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .bad, .neutral: return "xmark.octagon.fill"
        }
    }

    /// How wide a full row is drawn: what must never be more than the box
    /// the layout was made for.
    static func rowWidth(_ layout: StatusGridLayout, _ m: DMMetrics) -> CGFloat {
        let columns = CGFloat(max(1, layout.columns))
        return columns * m.fit(layout.cellWidth) + (columns - 1) * m.fit(layout.gap)
    }

    private func cells(_ model: StatusGridModel, _ layout: StatusGridLayout) -> some View {
        let drawn = Array(model.cells.prefix(layout.shown))
        let columns = max(1, layout.columns)
        return VStack(alignment: .leading, spacing: m.pt(layout.gap)) {
            ForEach(0..<max(0, layout.rows), id: \.self) { row in
                HStack(spacing: m.fit(layout.gap)) {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = row * columns + column
                        if index < drawn.count {
                            cell(drawn[index], layout)
                        } else if index == drawn.count, layout.more > 0 {
                            more(layout)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ cell: StatusGridModel.Cell, _ layout: StatusGridLayout) -> some View {
        let color = WidgetLevelColor.color(cell.level)
        let radius = min(m.pt(6), m.pt(layout.cellHeight) / 3)
        let isSelected = selected == cell.id
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: radius)
                .fill(color.opacity(layout.named ? 0.18 : selected == nil || isSelected ? 1 : 0.45))
            if layout.named {
                HStack(spacing: m.space.xs) {
                    Image(systemName: Self.symbol(cell.level)).font(.dm(10)).foregroundStyle(color)
                    Text(verbatim: cell.name)
                        .font(.dm(11, weight: .medium))
                        .foregroundStyle(Color.dmRowText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, m.space.sm)
            }
            if isSelected {
                RoundedRectangle(cornerRadius: radius).strokeBorder(Color.dmInk, lineWidth: m.pt(1.5))
            }
        }
        .frame(width: m.fit(layout.cellWidth), height: m.pt(layout.cellHeight))
        .contentShape(Rectangle())
        .onTapGesture { selected = isSelected ? nil : cell.id }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: cell.spoken))
    }

    private func more(_ layout: StatusGridLayout) -> some View {
        Text(verbatim: "+\(layout.more)")
            .font(.dm(8, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Color.dmMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: m.fit(layout.moreWidth), height: m.pt(layout.cellHeight), alignment: .leading)
            .accessibilityLabel(Text(verbatim: "\(layout.more) more"))
    }
}

/// The items of a list by their number, each with a bar as long as its
/// share of the largest. It hugs its rows; in a box it draws the rows that
/// fit and counts the rest.
struct TopWidgetView: View {
    static let rowHeight: CGFloat = 30

    let view: WidgetView
    let output: SourceOutput
    let density: WidgetDensity
    var hugs = false
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try TopModel.make(output: output, view: view) }) {
        case let .success(model) where model.rows.isEmpty:
            Text(verbatim: "No items").font(.dm(11)).foregroundStyle(Color.dmMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .success(model):
            if hugs {
                rows(model, fit: (model.rows.count, 0), bars: true)
            } else {
                GeometryReader { proxy in
                    let bars = proxy.size.height >= m.pt(Self.rowHeight)
                    rows(model, fit: SourceWidgetLayout.listFit(
                        count: model.rows.count, height: proxy.size.height, rowHeight: m.pt(Self.rowHeight)), bars: bars)
                }
            }
        case let .failure(error):
            SourceErrorView(state: SourceErrorPresentation.state(title: "This list cannot be shown", error: error), density: density)
        }
    }

    private func rows(_ model: TopModel, fit: (rows: Int, more: Int), bars: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.rows.prefix(fit.rows)) { row in
                self.row(row, bars: bars)
            }
            if fit.more > 0 {
                Text(verbatim: "+\(fit.more) more")
                    .font(.dm(10))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ row: TopModel.Row, bars: Bool) -> some View {
        VStack(alignment: .leading, spacing: m.pt(3)) {
            HStack(spacing: m.space.sm) {
                Text(verbatim: row.name)
                    .font(.dm(11, weight: .medium))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: m.space.xs)
                Text(verbatim: row.text)
                    .font(.dm(11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(MetricColor.number(row.level))
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if bars {
                DMProgressBar(
                    done: Int((row.fraction * 1000).rounded()), total: 1000, fillColor: MetricColor.fill(row.level),
                    barHeight: 4, cornerRadius: 2)
            }
        }
        .frame(height: bars ? m.pt(Self.rowHeight) : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(row.name): \(row.text)"))
    }
}
