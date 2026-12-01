import XCTest
@testable import DevmachineCore

final class AgentWidgetsTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func menu(_ question: String, _ labels: [String], context: String = "") -> AgentAsk {
        AgentAsk(
            kind: .choice, context: context, question: question,
            options: labels.enumerated().map { AgentAsk.Option(number: $0.offset + 1, label: $0.element) })
    }

    // MARK: The confirm rule

    func testAnOptionThatLetsTheAgentGoOnNeedsAConfirm() {
        let ask = menu("Do you want to proceed?", ["Yes", "Yes, and don't ask again for git commands", "No, and tell Claude what to do differently (esc)"])
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[0], in: ask), .confirm(grants: true))
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[1], in: ask), .confirm(grants: true))
    }

    func testAPlainRefusalGoesOutOnOneTap() {
        let ask = menu("Do you want to make this edit to main.swift?", ["Yes", "No", "No, keep planning", "Cancel", "Don’t allow", "Skip"])
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[1], in: ask), AnswerConfirm.Need.none)
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[2], in: ask), AnswerConfirm.Need.none)
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[3], in: ask), AnswerConfirm.Need.none)
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[5], in: ask), AnswerConfirm.Need.none)
    }

    func testARefusalThatStillNamesAnActionNeedsAConfirm() {
        let ask = menu("Remove the old branch?", ["No, delete it anyway", "Don’t allow", "Stop and run the cleanup", "Never"])
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[0], in: ask), .confirm(grants: false))
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[1], in: ask), .confirm(grants: false), "it names allow")
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[2], in: ask), .confirm(grants: false))
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[3], in: ask), AnswerConfirm.Need.none)
    }

    func testAWordThatOnlyStartsLikeARefusalIsNotOne() {
        let ask = menu("Which runtime?", ["Node 22", "Nothing yet", "Stopwatch build"])
        for option in ask.options {
            XCTAssertEqual(AnswerConfirm.need(for: option, in: ask), .confirm(grants: false), option.label)
        }
    }

    func testAnOptionTheRuleCannotJudgeNeedsAConfirm() {
        let ask = menu("Which database should acme/dash use?", ["PostgreSQL", "SQLite", "Type something."])
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[0], in: ask), .confirm(grants: false))
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[1], in: ask), .confirm(grants: false))
    }

    func testTheOptionThatOpensATextInputSendsNothingSoItNeedsNoConfirm() {
        let ask = menu("Which database?", ["PostgreSQL", "Type something."])
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[1], in: ask), AnswerConfirm.Need.none)
    }

    func testAPermissionPromptMarksEveryUnclearOptionAsGranting() {
        let ask = menu("", ["Use the default"], context: "Bash command\n\n  rm -rf build\n\nDo you want to proceed?")
        XCTAssertEqual(AnswerConfirm.need(for: ask.options[0], in: ask), .confirm(grants: true))
    }

    // MARK: The two taps

    func testTheFirstTapArmsAndOnlyConfirmAfterTheSettleSends() {
        let ask = menu("Do you want to proceed?", ["Yes", "No"])
        guard case let .arm(armed) = AnswerTap.option(ask.options[0], card: "c1", ask: ask, armed: nil, at: Self.now) else {
            return XCTFail("a granting option is armed, not sent")
        }
        XCTAssertEqual(armed, ArmedAnswer(card: "c1", option: 1, at: Self.now))
        XCTAssertFalse(armed.confirms(card: "c1", option: 1, at: Self.now.addingTimeInterval(0.2)), "the same touch bouncing")
        XCTAssertTrue(armed.confirms(card: "c1", option: 1, at: Self.now.addingTimeInterval(1)))
        XCTAssertFalse(armed.confirms(card: "c1", option: 1, at: Self.now.addingTimeInterval(ArmedAnswer.expires + 1)), "expired")
    }

    func testAnArmedAnswerConfirmsOnlyItsOwnCardAndOption() {
        let armed = ArmedAnswer(card: "c1", option: 1, at: Self.now)
        let later = Self.now.addingTimeInterval(2)
        XCTAssertFalse(armed.confirms(card: "c2", option: 1, at: later), "another session, or the same one asking something else")
        XCTAssertFalse(armed.confirms(card: "c1", option: 2, at: later))
    }

    func testTappingTheArmedOptionAgainNeverSendsAndKeepsItsFirstTap() {
        let ask = menu("Do you want to proceed?", ["Yes", "No"])
        let armed = ArmedAnswer(card: "c1", option: 1, at: Self.now)
        let again = AnswerTap.option(ask.options[0], card: "c1", ask: ask, armed: armed, at: Self.now.addingTimeInterval(3))
        XCTAssertEqual(again, .arm(armed))
        let expired = AnswerTap.option(
            ask.options[0], card: "c1", ask: ask, armed: armed, at: Self.now.addingTimeInterval(ArmedAnswer.expires + 5))
        XCTAssertEqual(expired, .arm(ArmedAnswer(card: "c1", option: 1, at: Self.now.addingTimeInterval(ArmedAnswer.expires + 5))))
    }

    func testARefusalIsSentAtOnceEvenWhileAnotherAnswerIsArmed() {
        let ask = menu("Do you want to proceed?", ["Yes", "No"])
        let armed = ArmedAnswer(card: "c1", option: 1, at: Self.now)
        XCTAssertEqual(AnswerTap.option(ask.options[1], card: "c1", ask: ask, armed: armed, at: Self.now), .send)
    }

    func testTappingAnotherOptionMovesTheArm() {
        let ask = menu("Which database?", ["PostgreSQL", "SQLite"])
        let armed = ArmedAnswer(card: "c1", option: 1, at: Self.now)
        let next = AnswerTap.option(ask.options[1], card: "c1", ask: ask, armed: armed, at: Self.now.addingTimeInterval(1))
        XCTAssertEqual(next, .arm(ArmedAnswer(card: "c1", option: 2, at: Self.now.addingTimeInterval(1))))
    }

    // MARK: The viewer lease

    func testALeaseBeginsOnceAndEndsOnce() {
        var lease = ViewerLease()
        XCTAssertEqual(lease.set(true), .begin)
        XCTAssertNil(lease.set(true), "appearing twice takes one viewer")
        XCTAssertEqual(lease.set(false), .end)
        XCTAssertNil(lease.set(false), "disappearing twice gives one back")
        XCTAssertEqual(lease.set(true), .begin)
    }

    func testAWidgetReadsOnlyDrawnOnThePageInFront() {
        XCTAssertTrue(ViewerLease.wants(isCurrentPage: true, isShown: true, isMeasureCopy: false))
        XCTAssertFalse(ViewerLease.wants(isCurrentPage: false, isShown: true, isMeasureCopy: false), "a page kept off screen")
        XCTAssertFalse(ViewerLease.wants(isCurrentPage: true, isShown: false, isMeasureCopy: false), "minimized or removed")
        XCTAssertFalse(ViewerLease.wants(isCurrentPage: true, isShown: true, isMeasureCopy: true), "the copy that only measures")
    }

    func testBeginsAndEndsBalanceOverAnySequence() {
        var lease = ViewerLease()
        var viewers = 0
        let steps = [true, true, false, true, false, false, true, true, false]
        for wanted in steps {
            switch lease.set(wanted) {
            case .begin?: viewers += 1
            case .end?: viewers -= 1
            case nil: break
            }
            XCTAssertEqual(viewers, wanted ? 1 : 0)
        }
    }

    // MARK: Copy

    func testStatesAreCountedAndNamed() {
        let finished = AgentAsk(kind: .finished, context: "All done.", question: "")
        let asks = AgentAsk(kind: .finished, context: "Commit it?", question: "")
        let counts = AgentStateCounts([
            .working("Brewing… (3s)"), .asking(menu("Which?", ["Left"])), .asking(asks), .asking(finished), .idle, .idle,
        ])
        XCTAssertEqual(counts.count(.waiting), 2)
        XCTAssertEqual(counts.count(.working), 1)
        XCTAssertEqual(counts.count(.ended), 1)
        XCTAssertEqual(counts.count(.idle), 2)
        XCTAssertEqual(counts.total, 6)
        XCTAssertEqual(counts.line, "2 waiting · 1 working · 1 ended · 2 idle")
        XCTAssertEqual(AgentStateCounts([.idle]).line, "1 idle")
        XCTAssertEqual(AgentStateCounts.detail(of: .working("Brewing… (3s)")), "Brewing… (3s)")
        XCTAssertEqual(AgentStateCounts.detail(of: .working(" ")), "Working")
        XCTAssertEqual(AgentStateCounts.detail(of: .asking(finished)), "Turn ended")
        XCTAssertEqual(AgentStateCounts.detail(of: .asking(asks)), "Waiting for you")
    }

    func testAnAgeIsAFewCharacters() {
        XCTAssertEqual(AgentAge.short(since: Self.now, now: Self.now.addingTimeInterval(20)), "now")
        XCTAssertEqual(AgentAge.short(since: Self.now, now: Self.now.addingTimeInterval(200)), "3m")
        XCTAssertEqual(AgentAge.short(since: Self.now, now: Self.now.addingTimeInterval(7300)), "2h")
        XCTAssertEqual(AgentAge.short(since: Self.now, now: Self.now.addingTimeInterval(200_000)), "2d")
        XCTAssertEqual(AgentAge.short(since: Self.now, now: Self.now.addingTimeInterval(-5)), "now")
    }

    func testARowSaysTheQuestionOrTheTurnsLastParagraph() {
        XCTAssertEqual(AgentAskCopy.asked(menu("Which one?", ["Left"], context: "Two ways.")), "Which one?")
        let finished = AgentAsk(kind: .finished, context: "Done with acme/dash.\n\nCommit it?\n\n", question: "")
        XCTAssertEqual(AgentAskCopy.asked(finished), "Commit it?")
    }

    func testRowsNeedRoomForA44PointTarget() {
        XCTAssertFalse(AgentWidgetDensity.showsRows(width: 160, height: 80, hugs: false))
        XCTAssertFalse(AgentWidgetDensity.showsRows(width: 160, height: 320, hugs: false), "too narrow")
        XCTAssertTrue(AgentWidgetDensity.showsRows(width: 320, height: 160, hugs: false))
        XCTAssertTrue(AgentWidgetDensity.showsRows(width: 320, height: 0, hugs: true))
    }

    func testACappedListKeepsALineForWhatItLeftOut() {
        XCTAssertEqual(AgentRowFit.shown(of: 3, rowHeight: 44, spacing: 4, in: 140, moreLine: 20), 3)
        XCTAssertEqual(AgentRowFit.shown(of: 6, rowHeight: 44, spacing: 4, in: 140, moreLine: 20), 2)
        XCTAssertEqual(AgentRowFit.shown(of: 6, rowHeight: 44, spacing: 4, in: 30, moreLine: 20), 0)
        XCTAssertEqual(AgentRowFit.shown(of: 0, rowHeight: 44, spacing: 4, in: 140, moreLine: 20), 0)
    }
}
