import Foundation

/// The views drawn with PainelKit (engine 1.10). Each one reads its data like
/// an older view, its family: the same fields, the same source and the same
/// history, so a board can switch a widget between them by changing the kind
/// only. A few add a field of their own (`extras`).
public enum PainelViews {
    public struct Kind: Equatable, Sendable {
        public let name: String
        /// The older view whose fields, data and history it shares.
        public let family: String
        public let title: String
        public let summary: String
        public let preset: String
        /// Fields beyond the family's.
        public let extras: [String: WidgetContract.FieldSpec]
        /// Draws its own card (icon, title, status), so the board gives it no
        /// card of its own.
        public let ownsCard: Bool

        init(
            _ name: String, family: String, title: String, summary: String, preset: String = "medium",
            extras: [String: WidgetContract.FieldSpec] = [:], ownsCard: Bool = false
        ) {
            self.name = name
            self.family = family
            self.title = title
            self.summary = summary
            self.preset = preset
            self.extras = extras
            self.ownsCard = ownsCard
        }
    }

    public static let prefix = "painel."

    // One value with its past, like a stat card.
    public static let deltaCard = "painel.delta-card"
    public static let metricCard = "painel.metric-card"
    public static let statusSpark = "painel.status-spark"
    // One value's history over a range, like a time series.
    public static let areaTrend = "painel.area-trend"
    public static let rangeTrend = "painel.range-trend"
    public static let barSeries = "painel.bar-series"
    public static let band = "painel.band"
    public static let brush = "painel.brush"
    public static let curve = "painel.curve"
    // One value against a goal, like a progress ring.
    public static let ring = "painel.ring"
    public static let ringStats = "painel.ring-stats"
    public static let meter = "painel.meter"
    // One value on a scale, like a gauge.
    public static let arcGauge = "painel.arc-gauge"
    // A list of named numbers, like a top list.
    public static let hbars = "painel.hbars"
    public static let donut = "painel.donut"
    public static let rings = "painel.rings"
    public static let breakdown = "painel.breakdown"
    public static let numericTable = "painel.numeric-table"
    // A list of named series: each item's value is a list of numbers.
    public static let lines = "painel.lines"
    public static let stream = "painel.stream"
    public static let columns = "painel.columns"
    public static let sparkTable = "painel.spark-table"
    // A list of named states, like a status grid.
    public static let statusHeader = "painel.status-header"
    public static let eventList = "painel.event-list"
    public static let pipelineList = "painel.pipeline-list"
    // A check's history, like an uptime bar.
    public static let uptimeRow = "painel.uptime-row"
    public static let providerCard = "painel.provider-card"
    public static let timelineStrip = "painel.timeline-strip"
    // Dated values, like a heatmap.
    public static let dayColumns = "painel.day-columns"
    // Controls.
    public static let actionTile = "painel.action-tile"
    public static let toggleTile = "painel.toggle-tile"

    private static let icon = WidgetContract.FieldSpec(type: "string")
    private static let itemText = WidgetContract.FieldSpec(type: "template")

    public static let all: [Kind] = [
        Kind(deltaCard, family: MetricViews.stat, title: "Delta card",
             summary: "A big number, how much it moved in the window, and its past under it.",
             extras: ["icon": icon], ownsCard: true),
        Kind(metricCard, family: MetricViews.stat, title: "Metric card",
             summary: "A big number with its change in the corner and its past as an area.",
             extras: ["icon": icon], ownsCard: true),
        Kind(statusSpark, family: MetricViews.stat, title: "Status spark",
             summary: "The value now and its recent past as bars, red where it crossed the warning."),
        Kind(areaTrend, family: MetricViews.timeseries, title: "Area trend",
             summary: "One value's history as an area with time and value axes.", preset: "large"),
        Kind(rangeTrend, family: MetricViews.timeseries, title: "Range trend",
             summary: "One value's history with a 1h · 24h · 7d picker and its high and low.", preset: "large"),
        Kind(barSeries, family: MetricViews.timeseries, title: "Bar series",
             summary: "One value's history as bars, coloured by the warning and critical lines.", preset: "large"),
        Kind(band, family: MetricViews.timeseries, title: "Band",
             summary: "The low and high of each stretch of the range, as a hatched band.", preset: "large"),
        Kind(brush, family: MetricViews.timeseries, title: "Brush",
             summary: "One value's history with a handle to pick a stretch and read its total.", preset: "large"),
        Kind(curve, family: MetricViews.timeseries, title: "Curve",
             summary: "One value's history as a smooth curve.", preset: "large"),
        Kind(ring, family: MetricViews.progress, title: "Ring",
             summary: "A small ring against the goal with the value beside it.", preset: "small"),
        Kind(ringStats, family: MetricViews.progress, title: "Ring with stats",
             summary: "A ring against the goal, its percent under it and the value and goal beside it."),
        Kind(meter, family: MetricViews.progress, title: "Meter",
             summary: "The value as a big number over a bar filled toward the goal.", preset: "small"),
        Kind(arcGauge, family: "gauge", title: "Arc gauge",
             summary: "A needle on an arc from min to max, the arc coloured by the warning and critical values."),
        Kind(hbars, family: MetricViews.top, title: "Bars",
             summary: "Each item as a horizontal bar with its number."),
        Kind(donut, family: MetricViews.top, title: "Donut",
             summary: "Each item's share of the total as a slice, with the total inside.", preset: "large"),
        Kind(rings, family: MetricViews.top, title: "Rings",
             summary: "Each item as a ring against the largest, one inside the other.", preset: "large"),
        Kind(breakdown, family: MetricViews.top, title: "Breakdown",
             summary: "Each item's share of the total as one split bar, with the shares under it."),
        Kind(numericTable, family: MetricViews.top, title: "Numeric table",
             summary: "Each item as a row with its number and its share of the total."),
        Kind(lines, family: MetricViews.top, title: "Lines",
             summary: "Each item's numbers as a line.", preset: "large",
             extras: ["labels": itemText]),
        Kind(stream, family: MetricViews.top, title: "Stream",
             summary: "Each item's numbers stacked as a stream.", preset: "large",
             extras: ["labels": itemText]),
        Kind(columns, family: MetricViews.top, title: "Columns",
             summary: "Each item's numbers as grouped columns, or one column per item.", preset: "large",
             extras: ["labels": itemText]),
        Kind(sparkTable, family: MetricViews.top, title: "Spark table",
             summary: "Each item as a row with its numbers as a small chart and the last one."),
        Kind(statusHeader, family: MetricViews.grid, title: "Status header",
             summary: "The worst state of the list in words, with how many items are in each state."),
        Kind(eventList, family: MetricViews.grid, title: "Event list",
             summary: "Each item as a line with its state, problems first.",
             extras: ["detail": itemText, "time": itemText]),
        Kind(pipelineList, family: MetricViews.grid, title: "Pipeline list",
             summary: "Each item as a run with its state: running, failed or passed.",
             extras: ["detail": itemText, "time": itemText]),
        Kind(uptimeRow, family: MetricViews.uptime, title: "Uptime row",
             summary: "The share of checks that were up, big, beside the strip of slices."),
        Kind(providerCard, family: MetricViews.uptime, title: "Provider card",
             summary: "A service's state now with the strip of its past checks under it.",
             extras: ["icon": icon], ownsCard: true),
        Kind(timelineStrip, family: MetricViews.uptime, title: "Timeline strip",
             summary: "The check's states over the window as one strip of coloured stretches."),
        Kind(dayColumns, family: MetricViews.heatmap, title: "Day columns",
             summary: "The last seven days as columns, each with its total.", preset: "wide"),
        Kind(actionTile, family: ControlViews.button, title: "Action tile",
             summary: "A large tile that runs a command and shows it running, done or failed.", preset: "small"),
        Kind(toggleTile, family: ControlViews.toggle, title: "Toggle tile",
             summary: "On or off in words with a switch, and switches it when pressed.", preset: "small"),
    ]

    private static let byName: [String: Kind] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    public static func kind(_ name: String) -> Kind? { byName[name] }
    public static func isPainel(_ name: String) -> Bool { byName[name] != nil }

    /// The older view a kind reads its data like; any other kind is its own.
    public static func family(of name: String) -> String { byName[name]?.family ?? name }

    public static func ownsCard(_ name: String) -> Bool { byName[name]?.ownsCard ?? false }

    /// The kinds that read their data like `family`, in catalog order.
    public static func kinds(in family: String) -> [Kind] { all.filter { $0.family == family } }

    /// Series kinds read each item's value as a list of numbers.
    public static func readsSeries(_ name: String) -> Bool {
        [lines, stream, columns, sparkTable].contains(name)
    }

    /// The contract's view specs with the PainelKit views added: each is its
    /// family's spec plus its own fields.
    public static func adding(to views: [String: WidgetContract.ViewSpec]) -> [String: WidgetContract.ViewSpec] {
        var all = views
        for kind in Self.all {
            guard let family = views[kind.family] else { continue }
            let fields = (family.fields ?? [:]).merging(kind.extras) { _, own in own }
            all[kind.name] = WidgetContract.ViewSpec(
                accepts: family.accepts, fields: fields, layouts: family.layouts, grows: false)
        }
        return all
    }
}
