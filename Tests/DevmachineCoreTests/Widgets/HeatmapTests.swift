import XCTest
@testable import DevmachineCore

/// A heatmap's dates, its bins across the edges of months, years and clock
/// changes, and what the frame makes it draw.
final class HeatmapTests: XCTestCase {
    private func calendar(_ zone: String = "UTC", firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ text: String, _ calendar: Calendar) -> Date {
        HeatmapDate.parse(.string(text), calendar: calendar)!.date
    }

    private func view(unit: String? = nil) -> WidgetView {
        var view = WidgetView(kind: MetricViews.heatmap)
        view.unit = unit
        return view
    }

    private func data(_ items: [(String, Double)], _ calendar: Calendar) -> HeatmapData {
        HeatmapData(items: items.map { text, value in
            let stamp = HeatmapDate.parse(.string(text), calendar: calendar)!
            return HeatmapData.Item(date: stamp.date, hasTime: stamp.hasTime, value: value)
        })
    }

    private func value(_ model: HeatmapModel, on day: String, _ calendar: Calendar) -> Double? {
        model.cells.first { $0.start == date(day, calendar) }?.value
    }

    // MARK: dates

    func testAPlainDayIsThatDayInAnyTimeZone() {
        for zone in ["UTC", "America/Sao_Paulo", "Asia/Tokyo", "Pacific/Kiritimati"] {
            let calendar = calendar(zone)
            let stamp = HeatmapDate.parse(.string("2026-03-01"), calendar: calendar)
            XCTAssertEqual(stamp?.hasTime, false)
            XCTAssertEqual(stamp.map { calendar.dateComponents([.year, .month, .day, .hour], from: $0.date) },
                           DateComponents(year: 2026, month: 3, day: 1, hour: 0), zone)
        }
    }

    func testAMomentIsReadInEveryCommonSpelling() {
        let utc = calendar()
        let expected = Date(timeIntervalSince1970: 1_772_375_400) // 2026-03-01T14:30:00Z
        for text in [
            "2026-03-01T14:30:00Z", "2026-03-01T14:30:00.123Z", "2026-03-01T11:30:00-03:00", "2026-03-01T16:30:00+0200",
            "2026-03-01 14:30:00", "2026-03-01T14:30", "2026-03-01T14:30:00 Z", "  2026-03-01T14:30:00Z \n",
        ] {
            let stamp = HeatmapDate.parse(.string(text), calendar: utc)
            XCTAssertEqual(stamp?.date, expected, text)
            XCTAssertEqual(stamp?.hasTime, true, text)
        }
        XCTAssertEqual(
            HeatmapDate.parse(.string("2026-03-01T14:30:00"), calendar: calendar("Asia/Tokyo"))?.date,
            expected.addingTimeInterval(-9 * 3600), "a moment with no zone is this Mac's own time")
    }

    func testAUnixTimeIsSecondsOrMilliseconds() {
        let utc = calendar()
        let expected = Date(timeIntervalSince1970: 1_772_375_400)
        XCTAssertEqual(HeatmapDate.parse(.int(1_772_375_400), calendar: utc)?.date, expected)
        XCTAssertEqual(HeatmapDate.parse(.double(1_772_375_400_000), calendar: utc)?.date, expected)
        XCTAssertEqual(HeatmapDate.parse(.string("1772375400"), calendar: utc)?.date, expected)
        XCTAssertEqual(HeatmapDate.parse(.int(0), calendar: utc)?.date, Date(timeIntervalSince1970: 0))
        XCTAssertNil(HeatmapDate.parse(.int(-5), calendar: utc))
        XCTAssertNil(HeatmapDate.parse(.double(.nan), calendar: utc))
        XCTAssertNil(HeatmapDate.parse(.double(1e30), calendar: utc))
    }

    func testWhatIsNotADateIsNotGuessed() {
        let utc = calendar()
        for text in ["", "yesterday", "2026-02-30", "2026-13-01", "2026-3-1", "01/03/2026", "2026-03-01T25:00:00Z",
                     "2026-03-01T14:30:00+99:00", "2026-03-01T14:61:00Z", "2026-03-01 and more"] {
            XCTAssertNil(HeatmapDate.parse(.string(text), calendar: utc), text)
        }
        XCTAssertNil(HeatmapDate.parse(.bool(true), calendar: utc))
        XCTAssertNil(HeatmapDate.parse(.null, calendar: utc))
        XCTAssertNil(HeatmapDate.parse(.list([]), calendar: utc))
        XCTAssertNotNil(HeatmapDate.parse(.string("2024-02-29"), calendar: utc), "a leap day is a day")
        XCTAssertNil(HeatmapDate.parse(.string("2026-02-29"), calendar: utc))
    }

    // MARK: reading the list

    func testItemsAreReadWithTheirDateAndValue() throws {
        var view = view()
        view.items = "{{json.days}}"
        view.dateTemplate = "{{item.day}}"
        view.value = "{{item.commits}}"
        let output = SourceOutput.json(.object(["days": .list([
            .object(["day": .string("2026-03-01"), "commits": .int(4)]),
            .object(["day": .string("2026-03-02T09:00:00Z"), "commits": .string("2.5")]),
        ])]))
        let read = try HeatmapData.read(output: output, view: view, calendar: calendar())
        XCTAssertEqual(read.items.map(\.value), [4, 2.5])
        XCTAssertEqual(read.items.map(\.hasTime), [false, true])
        XCTAssertTrue(read.hasTimes)
        XCTAssertEqual(read.skipped, 0)
    }

    func testAnItemWithNoValueIsOneEventAndOneThatIsNotANumberIsLeftOut() throws {
        let output = SourceOutput.json(.list([
            .object(["date": .string("2026-03-01")]),
            .object(["date": .string("2026-03-01"), "value": .string("")]),
            .object(["date": .string("2026-03-01"), "value": .null]),
            .object(["date": .string("2026-03-01"), "value": .string("many")]),
            .object(["date": .string("2026-03-01"), "value": .bool(true)]),
            .object(["date": .string("soon"), "value": .int(3)]),
            .object(["value": .int(3)]),
            .string("2026-03-02"),
        ]))
        let read = try HeatmapData.read(output: output, view: view(), calendar: calendar())
        XCTAssertEqual(read.items.map(\.value), [1, 1, 1])
        XCTAssertEqual(read.skipped, 5)
        XCTAssertFalse(read.hasTimes)
    }

    func testAListOfBareTimesIsACountOfEvents() throws {
        var view = view()
        view.dateTemplate = "{{item}}"
        let output = SourceOutput.json(.list([.string("2026-03-01T10:00:00Z"), .string("2026-03-01T11:00:00Z"), .int(1_772_375_400)]))
        let read = try HeatmapData.read(output: output, view: view, calendar: calendar())
        XCTAssertEqual(read.items.count, 3)
        let model = HeatmapModel.days(read, mode: .strip, count: 3, calendar: calendar(), now: date("2026-03-01T20:00:00Z", calendar()))
        XCTAssertEqual(model.cells.map(\.value), [0, 0, 3])
    }

    func testAnAnswerThatIsNoListIsAnError() {
        XCTAssertThrowsError(try HeatmapData.read(output: .json(.object([:])), view: view(), calendar: calendar()))
        XCTAssertThrowsError(try HeatmapData.read(output: .text("2026-03-01"), view: view(), calendar: calendar()))
        XCTAssertEqual(try HeatmapData.read(output: .json(.list([])), view: view(), calendar: calendar()).items.count, 0)
    }

    // MARK: bins

    func testWeeksEndWithThisWeekAndDaysNotYetHereAreGaps() {
        let utc = calendar()
        let now = date("2026-03-04T12:00:00Z", utc) // a Wednesday
        let model = HeatmapModel.days(data([("2026-03-04", 5), ("2026-03-01", 2)], utc), mode: .weeks, count: 3, calendar: utc, now: now)
        XCTAssertEqual([model.columns, model.rows, model.cells.count], [3, 7, 21])
        XCTAssertEqual(model.cells.first?.start, date("2026-02-15", utc), "three weeks back, from a Sunday")
        XCTAssertEqual(model.cells.last?.start, date("2026-03-07", utc))
        XCTAssertEqual(model.cells.filter(\.isFuture).map(\.start), ["2026-03-05", "2026-03-06", "2026-03-07"].map { date($0, utc) })
        XCTAssertEqual(model.cell(column: 2, row: 3)?.value, 5, "Wednesday of the last column")
        XCTAssertEqual(model.cell(column: 2, row: 0)?.value, 2)
        XCTAssertEqual(model.peak, 5)
    }

    func testAWeekStartsWhereTheCalendarSays() {
        let monday = calendar(firstWeekday: 2)
        let now = date("2026-03-04T12:00:00Z", monday)
        let model = HeatmapModel.days(data([], monday), mode: .weeks, count: 1, calendar: monday, now: now)
        XCTAssertEqual(model.cells.first?.start, date("2026-03-02", monday))
        XCTAssertEqual(model.cells.filter(\.isFuture).count, 4)
    }

    func testDaysRunStraightAcrossTheEndOfAMonthAndOfAYear() {
        let utc = calendar()
        let now = date("2026-01-02T08:00:00Z", utc)
        let items = [("2025-12-30", 1.0), ("2025-12-31", 2), ("2025-12-31T23:59:59Z", 3), ("2026-01-01", 4), ("2026-01-02T00:00:00Z", 5)]
        let strip = HeatmapModel.days(data(items, utc), mode: .strip, count: 5, calendar: utc, now: now)
        XCTAssertEqual(strip.cells.map(\.start), ["2025-12-29", "2025-12-30", "2025-12-31", "2026-01-01", "2026-01-02"].map { date($0, utc) })
        XCTAssertEqual(strip.cells.map(\.value), [0, 1, 5, 4, 5])
        let weeks = HeatmapModel.days(data(items, utc), mode: .weeks, count: 2, calendar: utc, now: now)
        XCTAssertEqual(value(weeks, on: "2025-12-31", utc), 5)
        XCTAssertEqual(value(weeks, on: "2026-01-01", utc), 4)
        XCTAssertEqual(Set(weeks.cells.map(\.start)).count, 14, "no day twice, none missing")

        let leap = date("2024-03-01T08:00:00Z", utc)
        let february = HeatmapModel.days(data([("2024-02-29", 7)], utc), mode: .strip, count: 3, calendar: utc, now: leap)
        XCTAssertEqual(february.cells.map(\.value), [0, 7, 0])
    }

    func testADayAClockChangeMadeShorterOrLongerIsStillOneCell() {
        let newYork = calendar("America/New_York")
        // 8 March 2026 has 23 hours there, 1 November 2026 has 25.
        for (today, days) in [("2026-03-10", ["2026-03-07", "2026-03-08", "2026-03-09", "2026-03-10"]),
                              ("2026-11-03", ["2026-10-31", "2026-11-01", "2026-11-02", "2026-11-03"])] {
            let now = date(today + "T12:00:00", newYork)
            let model = HeatmapModel.days(
                data(days.map { ($0, 1.0) } + [(days[1] + "T23:30:00", 2.0)], newYork), mode: .strip, count: 4,
                calendar: newYork, now: now)
            XCTAssertEqual(model.cells.map(\.start), days.map { date($0, newYork) }, today)
            XCTAssertEqual(model.cells.map(\.value), [1, 3, 1, 1], today)
        }
    }

    func testAMomentLandsOnTheDayItIsHere() {
        let tokyo = calendar("Asia/Tokyo")
        let now = date("2026-03-02T12:00:00", tokyo)
        // 20:00 UTC on the 1st is 05:00 on the 2nd in Tokyo.
        let model = HeatmapModel.days(data([("2026-03-01T20:00:00Z", 1)], tokyo), mode: .strip, count: 2, calendar: tokyo, now: now)
        XCTAssertEqual(model.cells.map(\.value), [0, 1])
        let hours = HeatmapModel.hours(data([("2026-03-01T20:00:00Z", 1), ("2026-03-02", 9)], tokyo), calendar: tokyo, now: now)
        XCTAssertEqual(hours.cell(column: 5, row: 6)?.value, 1)
        XCTAssertEqual(hours.cells.map(\.value).reduce(0, +), 1, "a plain day has no hour, so it is not in this view")
    }

    func testHoursAreTheLastSevenDaysAndTheRestOfTodayIsAGap() {
        let utc = calendar()
        let now = date("2026-01-02T08:30:00Z", utc)
        let model = HeatmapModel.hours(
            data([("2025-12-31T23:10:00Z", 2), ("2025-12-31T23:50:00Z", 3), ("2026-01-02T08:00:00Z", 1), ("2025-12-20T10:00:00Z", 50)], utc),
            calendar: utc, now: now)
        XCTAssertEqual([model.columns, model.rows, model.cells.count], [24, 7, 168])
        XCTAssertEqual(model.cell(column: 0, row: 0)?.start, date("2025-12-27T00:00:00Z", utc))
        XCTAssertEqual(model.cell(column: 23, row: 4)?.value, 5, "the last hour of the year")
        XCTAssertEqual(model.cell(column: 8, row: 6)?.value, 1)
        XCTAssertEqual(model.cell(column: 9, row: 6)?.isFuture, true)
        XCTAssertEqual(model.cell(column: 8, row: 6)?.isFuture, false)
        XCTAssertEqual(model.peak, 5, "an item older than the seven days sets no scale")
        XCTAssertEqual(model.rowLabel(4, calendar: utc), "Wed")
    }

    func testLevelsAreSharesOfTheHighestCell() {
        XCTAssertEqual([0, 0.1, 25, 25.1, 50, 75, 76, 100, 500].map { HeatmapModel.level($0, peak: 100) }, [0, 1, 1, 2, 2, 3, 4, 4, 4])
        XCTAssertEqual(HeatmapModel.level(5, peak: 0), 0)
        XCTAssertEqual(HeatmapModel.level(-3, peak: 10), 0)
        let utc = calendar()
        let now = date("2026-03-04T12:00:00Z", utc)
        let one = HeatmapModel.days(data([("2026-03-04", 3)], utc), mode: .strip, count: 4, calendar: utc, now: now)
        XCTAssertEqual(one.cells.map(\.level), [0, 0, 0, 4], "one point is the highest there is")
        let none = HeatmapModel.days(data([], utc), mode: .weeks, count: 4, calendar: utc, now: now)
        XCTAssertEqual(none.peak, 0)
        XCTAssertTrue(none.cells.allSatisfy { $0.level == 0 })
        let future = HeatmapModel.days(data([("2026-03-06", 99), ("2026-03-04", 1)], utc), mode: .weeks, count: 1, calendar: utc, now: now)
        XCTAssertEqual(future.peak, 1, "a day that has not come sets no scale")
    }

    func testACellSaysItsDateAndValue() {
        let utc = calendar()
        let now = date("2026-03-04T12:00:00Z", utc)
        let model = HeatmapModel.days(data([("2026-03-03", 12)], utc), mode: .weeks, count: 1, calendar: utc, now: now)
        XCTAssertEqual(model.caption(model.cell(column: 0, row: 2)!, view: view(unit: "commits"), calendar: utc), "Mar 3, 2026: 12 commits")
        XCTAssertEqual(model.caption(model.cell(column: 0, row: 6)!, view: view(), calendar: utc), "Mar 7, 2026: not yet")
        let hours = HeatmapModel.hours(data([("2026-03-03T14:20:00Z", 2)], utc), calendar: utc, now: now)
        XCTAssertEqual(hours.caption(hours.cell(column: 14, row: 5)!, view: view(), calendar: utc), "Mar 3, 14:00: 2")
        XCTAssertNil(model.cell(column: 1, row: 0))
        XCTAssertNil(model.cell(column: 0, row: 7))
        XCTAssertNil(model.cell(column: -1, row: 0))
    }

    // MARK: the frame

    func testTheFrameDecidesStripWeeksOrHours() {
        let small = HeatmapLayout.plan(width: 136, height: 28, hasTimes: true)
        XCTAssertEqual(small.mode, .strip, "the 160x80 minimum")
        XCTAssertEqual([small.columns, small.rows], [11, 1])
        XCTAssertTrue(small.showsLegend)
        XCTAssertFalse(HeatmapLayout.plan(width: 136, height: 20, hasTimes: false).showsLegend)

        let medium = HeatmapLayout.plan(width: 296, height: 108, hasTimes: true)
        XCTAssertEqual(medium.mode, .weeks, "not wide enough for 24 hours")
        XCTAssertEqual(medium.rows, 7)
        XCTAssertLessThanOrEqual(medium.gridWidth, 296)
        XCTAssertLessThanOrEqual(medium.gridHeight + HeatmapLayout.legendHeight, 108)

        let wide = HeatmapLayout.plan(width: 616, height: 108, hasTimes: true)
        XCTAssertEqual(wide.mode, .hours)
        XCTAssertLessThanOrEqual(wide.gridWidth, 616)
        XCTAssertEqual(HeatmapLayout.plan(width: 616, height: 108, hasTimes: false).mode, .weeks, "plain days have no hours")

        let huge = HeatmapLayout.plan(width: 4000, height: 600, hasTimes: false)
        XCTAssertEqual(huge.columns, HeatmapLayout.mostWeeks)
        XCTAssertEqual(huge.cellWidth, HeatmapLayout.largest)
        XCTAssertEqual(HeatmapLayout.plan(width: 0, height: 0, hasTimes: false).columns, 1)
    }

    func testAPointOfTheGridNamesTheCellUnderIt() {
        let layout = HeatmapLayout.plan(width: 296, height: 108, hasTimes: false)
        let step = layout.cellWidth + HeatmapLayout.gap
        XCTAssertEqual(layout.cell(atX: 0, y: 0).map { [$0.column, $0.row] }, [0, 0])
        XCTAssertEqual(layout.cell(atX: step * 3 + 1, y: step * 6 + 1).map { [$0.column, $0.row] }, [3, 6])
        XCTAssertNil(layout.cell(atX: -1, y: 0))
        XCTAssertNil(layout.cell(atX: 0, y: step * 7 + 1))
        XCTAssertNil(layout.cell(atX: layout.gridWidth + step, y: 0))
        let hours = HeatmapLayout.plan(width: 616, height: 108, hasTimes: true)
        XCTAssertNil(hours.cell(atX: 5, y: 5), "the weekday labels are not a cell")
        XCTAssertEqual(hours.cell(atX: hours.labelWidth + 1, y: 1).map { [$0.column, $0.row] }, [0, 0])
    }

    // MARK: reading the view

    func testAHeatmapsValueAndDateReadEachItem() throws {
        let source = WidgetSource.command(CommandSource(
            run: "x", script: nil, args: [], shell: false, target: .local, every: .interval(600), timeout: 30, mode: .poll,
            keep: 200, parse: .json))
        func read(_ fields: [String: WidgetValue]) throws -> WidgetView {
            try WidgetViewReader.read(.object(fields), source: source, sourceWritesParse: true, scope: .inline(contextKeys: []))
        }
        let bare = try read(["kind": .string("heatmap")])
        XCTAssertNil(bare.value)
        XCTAssertNil(bare.dateTemplate)
        let full = try read([
            "kind": .string("heatmap"), "items": .string("{{json.days}}"), "date": .string("{{item.day}}"),
            "value": .string("{{item.commits}}"), "unit": .string("commits"),
        ])
        XCTAssertEqual([full.items, full.dateTemplate, full.value, full.unit], ["{{json.days}}", "{{item.day}}", "{{item.commits}}", "commits"])
        XCTAssertThrowsError(try read(["kind": .string("heatmap"), "date": .string("today")])) { error in
            XCTAssertEqual((error as? WidgetSpecProblem)?.message, "view.date \"today\" reads each item: write it like \"{{item.date}}\"")
        }
        XCTAssertThrowsError(try read(["kind": .string("heatmap"), "value": .string("{{json.total}}")]))
        XCTAssertFalse(WidgetContract.current.viewGrows("heatmap"))
        XCTAssertFalse(WidgetHistoryRule.keeps(bare), "this past comes from the source")
    }
}
