import XCTest
@testable import DevmachineCore

final class PainelViewsTests: XCTestCase {
    private func command(_ parse: ParseMode) -> WidgetSource {
        .command(CommandSource(run: "x", script: nil, args: [], shell: false, target: .local, every: .interval(60),
                               timeout: 30, mode: .poll, keep: 200, parse: parse))
    }

    private func read(_ fields: [String: WidgetValue], _ parse: ParseMode = .json) throws -> WidgetView {
        try WidgetViewReader.read(.object(fields), source: command(parse), sourceWritesParse: true, scope: .inline(contextKeys: []))
    }

    func testEveryPainelViewTakesItsFamilysFieldsAndDoesNotGrow() throws {
        let contract = WidgetContract.current
        XCTAssertFalse(PainelViews.all.isEmpty)
        for kind in PainelViews.all {
            let view = try XCTUnwrap(contract.views[kind.name], kind.name)
            let family = try XCTUnwrap(contract.views[kind.family], kind.family)
            XCTAssertEqual(view.accepts, family.accepts, kind.name)
            for key in family.fields?.keys.sorted() ?? [] {
                XCTAssertNotNil(view.fields?[key], "\(kind.name) lacks \(kind.family).\(key)")
            }
            for key in kind.extras.keys { XCTAssertNotNil(view.fields?[key], "\(kind.name).\(key)") }
            XCTAssertFalse(contract.viewGrows(kind.name), kind.name)
            XCTAssertEqual(PainelViews.family(of: kind.name), kind.family)
            XCTAssertTrue(kind.name.hasPrefix("painel."), kind.name)
        }
        XCTAssertEqual(PainelViews.family(of: "top"), "top")
        XCTAssertFalse(PainelViews.isPainel("top"))
        XCTAssertEqual(Set(PainelViews.all.map(\.name)).count, PainelViews.all.count)
    }

    func testAPainelViewReadsLikeItsFamily() throws {
        let donut = try read([
            "kind": .string("painel.donut"), "items": .string("{{json.processes}}"),
            "name": .string("{{item.command}}"), "value": .string("{{item.cpu}}"), "limit": .int(5),
        ])
        XCTAssertEqual(donut.family, "top")
        XCTAssertEqual(donut.value, "{{item.cpu}}")
        XCTAssertEqual(donut.limit, 5)
        XCTAssertThrowsError(try read(["kind": .string("painel.donut"), "labels": .string("{{json.hours}}")]))
    }

    func testTheSeriesViewsReadTheirLabelsAsOneList() throws {
        let value: [String: WidgetValue] = ["value": .string("{{item.points}}")]
        let lines = try read(value.merging(["kind": .string("painel.lines"), "labels": .string("{{json.hours}}")]) { $1 })
        XCTAssertEqual(lines.labels, "{{json.hours}}")
        XCTAssertThrowsError(try read(value.merging(["kind": .string("painel.lines"), "labels": .string("hours")]) { $1 }))
        XCTAssertThrowsError(try read(["kind": .string("painel.lines"), "labels": .string("{{json.hours}}")], .text))
    }

    func testTheEventViewsReadADetailAndATimePerItem() throws {
        let events = try read([
            "kind": .string("painel.event-list"), "detail": .string("{{item.note}}"), "time": .string("{{item.at}}"),
        ])
        XCTAssertEqual(events.detailTemplate, "{{item.note}}")
        XCTAssertEqual(events.timeTemplate, "{{item.at}}")
        XCTAssertEqual(events.family, "grid")
    }

    func testOnlyTheCardKindsOwnTheirCard() {
        XCTAssertEqual(
            Set(PainelViews.all.filter(\.ownsCard).map(\.name)),
            ["painel.delta-card", "painel.metric-card", "painel.provider-card"])
        XCTAssertTrue(PainelViews.ownsCard("painel.metric-card"))
        XCTAssertFalse(PainelViews.ownsCard("stat"))
    }

    func testTheControlAndMetricRulesFollowTheFamily() {
        XCTAssertTrue(ControlViews.isControl(PainelViews.actionTile))
        XCTAssertTrue(ControlViews.isControl(PainelViews.toggleTile))
        XCTAssertTrue(MetricViews.isMetric("painel.area-trend"))
        XCTAssertFalse(ControlViews.isControl("painel.donut"))
    }
}

final class PainelDataTests: XCTestCase {
    private func top(_ change: (inout WidgetView) -> Void = { _ in }) -> WidgetView {
        var view = WidgetView(kind: "painel.lines")
        view.value = "{{item.value}}"
        change(&view)
        return view
    }

    func testEachItemIsASeriesAndTheLabelsComeFromTheJSON() throws {
        let output = SourceOutput.json(.object([
            "hours": .list([.string("09"), .string("10"), .string("11")]),
            "hosts": .list([
                .object(["name": .string("alpha"), "value": .list([.int(1), .int(2), .int(3)])]),
                .object(["name": .string("beta"), "value": .list([.int(4), .double(5.5)])]),
                .object(["name": .string("gamma"), "value": .string("none")]),
            ]),
        ]))
        let model = try PainelSeriesModel.make(output: output, view: top {
            $0.items = "{{json.hosts}}"
            $0.labels = "{{json.hours}}"
        })
        XCTAssertEqual(model.series.map(\.name), ["alpha", "beta"])
        XCTAssertEqual(model.series[1].values, [4, 5.5])
        XCTAssertEqual(model.labels, ["09", "10", "11"])
        XCTAssertFalse(model.isOnePerItem)
    }

    func testANumberPerItemIsOnePointAndTheLimitCountsWhatIsLeft() throws {
        let output = SourceOutput.json(.list((1...5).map { .object(["name": .string("n\($0)"), "value": .int($0)]) }))
        let model = try PainelSeriesModel.make(output: output, view: top { $0.limit = 3 })
        XCTAssertTrue(model.isOnePerItem)
        XCTAssertEqual(model.series.count, 3)
        XCTAssertEqual(model.more, 2)
        XCTAssertEqual(model.labels, ["1"])
    }

    func testASeriesKeepsOnlyItsLastPoints() throws {
        let points = (1...1_200).map { WidgetValue.int($0) }
        let output = SourceOutput.json(.object([
            "hours": .list((1...1_200).map { .string("h\($0)") }),
            "hosts": .list([.object(["name": .string("alpha"), "value": .list(points)])]),
        ]))
        let model = try PainelSeriesModel.make(output: output, view: top {
            $0.items = "{{json.hosts}}"
            $0.labels = "{{json.hours}}"
        })
        XCTAssertEqual(model.series[0].values.count, PainelSeriesModel.maxPoints)
        XCTAssertEqual(model.series[0].values.last, 1_200)
        XCTAssertEqual(model.series[0].values.first, 701)
        XCTAssertEqual(model.labels.count, PainelSeriesModel.maxPoints)
        XCTAssertEqual(model.labels.first, "h701")
        XCTAssertEqual(model.labels.last, "h1200")
    }

    func testNoNumberAnywhereIsAnError() {
        let output = SourceOutput.json(.list([.object(["value": .string("x")])]))
        XCTAssertThrowsError(try PainelSeriesModel.make(output: output, view: top()))
    }

    func testEventsCarryTheirDetailTimeAndTheWorstLevel() throws {
        var view = WidgetView(kind: "painel.event-list")
        view.detailTemplate = "{{item.note}}"
        view.timeTemplate = "{{item.at}}"
        let output = SourceOutput.json(.list([
            .object(["name": .string("deploy"), "state": .string("running"), "note": .string("v2 on acme"), "at": .string("2m")]),
            .object(["name": .string("backup"), "state": .string("failed"), "note": .string("  "), "at": .string("1h")]),
        ]))
        let model = try PainelEventsModel.make(output: output, view: view)
        XCTAssertEqual(model.events.map(\.detail), ["v2 on acme", nil])
        XCTAssertEqual(model.events.map(\.time), ["2m", "1h"])
        XCTAssertEqual(model.level, .bad)
        XCTAssertEqual(model.headline, "1 down")
        XCTAssertEqual(model.counts, "1 up, 0 warnings, 1 down")
    }

    func testDayTotalsKeepTheLastDaysWithTodayLast() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_767_268_800) // 2026-01-01 12:00 UTC
        let day = 86_400.0
        let data = HeatmapData(items: [
            .init(date: now, hasTime: true, value: 2), .init(date: now.addingTimeInterval(-60), hasTime: true, value: 3),
            .init(date: now.addingTimeInterval(-day), hasTime: false, value: 1),
            .init(date: now.addingTimeInterval(-30 * day), hasTime: false, value: 9),
        ])
        let totals = PainelDayTotals.make(data, days: 7, calendar: calendar, now: now)
        XCTAssertEqual(totals.days.count, 7)
        XCTAssertEqual(totals.days.last?.total, 5)
        XCTAssertEqual(totals.days.last?.count, 2)
        XCTAssertEqual(totals.days[5].total, 1)
        XCTAssertEqual(totals.days.map(\.total).reduce(0, +), 6)
    }

    func testBandsHoldTheLowAndHighOfEachStretchAndSkipEmptyOnes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let points = [
            SparklinePoint(at: now.addingTimeInterval(-3500), value: 4), SparklinePoint(at: now.addingTimeInterval(-3400), value: 8),
            SparklinePoint(at: now.addingTimeInterval(-100), value: 2),
        ]
        let bands = PainelBands.make(points, range: .hour, stretches: 12, now: now)
        XCTAssertEqual(bands.count, 2)
        XCTAssertEqual([bands[0].low, bands[0].high, bands[0].last], [4, 8, 8])
        XCTAssertEqual(bands[1].last, 2)
    }
}
