import XCTest
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class DocumentSplitStateTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "app.devmachine.mac.tests.\(UUID().uuidString)")!
    }

    func testANewWindowSplitsInHalf() {
        XCTAssertEqual(DocumentSplitState(defaults: defaults).fraction, 0.5)
    }

    func testTheSavedSplitComesBack() {
        defaults.set(0.72, forKey: DocumentSplitState.key)
        XCTAssertEqual(DocumentSplitState(defaults: defaults).fraction, 0.72)
    }

    func testABrokenSavedSplitIsIgnored() {
        defaults.set(3.0, forKey: DocumentSplitState.key)
        XCTAssertEqual(DocumentSplitState(defaults: defaults).fraction, 0.5)
    }

    func testEndingADragSavesTheSplit() {
        let split = DocumentSplitState(defaults: defaults)

        split.commit(0.8)

        XCTAssertEqual(split.fraction, 0.8)
        XCTAssertEqual(defaults.double(forKey: DocumentSplitState.key), 0.8)
    }

    func testNothingIsSavedUntilADragEnds() {
        let split = DocumentSplitState(defaults: defaults)
        var live = split.fraction
        for step in 1...50 {
            live = DocumentSplit.dragged(from: split.fraction, by: -Double(step), available: 1600)
        }

        XCTAssertNil(defaults.object(forKey: DocumentSplitState.key))
        split.commit(live)
        XCTAssertEqual(defaults.double(forKey: DocumentSplitState.key), live)
    }

    func testCommittingTheSameSplitWritesNothing() {
        let split = DocumentSplitState(defaults: defaults)

        split.commit(0.5)

        XCTAssertNil(defaults.object(forKey: DocumentSplitState.key))
    }

    func testResetGoesBackToHalfAndHalf() {
        let split = DocumentSplitState(defaults: defaults)
        split.commit(0.8)

        split.reset()

        XCTAssertEqual(split.fraction, 0.5)
        XCTAssertEqual(defaults.double(forKey: DocumentSplitState.key), 0.5)
    }

    func testAPreviewIsATabUntilThePersonSplitsIt() {
        let split = DocumentSplitState(defaults: defaults)
        XCTAssertFalse(split.isSplit)
        XCTAssertTrue(split.isMaximized)

        split.toggleMaximized()
        XCTAssertTrue(split.isSplit)
        XCTAssertNil(defaults.object(forKey: DocumentSplitState.key))
        XCTAssertTrue(DocumentSplitState(defaults: defaults).isSplit, "the choice is kept")

        split.toggleMaximized()
        XCTAssertFalse(DocumentSplitState(defaults: defaults).isSplit)
    }

    func testTheShortcutActsOnlyOnAPreviewThatHasTheKeyboardOrTheCentre() {
        let split = DocumentSplitState(defaults: defaults)

        XCTAssertFalse(split.handleMaximizeShortcut(previewFocused: false, paneVisible: true))
        XCTAssertFalse(split.handleMaximizeShortcut(previewFocused: true, paneVisible: false))
        XCTAssertFalse(split.isSplit)
        XCTAssertTrue(split.handleMaximizeShortcut(previewFocused: true, paneVisible: true))
        XCTAssertTrue(split.isSplit)
    }

    func testASelectedPreviewTakesTheTerminalsPlace() {
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: false, hasSession: true, tabs: 1, selected: true, split: false), .tab)
    }

    func testASessionTabPutsTheTerminalBackAndKeepsThePreviewOpen() {
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: false, hasSession: true, tabs: 1, selected: false, split: false), .none)
    }

    func testASplitPreviewStaysBesideTheTerminalWhateverIsSelected() {
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: false, hasSession: true, tabs: 2, selected: false, split: true), .beside)
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: false, hasSession: true, tabs: 2, selected: true, split: true), .beside)
    }

    func testHomeHasNoTerminalSoItsPreviewStaysBeside() {
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: false, hasSession: false, tabs: 1, selected: true, split: false), .beside)
    }

    func testNoPreviewUnderAPageOrWithoutTabs() {
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: true, hasSession: true, tabs: 1, selected: true, split: false), .none)
        XCTAssertEqual(
            PreviewPlacement.resolve(hasPage: false, hasSession: true, tabs: 0, selected: false, split: true), .none)
    }

    func testAPreviewTabShowsTheStripEvenWithSessionTabsOff() {
        XCTAssertTrue(CenterTabStrip.shows(enabled: false, previewTabs: 1, mode: .code))
        XCTAssertFalse(CenterTabStrip.shows(enabled: false, previewTabs: 0, mode: .code))
        XCTAssertFalse(CenterTabStrip.shows(enabled: false, previewTabs: 1, mode: .chats))
    }
}
