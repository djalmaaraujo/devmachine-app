import DevmachineCore
import PainelKit
import SwiftUI

/// The `painel.*` views: each reads its data the way its family does
/// (`PainelViews`) and draws it with a PainelKit component, always inside
/// `.painelHosted(m)` so the component wears the theme being drawn.
struct PainelWidgetView: View {
    let view: WidgetView
    let title: String
    /// Nil for a view drawn from its history alone.
    let output: SourceOutput?
    var history: [SparklinePoint] = []
    var series: [String: [SparklinePoint]] = [:]
    let density: WidgetDensity
    var now = Date()
    var calendar = Calendar.current
    @Environment(\.dmMetrics) private var m

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .painelHosted(m)
    }

    @ViewBuilder
    private var content: some View {
        switch view.family {
        case MetricViews.stat: PainelStatKinds(view: view, title: title, output: output, history: history, density: density, now: now)
        case MetricViews.timeseries: PainelTrendKinds(view: view, series: series, now: now)
        case MetricViews.progress: PainelProgressKinds(view: view, output: output, density: density)
        case "gauge": PainelGaugeKind(view: view, output: output, density: density)
        case MetricViews.top:
            if PainelViews.readsSeries(view.kind) {
                PainelSeriesKinds(view: view, output: output, density: density)
            } else {
                PainelItemKinds(view: view, output: output, density: density)
            }
        case MetricViews.grid: PainelEventKinds(view: view, output: output, density: density)
        case MetricViews.uptime: PainelUptimeKinds(view: view, title: title, history: history, now: now)
        case MetricViews.heatmap: PainelDayKind(view: view, title: title, output: output, density: density, now: now, calendar: calendar)
        default: EmptyView()
        }
    }
}

/// What every PainelKit view shares: the number in the view's own format
/// and the status of a level.
enum PainelText {
    static func number(_ value: Double, _ view: WidgetView) -> String {
        NumberText.format(value, format: view.format, unit: view.unit)
    }

    static func format(_ view: WidgetView) -> (Double) -> String {
        { NumberText.format($0, format: view.format, unit: nil) }
    }

    static func missing(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(11))
            .foregroundStyle(Color.dmMuted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - One value with its past

private struct PainelStatKinds: View {
    let view: WidgetView
    let title: String
    let output: SourceOutput?
    let history: [SparklinePoint]
    let density: WidgetDensity
    let now: Date

    var body: some View {
        if let output {
            switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
            case let .success(value): kind(StatModel.make(value: value, history: history, view: view, now: now))
            case let .failure(error): ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }

    private var icon: String { ControlSymbol.name(view.icon, fallback: "chart.line.uptrend.xyaxis") }

    @ViewBuilder
    private func kind(_ model: StatModel) -> some View {
        let status = PainelBridge.status(model.level)
        switch view.kind {
        case PainelViews.deltaCard:
            PainelDeltaCard(
                icon: icon, title: title, meta: model.change.map { SpanText.short($0.span) }, value: model.number,
                unit: model.unit ?? "", status: status, delta: Self.delta(model, view), series: model.series)
        case PainelViews.metricCard:
            PainelMetricCard(icon: icon, title: title, value: model.number, unit: model.unit ?? "", status: status) {
                PainelCornerMetric(
                    model.change.map { SpanText.short($0.span) } ?? "change",
                    value: model.change.map { (Self.sign($0.trend)) + $0.amountText } ?? "–",
                    tone: model.change.map { MetricColor.tone($0.tone) })
            } content: {
                PainelSparkline(model.series).accessibilityHidden(true)
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                PainelBigValue(model.number, unit: model.unit ?? "", size: 2.2,
                               color: model.level == .ok ? nil : WidgetLevelColor.color(model.level), minimumScale: 0.4)
                PainelStatusSpark(model.series, status: status, threshold: view.warn)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    static func sign(_ trend: StatModel.Trend) -> String { trend == .up ? "+" : trend == .down ? "−" : "" }

    static func delta(_ model: StatModel, _ view: WidgetView) -> PainelDelta {
        guard let change = model.change else { return PainelDelta(change: 0, window: "") }
        return PainelDelta(
            change: change.amount, percent: change.percent, window: SpanText.short(change.span),
            upIsGood: view.good != .down, digits: abs(change.amount) >= 100 ? 0 : 2)
    }
}

// MARK: - One value's history over a range

private struct PainelTrendKinds: View {
    let view: WidgetView
    let series: [String: [SparklinePoint]]
    let now: Date

    private func points(_ range: TimeSeriesRange) -> [PainelPoint] {
        let start = now.addingTimeInterval(-range.seconds)
        return (series[range.rawValue] ?? [])
            .filter { $0.value.isFinite && $0.at >= start }
            .sorted { $0.at < $1.at }
            .map { PainelPoint($0.at, $0.value) }
    }

    var body: some View {
        let points = points(view.range)
        let axis = TimeSeriesWidgetView.axis(view.range)
        let format = PainelText.format(view)
        if view.kind != PainelViews.rangeTrend, points.count < 2 {
            PainelText.missing("Collecting history…")
        } else {
            GeometryReader { box in
                switch view.kind {
                case PainelViews.rangeTrend:
                    PainelRangeTrend(
                        TimeSeriesRange.allCases.map { range in
                            let a = TimeSeriesWidgetView.axis(range)
                            return PainelRange(range.rawValue, points: self.points(range), axisUnit: a.unit, axisEvery: a.every)
                        },
                        initial: TimeSeriesRange.allCases.firstIndex(of: view.range) ?? 0, unit: view.unit ?? "",
                        format: format)
                case PainelViews.barSeries:
                    PainelBarSeries(
                        points, baseline: .belowMin, axisUnit: axis.unit, axisEvery: axis.every, format: format,
                        tone: { PainelBridge.status(ThresholdLevel.of($0, warn: view.warn, crit: view.crit)) })
                case PainelViews.band:
                    let stretches = PainelBands.make(series[view.range.rawValue] ?? [], range: view.range, now: now)
                    PainelHatchedBand(
                        stretches.map { s in
                            PainelHatchedBand.Point(
                                PainelTime.label(s.start, range: view.range), high: s.high, low: s.low,
                                value: PainelText.number(s.last, view))
                        },
                        height: box.size.height, ticks: PainelScale.ticks(stretches.map(\.low) + stretches.map(\.high)),
                        format: format)
                case PainelViews.brush:
                    PainelBrush(
                        labels: points.map { PainelTime.label($0.t, range: view.range) }, values: points.map(\.v),
                        height: box.size.height, format: format)
                case PainelViews.curve:
                    let start = now.addingTimeInterval(-view.range.seconds)
                    PainelCurve(
                        points.map { CGPoint(x: $0.t.timeIntervalSince(start) / 60, y: $0.v) }, height: box.size.height,
                        xUnit: "min", yUnit: view.unit ?? "", dots: false, format: format)
                default:
                    let values = points.map(\.v)
                    let low = values.min() ?? 0, high = values.max() ?? 1
                    let pad = Swift.max((high - low) * 0.1, abs(high) * 0.02, 1e-9)
                    PainelAreaTrend(
                        points, domain: (low - pad)...(high + pad), axisUnit: axis.unit, axisEvery: axis.every, format: format)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: points.last.map { PainelText.number($0.v, view) } ?? ""))
        }
    }
}

enum PainelTime {
    static func label(_ date: Date, range: TimeSeriesRange) -> String {
        let style = Date.FormatStyle(date: range == .week ? .abbreviated : .omitted, time: range == .week ? .omitted : .shortened)
            .locale(Locale(identifier: "en_US_POSIX"))
        return date.formatted(style)
    }
}

enum PainelScale {
    /// Three round ticks that cover the values.
    static func ticks(_ values: [Double]) -> [Double] {
        guard let low = values.min(), let high = values.max() else { return [0, 1] }
        if high - low < 1e-9 { return [low - 1, low, low + 1] }
        let raw = (high - low) / 2
        let magnitude = pow(10, floor(log10(raw)))
        let step = [1, 2, 5, 10].map { $0 * magnitude }.first { $0 >= raw } ?? raw
        let first = floor(low / step) * step
        return (0...3).map { first + Double($0) * step }.filter { $0 <= high + step }
    }
}

// MARK: - One value against a goal, or on a scale

private struct PainelProgressKinds: View {
    let view: WidgetView
    let output: SourceOutput?
    let density: WidgetDensity

    var body: some View {
        if let output {
            switch Result(catching: { () -> (Double, Double, ProgressModel) in
                let value = try ValueExtraction.number(from: output, view: view)
                let goal = try ProgressModel.goal(from: output, view: view)
                return (value, goal, ProgressModel.make(value: value, goal: goal, view: view))
            }) {
            case let .success((value, goal, model)): kind(value: value, goal: goal, model)
            case let .failure(error): ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }

    @ViewBuilder
    private func kind(value: Double, goal: Double, _ model: ProgressModel) -> some View {
        let color = WidgetLevelColor.color(model.level == .neutral ? .ok : model.level)
        switch view.kind {
        case PainelViews.ring:
            GeometryReader { box in
                let side = Swift.min(box.size.height, box.size.width * 0.45)
                HStack(spacing: side * 0.2) {
                    PainelRing(value: model.fraction * 100, size: side, stroke: Swift.max(3, side * 0.1), color: color) {
                        Text(verbatim: model.percentText).font(.dm(11, weight: .semibold)).monospacedDigit()
                            .minimumScaleFactor(0.5).lineLimit(1).padding(side * 0.15)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        PainelBigValue(PainelText.number(value, view), size: 1.6, minimumScale: 0.4)
                        Text(verbatim: "of " + PainelText.number(goal, view)).font(.dm(10)).foregroundStyle(Color.dmMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        case PainelViews.ringStats:
            PainelRingStats(progress: model.fraction, caption: "of goal", color: color) {
                VStack(alignment: .leading, spacing: 6) {
                    PainelSideStat("Now", value: PainelText.number(value, view))
                    PainelSideStat("Goal", value: PainelText.number(goal, view))
                }
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                PainelBigValue(PainelText.number(value, view), size: 2, color: model.level == .ok ? nil : color, minimumScale: 0.4)
                PainelMeter(value: model.fraction * 100, height: 8, color: color, label: model.caption)
                Text(verbatim: model.caption).font(.dm(10)).foregroundStyle(Color.dmMuted).lineLimit(1)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }
}

private struct PainelGaugeKind: View {
    let view: WidgetView
    let output: SourceOutput?
    let density: WidgetDensity

    var body: some View {
        if let output {
            switch Result(catching: { try ValueExtraction.number(from: output, view: view) }) {
            case let .success(number):
                let model = GaugeModel(value: number, view: view)
                GaugeWidgetView.arc(view, model, color: WidgetLevelColor.color(model.level))
            case let .failure(error):
                ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }
}

// MARK: - Named numbers

private struct PainelItemKinds: View {
    let view: WidgetView
    let output: SourceOutput?
    let density: WidgetDensity

    var body: some View {
        if let output {
            switch Result(catching: { try TopModel.make(output: output, view: view) }) {
            case let .success(model) where model.rows.isEmpty: PainelText.missing("The list is empty.")
            case let .success(model): kind(model)
            case let .failure(error): ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }

    private func color(_ row: TopModel.Row) -> Color? {
        view.warn == nil && view.crit == nil ? nil : WidgetLevelColor.color(row.level)
    }

    @ViewBuilder
    private func kind(_ model: TopModel) -> some View {
        let total = model.rows.map(\.value).reduce(0, +)
        let format = PainelText.format(view)
        switch view.kind {
        case PainelViews.donut:
            GeometryReader { box in
                // A narrow card keeps the chart and leaves the legend out.
                let legend = box.size.width >= 240
                let side = Swift.min(box.size.width * (legend ? 0.5 : 1), box.size.height)
                HStack(spacing: 12) {
                    PainelDonut(model.rows.map { PainelSlice($0.name, $0.value, color: color($0)) }, size: side,
                                thickness: Swift.max(6, side * 0.12)) {
                        VStack(spacing: 0) {
                            Text(verbatim: PainelText.number(total, view)).font(.dm(13, weight: .semibold)).monospacedDigit()
                                .minimumScaleFactor(0.5).lineLimit(1)
                            Text(verbatim: "total").font(.dm(9)).foregroundStyle(Color.dmMuted)
                        }
                        .padding(side * 0.2)
                    }
                    if legend {
                        PainelLegend(model.rows.map { PainelLegend.Item($0.name, color: color($0), value: $0.text) }, stacked: true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case PainelViews.rings:
            GeometryReader { box in
                let legend = box.size.width >= 240
                let side = Swift.min(box.size.width * (legend ? 0.5 : 1), box.size.height)
                HStack(spacing: 12) {
                    PainelRings(model.rows.map { PainelRingItem($0.name, $0.fraction, color: color($0)) }, size: side,
                                stroke: Swift.max(4, side / CGFloat(Swift.max(3, model.rows.count * 3))), gap: 3)
                    if legend {
                        PainelLegend(model.rows.map { PainelLegend.Item($0.name, color: color($0), value: $0.text) }, stacked: true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case PainelViews.breakdown:
            PainelBreakdown(model.rows.map { PainelShare($0.name, value: $0.value, text: $0.text, color: color($0)) })
        case PainelViews.numericTable:
            PainelNumericTable(
                columns: [PainelColumn("Name", alignment: .leading), PainelColumn("Value"), PainelColumn("Share")],
                rows: model.rows.map { row in
                    PainelTableRow(
                        [row.name, row.text, total > 0 ? NumberText.format((row.value / total * 1000).rounded() / 10, format: .percent, unit: nil) : "–"],
                        tones: row.level == .ok || color(row) == nil ? [:] : [1: PainelBridge.status(row.level)])
                },
                footer: model.more > 0 ? "\(model.more) more" : nil)
        default:
            PainelHBars(
                model.rows.map { PainelBarRow($0.name, $0.value, color: color($0)) }, max: view.max, format: format)
        }
    }
}

private struct PainelSeriesKinds: View {
    let view: WidgetView
    let output: SourceOutput?
    let density: WidgetDensity

    var body: some View {
        if let output {
            switch Result(catching: { try PainelSeriesModel.make(output: output, view: view) }) {
            case let .success(model) where model.series.isEmpty: PainelText.missing("The list is empty.")
            case let .success(model): GeometryReader { box in kind(model, height: box.size.height) }
            case let .failure(error): ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }

    @ViewBuilder
    private func kind(_ model: PainelSeriesModel, height: CGFloat) -> some View {
        let format = PainelText.format(view)
        let series = model.series.map { PainelSeries($0.name, $0.values) }
        switch view.kind {
        case PainelViews.stream:
            PainelStream(labels: model.labels, series: series, height: height, every: Swift.max(1, model.labels.count / 6))
        case PainelViews.columns:
            if model.isOnePerItem {
                PainelColumns(
                    labels: model.series.map(\.name), series: [PainelSeries(view.unit ?? "", model.series.map { $0.values[0] })],
                    height: height, format: format)
            } else {
                PainelColumns(labels: model.labels, series: series, height: height,
                              every: Swift.max(1, model.labels.count / 6), format: format)
            }
        case PainelViews.sparkTable:
            PainelSparkTable(
                model.series.map { s in
                    PainelSparkRow(
                        name: s.name, status: PainelBridge.status(ThresholdLevel.of(s.values.last ?? 0, warn: view.warn, crit: view.crit)),
                        series: s.values, values: [s.values.last.map { PainelText.number($0, view) } ?? "–"])
                },
                nameTitle: "Name", sparkTitle: "Trend", columns: [PainelColumn("Last")], threshold: view.warn,
                sort: view.sort != .none)
        default:
            PainelLines(labels: model.labels, series: series, height: height, area: series.count == 1 ? .fade : .none,
                        every: Swift.max(1, model.labels.count / 6), format: format)
        }
    }
}

// MARK: - Named states

enum PainelRows {
    static let max = 50

    /// The row counts a list tries, most first; past `max` the "N more"
    /// line names the rest.
    static func counts(_ total: Int) -> [Int] {
        Array(Set([Swift.min(total, max), 8, 6, 4, 3, 2, 1].filter { $0 <= total })).sorted(by: >)
    }
}

private struct PainelEventKinds: View {
    let view: WidgetView
    let output: SourceOutput?
    let density: WidgetDensity

    var body: some View {
        if let output {
            switch Result(catching: { try PainelEventsModel.make(output: output, view: view) }) {
            case let .success(model): kind(model)
            case let .failure(error): ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }

    @ViewBuilder
    private func kind(_ model: PainelEventsModel) -> some View {
        switch view.kind {
        case PainelViews.statusHeader:
            PainelStatusHeader(
                status: PainelBridge.status(model.level), title: model.headline, subtitle: model.counts,
                legend: [
                    PainelLegendEntry(.ok, "\(model.ok) up"), PainelLegendEntry(.warn, "\(model.warn) warning"),
                    PainelLegendEntry(.crit, "\(model.down) down"),
                ])
        case PainelViews.pipelineList:
            Self.fitting(model.events) { events in
                PainelPipelineList(events.map { event in
                    PainelPipeline(
                        repo: event.name, branch: "", workflow: event.detail ?? "", state: Self.run(event), result: event.state,
                        age: event.time)
                })
            }
        default:
            Self.fitting(model.events) { events in
                PainelEventList(events.map { event in
                    PainelEvent(
                        id: String(event.id), status: PainelBridge.status(event.level), title: event.name,
                        detail: event.detail ?? (event.state == event.name ? nil : event.state), trailing: event.time)
                }, empty: "Nothing to show.")
            }
        }
    }

    /// As many rows as the frame holds, problems first, and a line naming
    /// how many more there are: the card draws in its frame, never scrolls.
    @ViewBuilder
    static func fitting(
        _ events: [PainelEventsModel.Event], @ViewBuilder _ list: @escaping ([PainelEventsModel.Event]) -> some View
    ) -> some View {
        let ordered = events.enumerated().sorted { a, b in
            let rank = { (level: WidgetLevel) in level == .bad ? 0 : level == .warn ? 1 : 2 }
            return rank(a.element.level) != rank(b.element.level) ? rank(a.element.level) < rank(b.element.level) : a.offset < b.offset
        }.map(\.element)
        let counts = PainelRows.counts(ordered.count)
        ViewThatFits(in: .vertical) {
            ForEach(counts, id: \.self) { count in
                VStack(alignment: .leading, spacing: 4) {
                    list(Array(ordered.prefix(count)))
                    if count < ordered.count {
                        Text(verbatim: "\(ordered.count - count) more").font(.dm(10)).foregroundStyle(Color.dmMuted)
                    }
                }
            }
            list(Array(ordered.prefix(1)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    static let runningWords: Set<String> = ["running", "in_progress", "in progress", "queued", "pending", "starting", "waiting"]

    static func run(_ event: PainelEventsModel.Event) -> PainelPipeline.State {
        if runningWords.contains(event.state.lowercased()) { return .running }
        switch event.level {
        case .bad: return .failed
        case .ok: return .passed
        default: return .other
        }
    }
}

// MARK: - A check's history

private struct PainelUptimeKinds: View {
    let view: WidgetView
    let title: String
    let history: [SparklinePoint]
    let now: Date

    var body: some View {
        let model = UptimeModel.make(history: history, view: view, now: now)
        let days = PainelUptimeDays(days: model.slices.map(PainelUptime.state))
        let words = PainelUptime.words(model, view: view)
        switch view.kind {
        case PainelViews.providerCard:
            let latest = model.slices.last { $0 != .empty }
            PainelProviderCard(
                name: title, icon: ControlSymbol.name(view.icon, fallback: "server.rack"),
                status: latest.map(PainelUptime.status) ?? .unknown,
                statusText: latest == nil ? "No checks yet" : nil, days: model.samples > 0 ? days : nil,
                source: model.percentText + " up " + model.coverage, words: words)
        case PainelViews.timelineStrip:
            VStack(alignment: .leading, spacing: 6) {
                PainelBigValue(model.percentText, size: 1.6, minimumScale: 0.5)
                PainelTimelineStrip(
                    PainelUptime.segments(model, view: view),
                    colors: [Color.dmMuted.opacity(0.25), WidgetLevelColor.color(.ok), WidgetLevelColor.color(.warn),
                             WidgetLevelColor.color(.bad)],
                    labels: false)
                Text(verbatim: model.coverage).font(.dm(10)).foregroundStyle(Color.dmMuted)
            }
        default:
            if let percent = model.percent, model.samples > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    PainelUptimeRow(percent: percent, days: days, target: 99.9)
                    Text(verbatim: model.coverage).font(.dm(10)).foregroundStyle(Color.dmMuted)
                }
            } else {
                PainelText.missing("No checks yet")
            }
        }
    }
}

enum PainelUptime {
    static func state(_ slice: UptimeModel.Slice) -> PainelDayState {
        switch slice {
        case .empty: return .unknown
        case .ok: return .clear
        case .warn: return .minor
        case .down: return .major
        }
    }

    static func status(_ slice: UptimeModel.Slice) -> PainelStatus {
        switch slice {
        case .empty: return .unknown
        case .ok: return .ok
        case .warn: return .warn
        case .down: return .crit
        }
    }

    static func words(_ model: UptimeModel, view: WidgetView) -> PainelStripWords {
        let bucket = view.windowSeconds / Double(view.sliceCount)
        return PainelStripWords(
            ago: { back in back == 0 ? "Now" : SpanText.short(Double(back) * bucket) + " ago" },
            span: model.coverage,
            incidents: { count in "\(count) \(count == 1 ? "slice" : "slices") with problems" })
    }

    /// Runs of slices in the same state, one segment each: 0 no checks, 1
    /// up, 2 warning, 3 down.
    static func segments(_ model: UptimeModel, view: WidgetView) -> [PainelSegment] {
        let bucket = view.windowSeconds / Double(view.sliceCount)
        var out: [PainelSegment] = []
        for detail in model.details {
            let category: Int = switch detail.slice {
            case .empty: 0
            case .ok: 1
            case .warn: 2
            case .down: 3
            }
            let end = detail.start.addingTimeInterval(bucket)
            if let last = out.last, last.category == category {
                out[out.count - 1] = PainelSegment(start: last.start, end: end, category: category)
            } else {
                out.append(PainelSegment(start: detail.start, end: end, category: category))
            }
        }
        return out
    }
}

// MARK: - Dated values

private struct PainelDayKind: View {
    let view: WidgetView
    let title: String
    let output: SourceOutput?
    let density: WidgetDensity
    let now: Date
    let calendar: Calendar

    var body: some View {
        if let output {
            switch Result(catching: { try HeatmapData.read(output: output, view: view, calendar: calendar) }) {
            case let .success(data): columns(PainelDayTotals.make(data, calendar: calendar, now: now))
            case let .failure(error): ValueErrorText(error: error, density: density)
            }
        } else {
            PainelText.missing("Waiting for the first answer…")
        }
    }

    private func columns(_ totals: PainelDayTotals) -> some View {
        let weekday = Date.FormatStyle().weekday(.abbreviated).locale(Locale(identifier: "en_US_POSIX"))
        let sum = totals.days.map(\.total).reduce(0, +)
        return PainelDayColumns(
            days: totals.days.enumerated().map { index, day in
                PainelDayHeader(day.start.formatted(weekday), sub: String(calendar.component(.day, from: day.start)),
                                isCurrent: index == totals.days.count - 1)
            },
            rows: [
                PainelDayRow(
                    icon: "calendar", title: title, value: PainelText.number(sum, view), caption: "7 days",
                    cells: totals.days.map { PainelDayCell($0.total, text: PainelText.number($0.total, view)) }),
            ])
    }
}
