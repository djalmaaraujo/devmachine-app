import XCTest
@testable import DevmachineCore

final class ScheduleWeekTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ text: String, _ zone: String = "UTC") -> Date {
        let parts = text.split(whereSeparator: { "- :".contains($0) }).compactMap { Int($0) }
        return calendar(zone).date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4]))!
    }

    private func stamps(_ dates: [Date], _ zone: String = "UTC") -> [String] {
        let formatter = DateFormatter()
        formatter.calendar = calendar(zone)
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return dates.map(formatter.string(from:))
    }

    private func task(_ id: String, _ schedule: ScheduledSchedule, paused: Bool = false, done: Bool = false) -> (id: String, task: ScheduledTask) {
        (id, ScheduledTask(
            id: id, name: id, paused: paused, done: done, folder: "/home/acme", timeout: nil, schedule: schedule,
            action: ScheduledAction(kind: "command", command: "true"), nextRunAt: nil, lastRun: nil))
    }

    // 2026-12-04 is a Friday.
    private var week: Range<Date> { date("2026-12-04 00:00")..<date("2026-12-11 00:00") }

    func testDailyFiresOnceEachDay() {
        let found = ScheduleWeek.occurrences(of: ScheduledSchedule(every: "daily", at: "07:30", timezone: "UTC"), in: week)
        XCTAssertEqual(found.count, 7)
        XCTAssertEqual(stamps(found).first, "2026-12-04 07:30")
        XCTAssertEqual(stamps(found).last, "2026-12-10 07:30")
    }

    func testWeekdaysSkipSaturdayAndSunday() {
        let found = ScheduleWeek.occurrences(of: ScheduledSchedule(every: "weekdays", at: "09:00", timezone: "UTC"), in: week)
        XCTAssertEqual(stamps(found), [
            "2026-12-04 09:00", "2026-12-07 09:00", "2026-12-08 09:00", "2026-12-09 09:00", "2026-12-10 09:00",
        ])
    }

    func testWeeklyFiresOnItsWeekdayOnly() {
        for (weekday, day) in [("fri", "04"), ("sun", "06"), ("mon", "07"), ("thu", "10")] {
            let schedule = ScheduledSchedule(every: "weekly", at: "18:00", weekday: weekday, timezone: "UTC")
            XCTAssertEqual(stamps(ScheduleWeek.occurrences(of: schedule, in: week)), ["2026-12-\(day) 18:00"], weekday)
        }
    }

    func testMonthlyFiresOnItsDay() {
        let schedule = ScheduledSchedule(every: "monthly", at: "09:00", day: 8, timezone: "UTC")
        XCTAssertEqual(stamps(ScheduleWeek.occurrences(of: schedule, in: week)), ["2026-12-08 09:00"])
    }

    /// The CLI runs day 31 on the last day of a shorter month.
    func testMonthlyPastTheMonthsEndFiresOnItsLastDay() {
        let schedule = ScheduledSchedule(every: "monthly", at: "09:00", day: 31, timezone: "UTC")
        let november = date("2026-11-27 00:00")..<date("2026-12-04 00:00")
        XCTAssertEqual(stamps(ScheduleWeek.occurrences(of: schedule, in: november)), ["2026-11-30 09:00"])
        let february = date("2027-02-25 00:00")..<date("2027-03-02 00:00")
        XCTAssertEqual(stamps(ScheduleWeek.occurrences(of: schedule, in: february)), ["2027-02-28 09:00"])
        let leap = date("2028-02-25 00:00")..<date("2028-03-02 00:00")
        XCTAssertEqual(stamps(ScheduleWeek.occurrences(of: schedule, in: leap)), ["2028-02-29 09:00"])
    }

    func testOnceFiresOnItsDateOnly() {
        let inside = ScheduledSchedule(every: "once", at: "09:00", date: "2026-12-06", timezone: "UTC")
        XCTAssertEqual(stamps(ScheduleWeek.occurrences(of: inside, in: week)), ["2026-12-06 09:00"])
        let outside = ScheduledSchedule(every: "once", at: "09:00", date: "2026-12-20", timezone: "UTC")
        XCTAssertEqual(ScheduleWeek.occurrences(of: outside, in: week), [])
    }

    func testHourlyFiresAtItsMinuteEveryHour() {
        let schedule = ScheduledSchedule(every: "hourly", minute: 5, timezone: "UTC")
        let found = ScheduleWeek.occurrences(of: schedule, in: date("2026-12-04 10:30")..<date("2026-12-04 14:00"))
        XCTAssertEqual(stamps(found), ["2026-12-04 11:05", "2026-12-04 12:05", "2026-12-04 13:05"])
    }

    func testAScheduleTheCLIWouldRefuseNeverFires() {
        let broken = [
            ScheduledSchedule(every: "daily", at: "09:00", timezone: "Mars/Olympus"),
            ScheduledSchedule(every: "daily", at: "09:00", timezone: ""),
            ScheduledSchedule(every: "daily", timezone: "UTC"),
            ScheduledSchedule(every: "daily", at: "9am", timezone: "UTC"),
            ScheduledSchedule(every: "daily", at: "25:00", timezone: "UTC"),
            ScheduledSchedule(every: "hourly", timezone: "UTC"),
            ScheduledSchedule(every: "weekly", at: "09:00", timezone: "UTC"),
            ScheduledSchedule(every: "monthly", at: "09:00", timezone: "UTC"),
            ScheduledSchedule(every: "once", at: "09:00", timezone: "UTC"),
            ScheduledSchedule(every: "fortnightly", at: "09:00", timezone: "UTC"),
        ]
        for schedule in broken {
            XCTAssertEqual(ScheduleWeek.occurrences(of: schedule, in: week), [], "\(schedule)")
        }
    }

    /// 09:00 in Tokyo is the evening before in New York: the run lands on
    /// the viewer's day and hour, and the week still holds seven of them.
    func testARunLandsOnTheViewersDayAndHourNotTheSchedules() {
        let viewer = calendar("America/New_York")
        let now = date("2026-12-04 12:00", "America/New_York")
        let days = ScheduleWeek.days(
            [task("t", ScheduledSchedule(every: "daily", at: "09:00", timezone: "Asia/Tokyo"))], from: now, calendar: viewer)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map(\.runs.count), [1, 1, 1, 1, 1, 1, 1])
        XCTAssertEqual(Set(days.flatMap(\.runs).map(\.clock)), ["19:00"])
        XCTAssertEqual(stamps([days[0].start], "America/New_York"), ["2026-12-04 00:00"])
        XCTAssertEqual(stamps([days[6].runs[0].date], "America/New_York"), ["2026-12-10 19:00"])
    }

    /// Weekdays are the schedule's weekdays: Monday 09:00 in Tokyo is
    /// Sunday evening for a viewer in New York.
    func testWeekdaysAreCountedInTheSchedulesTimezone() {
        let viewer = calendar("America/New_York")
        let now = date("2026-12-04 00:00", "America/New_York")
        let days = ScheduleWeek.days(
            [task("t", ScheduledSchedule(every: "weekly", at: "09:00", weekday: "mon", timezone: "Asia/Tokyo"))],
            from: now, calendar: viewer)
        XCTAssertEqual(days.map(\.runs.count), [0, 0, 1, 0, 0, 0, 0])
        XCTAssertEqual(days[2].runs[0].clock, "19:00")
    }

    func testOnlyRunsStillToComeAreListed() {
        let now = date("2026-12-04 08:00")
        let days = ScheduleWeek.days(
            [task("early", ScheduledSchedule(every: "daily", at: "07:30", timezone: "UTC")),
             task("now", ScheduledSchedule(every: "daily", at: "08:00", timezone: "UTC")),
             task("late", ScheduledSchedule(every: "daily", at: "21:15", timezone: "UTC"))],
            from: now, calendar: calendar("UTC"))
        XCTAssertEqual(days[0].runs.map(\.taskID), ["late"])
        XCTAssertEqual(days[1].runs.map(\.taskID), ["early", "now", "late"])
        XCTAssertEqual(days[1].runs.map(\.minute), [450, 480, 1275])
    }

    /// The first run listed is the one the CLI reports as `next_run_at`.
    func testTheFirstRunIsTheCLIsNextRun() {
        let now = date("2026-12-05 10:00", "America/Sao_Paulo")
        let days = ScheduleWeek.days(
            [task("t", ScheduledSchedule(every: "weekdays", at: "09:00", timezone: "America/Sao_Paulo"))],
            from: now, calendar: calendar("America/Sao_Paulo"))
        XCTAssertEqual(days.flatMap(\.runs).first?.date, date("2026-12-07 09:00", "America/Sao_Paulo"))
    }

    func testAPausedOrFinishedTaskHasNoRuns() {
        let schedule = ScheduledSchedule(every: "daily", at: "09:00", timezone: "UTC")
        let days = ScheduleWeek.days(
            [task("paused", schedule, paused: true), task("done", schedule, done: true)],
            from: date("2026-12-04 00:00"), calendar: calendar("UTC"))
        XCTAssertEqual(days.flatMap(\.runs), [])
    }

    func testAnHourlyTaskIsListedOncePerDayNotAsTwentyFourRuns() {
        let days = ScheduleWeek.days(
            [task("pulse", ScheduledSchedule(every: "hourly", minute: 5, timezone: "UTC")),
             task("brief", ScheduledSchedule(every: "daily", at: "09:00", timezone: "UTC"))],
            from: date("2026-12-04 12:00"), calendar: calendar("UTC"))
        XCTAssertEqual(days.map(\.hourly), Array(repeating: ["pulse"], count: 7))
        XCTAssertEqual(days.map(\.runs.count), [0, 1, 1, 1, 1, 1, 1])
    }

    func testTwoTasksAtTheSameTimeKeepDifferentIDs() {
        let schedule = ScheduledSchedule(every: "daily", at: "09:00", timezone: "UTC")
        let days = ScheduleWeek.days(
            [task("acme/a", schedule), task("acme/b", schedule)], from: date("2026-12-04 00:00"), calendar: calendar("UTC"))
        XCTAssertEqual(Set(days.flatMap(\.runs).map(\.id)).count, 14)
    }

    /// A clock change makes a 23-hour day; the run keeps its wall-clock hour.
    func testADayWithAClockChangeKeepsTheWallClockHour() {
        let viewer = calendar("America/New_York")
        let now = date("2027-03-13 00:00", "America/New_York")
        let days = ScheduleWeek.days(
            [task("t", ScheduledSchedule(every: "daily", at: "09:00", timezone: "America/New_York"))],
            from: now, calendar: viewer, count: 3)
        XCTAssertEqual(days.map(\.runs.count), [1, 1, 1])
        XCTAssertEqual(days.flatMap(\.runs).map(\.clock), ["09:00", "09:00", "09:00"])
    }

    func testRunsSitAtTheirTimeInTheColumn() {
        XCTAssertEqual(ScheduleWeek.stack(minutes: [0, 720], height: 240, chip: 16, gap: 2), [0, 120])
    }

    func testRunsCloseTogetherArePushedApartNotDrawnOverEachOther() {
        XCTAssertEqual(ScheduleWeek.stack(minutes: [540, 540, 545], height: 240, chip: 16, gap: 2), [90, 108, 126])
    }

    func testRunsLateInTheDayStayInsideTheColumn() {
        XCTAssertEqual(ScheduleWeek.stack(minutes: [1380, 1430], height: 240, chip: 16, gap: 2), [206, 224])
    }

    func testRunsThatCannotFitAreLeftOutTheLatestFirst() {
        let offsets = ScheduleWeek.stack(minutes: [60, 60, 60, 60], height: 34, chip: 16, gap: 2)
        XCTAssertEqual(offsets, [0, 18, nil, nil])
        XCTAssertEqual(ScheduleWeek.stack(minutes: [60], height: 10, chip: 16, gap: 2), [nil])
        XCTAssertEqual(ScheduleWeek.stack(minutes: [], height: 240, chip: 16, gap: 2), [])
    }
}
