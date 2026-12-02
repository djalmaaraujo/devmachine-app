import XCTest
@testable import DevmachineCore

final class ScheduledTaskLineTests: XCTestCase {
    private static let now = ScheduledJSON.parseDate("2026-10-16T12:00:00Z")!

    private func task(next: String? = "2026-10-16T12:30:00Z", paused: Bool = false, done: Bool = false, lastRun: String = "null") throws -> ScheduledTask {
        let json = """
        {"workspaces":[{"name":"acme","machine":"main","installed":true,"tasks":[{"version":1,"id":"t_1","name":"Nightly",\
        "paused":\(paused),"done":\(done),"folder":"~/app","schedule":{"every":"daily","at":"02:00","timezone":"UTC"},\
        "action":{"kind":"command","command":"make"},"next_run_at":\(next.map { "\"\($0)\"" } ?? "null"),"last_run":\(lastRun)}]}]}
        """
        return try XCTUnwrap(ScheduledJSON.decodeList(Data(json.utf8)).first?.tasks.first)
    }

    private func run(_ status: String, started: String, ended: String? = nil) -> String {
        let end = ended.map { #","ended_at":"\#($0)""# } ?? ""
        return #"{"id":"r1","task_id":"t_1","status":"\#(status)","trigger":"schedule","started_at":"\#(started)","duration_ms":0\#(end)}"#
    }

    func testTheNextRunIsSaidFromNow() throws {
        XCTAssertEqual(ScheduledTaskLine.next(try task(), now: Self.now), "In 30m")
        XCTAssertEqual(ScheduledTaskLine.next(try task(next: "2026-10-16T12:00:20Z"), now: Self.now), "In under a minute")
        XCTAssertEqual(ScheduledTaskLine.next(try task(next: "2026-10-16T17:10:00Z"), now: Self.now), "In 5h")
        XCTAssertEqual(ScheduledTaskLine.next(try task(next: "2026-10-19T12:00:00Z"), now: Self.now), "In 3d")
        XCTAssertEqual(ScheduledTaskLine.next(try task(next: "2026-10-16T11:59:00Z"), now: Self.now), "Due")
    }

    func testAPausedADoneAndAnUnscheduledTaskSaySo() throws {
        XCTAssertEqual(ScheduledTaskLine.next(try task(paused: true), now: Self.now), "Paused")
        XCTAssertEqual(ScheduledTaskLine.next(try task(paused: true, done: true), now: Self.now), "Done")
        XCTAssertEqual(ScheduledTaskLine.next(try task(next: nil), now: Self.now), "Not scheduled")
    }

    func testTheLastRunSaysHowItEndedAndWhen() throws {
        let succeeded = try task(lastRun: run("succeeded", started: "2026-10-16T09:00:00Z", ended: "2026-10-16T09:58:00Z"))
        let line = ScheduledTaskLine.make(succeeded, lastRun: succeeded.lastRun, now: Self.now)
        XCTAssertEqual(line.last, "Succeeded 2h ago")
        XCTAssertEqual(line.level, .ok)
        XCTAssertEqual(line.next, "In 30m")

        let failed = try task(lastRun: run("failed", started: "2026-10-16T11:59:40Z"))
        XCTAssertEqual(ScheduledTaskLine.make(failed, lastRun: failed.lastRun, now: Self.now).last, "Failed just now")
        XCTAssertEqual(ScheduledTaskLine.make(failed, lastRun: failed.lastRun, now: Self.now).level, .bad)

        let running = try task(lastRun: run("running", started: "2026-10-16T11:50:00Z"))
        XCTAssertEqual(ScheduledTaskLine.make(running, lastRun: running.lastRun, now: Self.now).last, "Running")
        XCTAssertEqual(ScheduledTaskLine.make(running, lastRun: running.lastRun, now: Self.now).level, .running)

        let never = try task()
        XCTAssertEqual(ScheduledTaskLine.make(never, lastRun: nil, now: Self.now).last, "Never ran")
        XCTAssertEqual(ScheduledTaskLine.make(never, lastRun: nil, now: Self.now).level, ScheduledTaskLine.Level.none)
    }

    func testEveryStatusHasALevel() {
        XCTAssertEqual(ScheduledTaskLine.level(.timeout), .bad)
        XCTAssertEqual(ScheduledTaskLine.level(.error), .bad)
        XCTAssertEqual(ScheduledTaskLine.level(.missed), .warn)
        XCTAssertEqual(ScheduledTaskLine.level(.skipped), .warn)
        XCTAssertEqual(ScheduledTaskLine.level(.other("queued")), ScheduledTaskLine.Level.none)
    }

    func testATimerAsksAtMostOnceAMinuteAndNeverWhileAMachineIsHeld() {
        let now = Self.now
        XCTAssertTrue(ScheduledWidgetRefresh.isDue(attemptedAt: nil, now: now, force: false, anyMachineHeld: false))
        XCTAssertFalse(ScheduledWidgetRefresh.isDue(
            attemptedAt: now.addingTimeInterval(-20), now: now, force: false, anyMachineHeld: false))
        XCTAssertTrue(ScheduledWidgetRefresh.isDue(
            attemptedAt: now.addingTimeInterval(-61), now: now, force: false, anyMachineHeld: false))
        XCTAssertFalse(ScheduledWidgetRefresh.isDue(
            attemptedAt: now.addingTimeInterval(-600), now: now, force: false, anyMachineHeld: true), "a refused login is not asked again")
        XCTAssertTrue(ScheduledWidgetRefresh.isDue(
            attemptedAt: now.addingTimeInterval(-1), now: now, force: true, anyMachineHeld: true), "the person asked")
    }
}
